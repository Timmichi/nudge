import Foundation
import NudgeUI
import Observation
import OpenAPIRuntime
import os

/// One promise ahead, as Coming up's row shows it.
struct ComingUpItem: Identifiable, Equatable {
    struct Friend: Equatable {
        let name: String
        let contactId: String?
    }

    let id: String
    /// What, as made ("Dinner").
    let text: String
    let details: String
    let countsAs: CountsAs?
    /// The server's words for the promise ("Promise · 7 PM").
    let label: String
    /// Everyone on it, in order; empty for a promise to yourself.
    let friends: [Friend]
    /// Everything its card shows, to open it.
    var promise: PromiseItem? = nil

    /// "Dinner with Noah", "Basketball with Sam & Priya", "Ski trip with Sam +2"; a promise to yourself is its words.
    var title: String {
        guard let first = friends.first.map({ plainName($0.name) }) else { return text }
        switch friends.count {
        case 1: return "\(text) with \(first)"
        case 2: return "\(text) with \(first) & \(plainName(friends[1].name))"
        default: return "\(text) with \(first) +\(friends.count - 1)"
        }
    }

    /// The line under it: the kind, then the time in the server's words ("Meet up · 7 PM").
    var detail: String {
        let time = label.components(separatedBy: " · ").dropFirst()
        return ([countsAs?.title ?? "Promise"] + time).joined(separator: " · ")
    }

    /// Search: friends' names, what and details (spec F4, "Coming up").
    func matches(_ typed: String) -> Bool {
        ([text, details] + friends.map(\.name)).contains { $0.localizedStandardContains(typed) }
    }
}

/// A day ahead with something on it: its promises, then its reminders by next ping (spec 012, "Smaller rules").
struct ComingUpDay: Identifiable, Equatable {
    /// YYYY-MM-DD, your local date.
    let date: String
    /// The promises.
    let items: [ComingUpItem]
    var reminders: [ReminderItem] = []
    var id: String { date }

    /// What a filter shows of the day; nil when that's nothing.
    func shown(promises: Bool, reminders showsReminders: Bool) -> ComingUpDay? {
        let day = ComingUpDay(
            date: date, items: promises ? items : [], reminders: showsReminders ? reminders : [])
        return day.items.isEmpty && day.reminders.isEmpty ? nil : day
    }
}

/// A later month: its name ("January", or "January 2028" a year or more ahead), how many, and its days.
struct ComingUpMonth: Identifiable, Equatable {
    let month: String
    let name: String
    let count: Int
    let days: [ComingUpDay]
    var id: String { month }
}

/// Everything after today from GET /v1/coming-up (specs/005-promises, decision 5): the next 14 days, then one line per
/// later month, in one answer, so filters, search and opening a month need no wait. Loaded in the background with
/// Friends when Today loads; a failed reload keeps what's showing.
@MainActor @Observable final class ComingUpStore {
    enum State: Equatable {
        case loading
        case loaded(days: [ComingUpDay], months: [ComingUpMonth])
        case failed
    }

    private(set) var state = State.loading
    /// Reminders with No day yet, newest first (spec 012, point 6).
    private(set) var noDayYet: [ReminderItem] = []
    private let api: Client
    /// Reads started, and the latest one showing, so an older read that finishes late never replaces a newer one.
    private var readsStarted = 0
    private var readShown = 0
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    init(api: Client) { self.api = api }

    /// Every contact on it, to read their photos.
    var contactIds: [String] {
        guard case .loaded(let days, let months) = state else { return [] }
        let items = (days + months.flatMap(\.days)).flatMap(\.items)
        var seen = Set<String>()
        return items.flatMap { $0.friends.compactMap(\.contactId) }.filter { seen.insert($0).inserted }
    }

    /// The header's small line on Coming up: "3 promises · 2 reminders ahead", leaving out a part that's 0 (spec 012,
    /// "Smaller rules"), "Nothing planned yet", or "What's ahead" until the list is read.
    var countLine: String {
        guard case .loaded(let days, let months) = state else { return "What's ahead" }
        let all = days + months.flatMap(\.days)
        let promises = all.reduce(0) { $0 + $1.items.count }
        // No day yet too, since the list shows its line.
        let reminders = all.reduce(0) { $0 + $1.reminders.count } + noDayYet.count
        let parts = [
            promises == 0 ? nil : promises == 1 ? "1 promise" : "\(promises) promises",
            reminders == 0 ? nil : reminders == 1 ? "1 reminder" : "\(reminders) reminders",
        ].compactMap(\.self)
        return parts.isEmpty ? "Nothing planned yet" : parts.joined(separator: " · ") + " ahead"
    }

    func load() async {
        readsStarted += 1
        let read = readsStarted
        do {
            let body = try await api.getComingUp().ok.body.json
            guard read > readShown else { return }
            readShown = read
            noDayYet = body.noDayYet.map(ReminderCalls.item)
            // A day left with nothing this build shows isn't listed, and a month counts what it shows.
            let shown = { (day: ComingUpDay) in day.shown(promises: true, reminders: true) }
            state = .loaded(
                days: body.days.map(Self.day).compactMap(shown),
                months: body.months.compactMap { month in
                    let days = month.days.map(Self.day).compactMap(shown)
                    let count = days.reduce(0) { $0 + $1.items.count + $1.reminders.count }
                    return days.isEmpty
                        ? nil : ComingUpMonth(month: month.month, name: month.name, count: count, days: days)
                })
        } catch {
            // Cancelled on purpose (Today loaded again, the tab closed): nothing failed. A newer read is on its way.
            guard !Task.isCancelled, read == readsStarted else { return }
            Self.log.error("GET /v1/coming-up failed: \(String(describing: type(of: error)), privacy: .public)")
            if case .loaded = state { return }
            state = .failed
        }
    }

    private typealias Day = Operations.getComingUp.Output.Ok.Body.jsonPayload.daysPayloadPayload
    private typealias MonthDay = Operations.getComingUp.Output.Ok.Body.jsonPayload.monthsPayloadPayload
        .daysPayloadPayload

    // Promises and reminders; a type this build doesn't know is skipped (spec 012, I5), so a later server can't empty
    // the list.
    private static func day(_ day: Day) -> ComingUpDay {
        ComingUpDay(
            date: day.date, items: day.items.compactMap { $0.promise.map { item($0.value1) } },
            reminders: day.items.compactMap { $0.reminder.map { ReminderCalls.item($0.value1) } })
    }

    private static func day(_ day: MonthDay) -> ComingUpDay {
        ComingUpDay(
            date: day.date, items: day.items.compactMap { $0.promise.map { item($0.value1) } },
            reminders: day.items.compactMap { $0.reminder.map { ReminderCalls.item($0.value1) } })
    }

    private static func item(_ promise: Components.Schemas.Bubble) -> ComingUpItem {
        ComingUpItem(
            id: promise.id, text: promise.text, details: promise.details,
            countsAs: CountsAs(rawValue: promise.countsAs.rawValue), label: promise.label,
            friends: promise.friends.map { .init(name: $0.shortName, contactId: $0.contactId) },
            promise: PromiseItem(promise))
    }
}
