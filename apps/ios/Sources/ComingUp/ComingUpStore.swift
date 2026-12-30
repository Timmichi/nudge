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
    /// Everyone on it, in order.
    let friends: [Friend]
    /// Everything its card shows, to open it.
    var promise: PromiseItem? = nil
    /// The server's one-line line: "Dinner with Noah", "Text Jeun", "Ski trip with Sam +2" (docs/copy.md, "Names in
    /// sentences").
    var shortSentence: String? = nil
    /// How often it comes back, in the server's words ("Every Tue"); nil when it doesn't.
    var repeats: String? = nil

    /// The row's words: the server's line, or the words alone when it sent none.
    var title: String { shortSentence ?? text }

    /// The line under it: the kind, then the time in the server's words ("Meet up · 7 PM").
    var detail: String {
        let time = label.components(separatedBy: " · ").dropFirst()
        return ([countsAs?.title ?? "Promise"] + time).joined(separator: " · ")
    }

    /// Search: friends' names, what and details (spec F4, "Coming up"), and the words the row shows.
    func matches(_ typed: String) -> Bool {
        ([text, title, details] + friends.map(\.name)).contains { $0.localizedStandardContains(typed) }
    }
}

/// One row of a day ahead.
enum ComingUpRow: Identifiable, Equatable {
    case promise(ComingUpItem)
    case reminder(ReminderItem)
    /// The next date of something that repeats, before its promise or reminder is made (they're made 7 days ahead).
    case notMade(RepeatItem)

    var id: String {
        switch self {
        case .promise(let item): item.id
        case .reminder(let reminder): reminder.id
        case .notMade(let item): item.id
        }
    }

    /// The repeat it's a date of; nil for one that doesn't repeat.
    var regularId: String? {
        switch self {
        case .promise(let item): item.promise?.repeats?.regularId
        case .reminder(let reminder): reminder.regularId
        case .notMade(let item): item.id
        }
    }

    var isPromise: Bool {
        switch self {
        case .promise: true
        case .reminder: false
        case .notMade(let item): item.isPromise
        }
    }
}

/// A day ahead with something on it: its promises, then its reminders by next ping (spec 012, "Smaller rules"), in the
/// server's order.
struct ComingUpDay: Identifiable, Equatable {
    /// YYYY-MM-DD, your local date.
    let date: String
    let rows: [ComingUpRow]
    var id: String { date }

    var items: [ComingUpItem] { rows.compactMap { if case .promise(let item) = $0 { item } else { nil } } }
    var reminders: [ReminderItem] {
        rows.compactMap { if case .reminder(let reminder) = $0 { reminder } else { nil } }
    }

    /// The day with only these rows; nil when that's none.
    func only(_ shows: (ComingUpRow) -> Bool) -> ComingUpDay? {
        let rows = rows.filter(shows)
        return rows.isEmpty ? nil : ComingUpDay(date: date, rows: rows)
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

    /// What the server has, with what's waiting on this phone.
    var state: State { Self.with(sinceRead, read, on: NudgeDay.of(.now)) }
    private var sinceRead: [WaitingChange] { (waiting.answered + waiting.all).filter { !$0.undone } }
    /// As last read.
    private var read = State.loading
    /// The changes the server hasn't answered: Today's own list.
    private let waiting: UnsentList<WaitingChange>
    /// Reminders with No day yet, newest first (spec 012, point 6).
    var noDayYet: [ReminderItem] {
        var list = noDayYetRead
        var ticked: Set<String> = []
        for change in sinceRead where change.reminderUndo != nil {
            if case .tick(let done) = change.what {
                if done { ticked.insert(change.bubbleId) } else { ticked.remove(change.bubbleId) }
                continue
            }
            let place = list.firstIndex { $0.id == change.bubbleId } ?? 0
            list.removeAll { $0.id == change.bubbleId }
            if let reminder = change.reminder, reminder.day == nil { list.insert(reminder, at: place) }
        }
        return list.filter { !ticked.contains($0.id) }
    }
    private var noDayYetRead: [ReminderItem] = []
    /// Everything that repeats and still has a date to come, soonest first (spec 016, rule 9).
    private(set) var repeating: [RepeatItem] = []
    /// The same, by id, as the cards read them.
    private(set) var repeats: [String: PromiseCalls.RepeatDates] = [:]
    private let api: Client
    private let lastUpdated: LastUpdated
    /// Reads started, and the latest one showing, so an older read that finishes late never replaces a newer one.
    private var readsStarted = 0
    private var readShown = 0
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    /// - Parameter lastUpdated: told how each read went.
    init(
        api: Client, waiting: UnsentList<WaitingChange> = UnsentList(key: "", defaults: nil),
        lastUpdated: LastUpdated = LastUpdated()
    ) {
        self.api = api
        self.waiting = waiting
        self.lastUpdated = lastUpdated
    }

    private var daysAhead: [ComingUpDay] {
        guard case .loaded(let days, let months) = state else { return [] }
        return days + months.flatMap(\.days)
    }

    private var items: [ComingUpItem] { daysAhead.flatMap(\.items) }

    /// Every promise ahead that is made.
    var promises: [PromiseItem] { items.compactMap(\.promise) }

    /// Who has a promise on each day ahead, by friend id: a repeat's date not made yet counts too.
    var promisedAhead: [(day: String, friendIds: [String])] {
        daysAhead.flatMap { day in
            day.rows.compactMap { row in
                switch row {
                case .promise(let item): (day.date, item.promise?.openFriends.map(\.id) ?? [])
                case .notMade(let item): item.isPromise ? (day.date, item.friendIds) : nil
                case .reminder: nil
                }
            }
        }
    }

    /// Every reminder ahead that is made.
    var reminders: [ReminderItem] { daysAhead.flatMap(\.reminders) }

    /// What's ahead with one friend, for their page. What repeats has its own part there, so it isn't here too.
    func with(_ friendId: String) -> [ComingUpDay] {
        daysAhead.compactMap { day in
            day.only { row in
                switch row {
                case .promise(let item):
                    item.repeats == nil && item.promise?.friends.contains { $0.id == friendId } == true
                case .reminder(let reminder): reminder.repeats == nil && reminder.friendId == friendId
                case .notMade: false
                }
            }
        }
    }

    /// Every contact on it, to read their photos.
    var contactIds: [String] {
        var seen = Set<String>()
        return items.flatMap { $0.friends.compactMap(\.contactId) }.filter { seen.insert($0).inserted }
    }

    /// Shows the list as this phone last read it, less the days Today has now, when nothing is showing or only an
    /// earlier day's list (specs/020-offline, "Opening"). The server's answer replaces it. False with nothing to show.
    @discardableResult func openSaved() async -> Bool {
        let today = NudgeDay.of(.now)
        func showsAhead() -> Bool {
            guard case .loaded(let days, _) = read else { return false }
            return days.allSatisfy { $0.date > today }
        }
        guard !showsAhead() else { return true }
        let (copy, made) = await SavedCopy.$reading.withValue(true) {
            (try? await api.getComingUp().ok.body.json, await madeOnToday())
        }
        if let copy, !showsAhead() {
            show(copy, savedFor: today, made: made)
            lastUpdated.opened(.comingUp)
        }
        if case .loaded = read { return true }
        return false
    }

    /// The dates Today's days have, each with its own time, words and friends: one changed by itself isn't as its repeat
    /// says.
    private func madeOnToday() async -> [ComingUpDay] {
        guard case .loaded(let board) = await TodayBoard.load(from: api),
            let days = try? await api.getToday().ok.body.json.days
        else { return [] }
        return zip(board.days, days).map { day, read in
            ComingUpDay(
                date: day.date,
                rows: day.open.compactMap { item in item.promise.map { .promise(Self.item(item, $0)) } }
                    + (read.reminders ?? []).map { .reminder(ReminderCalls.item($0)) })
        }
    }

    func load() async {
        readsStarted += 1
        let started = readsStarted
        lastUpdated.started(.comingUp)
        // This read has these; one answered after it started may not be on it.
        let answered = waiting.answered.map(\.id)
        defer { lastUpdated.ended(.comingUp) }
        do {
            let body = try await api.getComingUp().ok.body.json
            guard started > readShown else { return }
            readShown = started
            show(body)
            waiting.dropAnswered(answered)
            lastUpdated.answered(.comingUp)
        } catch {
            // Cancelled on purpose (Today loaded again, the tab closed): nothing failed. A newer read is on its way.
            guard !Task.isCancelled, started == readsStarted else { return }
            Self.log.error("GET /v1/coming-up failed: \(String(describing: type(of: error)), privacy: .public)")
            lastUpdated.missed(.comingUp)
            let opened = await openSaved()
            if !opened { read = .failed }
        }
    }

    /// - Parameters:
    ///   - today: with a saved copy, the day it's shown on.
    ///   - made: with a saved copy, what Today's copy has on each day.
    private func show(
        _ body: Operations.getComingUp.Output.Ok.Body.jsonPayload, savedFor today: String? = nil,
        made: [ComingUpDay] = []
    ) {
        noDayYetRead = body.noDayYet.map(ReminderCalls.item)
        repeating = (body.repeating ?? []).compactMap { RepeatItem($0) }
        repeats = PromiseCalls.plans(body).repeats
        // A day left with nothing this build shows isn't listed, and a month counts what it shows.
        let days = body.days.map(Self.day).filter { !$0.rows.isEmpty }
        let months = body.months.compactMap { month in
            Self.month(month.month, month.name, month.days.map(Self.day).filter { !$0.rows.isEmpty })
        }
        guard let today else {
            read = .loaded(days: days, months: months)
            return
        }
        // Their next dates have moved since the server put them in order.
        repeating.sort { $0.next < $1.next }
        let next = (body.repeating ?? []).compactMap { RepeatItem($0, from: LocalDay.adding(1, to: today)) }
        read = Self.saved(days, months, next, made, on: today)
    }

    /// A saved copy as it reads on `today`: the days up to it are over or on Today, and what repeats is on its next date
    /// after it, which the copy has no row for when it was another then.
    private static func saved(
        _ days: [ComingUpDay], _ months: [ComingUpMonth], _ repeating: [RepeatItem], _ made: [ComingUpDay],
        on today: String
    ) -> State {
        var rows = Dictionary(uniqueKeysWithValues: (days + months.flatMap(\.days)).map { ($0.date, $0.rows) })
        for item in repeating where rows[item.next]?.contains(where: { $0.regularId == item.id }) != true {
            let day = rows[item.next] ?? []
            // shortcut: last of the day's promises or reminders whatever its time, until the server answers.
            let place = item.isPromise ? day.firstIndex { !$0.isPromise } : nil
            let row = made.first { $0.date == item.next }?.rows.first { $0.regularId == item.id }
            rows[item.next, default: []].insert(row ?? .notMade(item), at: place ?? day.endIndex)
        }
        return listed(rows, months, on: today)
    }

    /// The list less what's been answered, and with the promises made, since the server last knew.
    private static func with(_ waiting: [WaitingChange], _ read: State, on today: String) -> State {
        guard !waiting.isEmpty, case .loaded(let days, let months) = read else { return read }
        var rows = Dictionary(uniqueKeysWithValues: (days + months.flatMap(\.days)).map { ($0.date, $0.rows) })
        var gone: Set<String> = []
        for change in waiting {
            if let promise = change.changed {
                // Where it was, unless its day changed.
                let old = rows[promise.day]?.firstIndex { $0.id == promise.id }
                rows = rows.mapValues { $0.filter { $0.id != promise.id } }
                let day = rows[promise.day] ?? []
                rows[promise.day, default: []].insert(
                    .promise(item(promise)), at: old ?? day.firstIndex { !$0.isPromise } ?? day.endIndex)
                continue
            }
            if case .tick(let done) = change.what {
                if done { gone.insert(change.bubbleId) } else { gone.remove(change.bubbleId) }
                continue
            }
            if let reminder = change.reminder {
                // Where it was, unless its day changed.
                let old = reminder.day.flatMap { rows[$0]?.firstIndex { $0.id == reminder.id } }
                rows = rows.mapValues { $0.filter { $0.id != reminder.id } }
                if let day = reminder.day {
                    rows[day, default: []].insert(.reminder(reminder), at: old ?? rows[day]?.count ?? 0)
                }
                continue
            }
            guard let promise = change.made else {
                if change.leaves(on: today) { gone.insert(change.bubbleId) }
                continue
            }
            // The server had it, though its answer never came.
            guard !rows.values.joined().contains(where: { $0.id == promise.id }) else { continue }
            // shortcut: last of the day's promises whatever its time, until the server answers.
            let day = rows[promise.day] ?? []
            rows[promise.day, default: []].insert(
                .promise(item(promise)), at: day.firstIndex { !$0.isPromise } ?? day.endIndex)
        }
        rows = rows.mapValues { $0.filter { !gone.contains($0.id) } }.filter { !$0.value.isEmpty }
        return listed(rows, months, on: today)
    }

    /// The days after `today`: two weeks of them, then months.
    private static func listed(_ rows: [String: [ComingUpRow]], _ months: [ComingUpMonth], on today: String) -> State {
        let ahead = rows.filter { $0.key > today }.map(ComingUpDay.init).sorted { $0.date < $1.date }
        let last = LocalDay.adding(14, to: today)
        let later = Dictionary(grouping: ahead.filter { $0.date > last }) { String($0.date.prefix(7)) }
        return .loaded(
            days: ahead.filter { $0.date <= last },
            months: later.sorted { $0.key < $1.key }.compactMap { key, days in
                let name = months.first { $0.month == key }?.name
                return month(key, name ?? LocalDay.words("\(key)-01", .dateTime.month(.wide)), days)
            })
    }

    private static func month(_ month: String, _ name: String, _ days: [ComingUpDay]) -> ComingUpMonth? {
        guard !days.isEmpty else { return nil }
        return ComingUpMonth(month: month, name: name, count: days.reduce(0) { $0 + $1.rows.count }, days: days)
    }

    private typealias Day = Operations.getComingUp.Output.Ok.Body.jsonPayload.daysPayloadPayload
    private typealias MonthDay = Operations.getComingUp.Output.Ok.Body.jsonPayload.monthsPayloadPayload
        .daysPayloadPayload

    private static func day(_ day: Day) -> ComingUpDay {
        ComingUpDay(
            date: day.date,
            rows: day.items.compactMap { row($0.promise?.value1, $0.reminder?.value1, $0._repeat?.value1) })
    }

    private static func day(_ day: MonthDay) -> ComingUpDay {
        ComingUpDay(
            date: day.date,
            rows: day.items.compactMap { row($0.promise?.value1, $0.reminder?.value1, $0._repeat?.value1) })
    }

    // An item has one of these; a type this build doesn't know has none and is skipped (spec 012, I5), so a later
    // server can't empty the list.
    private static func row(
        _ promise: Components.Schemas.Bubble?, _ reminder: Components.Schemas.Reminder?,
        _ notMade: Components.Schemas.Regular?
    ) -> ComingUpRow? {
        if let promise { return .promise(item(promise)) }
        if let reminder { return .reminder(ReminderCalls.item(reminder)) }
        return notMade.flatMap { RepeatItem($0) }.map(ComingUpRow.notMade)
    }

    /// One the server hasn't answered for yet.
    private static func item(_ promise: PromiseItem) -> ComingUpItem {
        ComingUpItem(
            id: promise.id, text: promise.text, details: promise.details, countsAs: promise.countsAs,
            label: promise.label,
            friends: promise.friends.map { .init(name: $0.shortName, contactId: $0.contactId) }, promise: promise,
            shortSentence: promise.shortSentence)
    }

    private static func item(_ item: TodayBoard.Item, _ promise: PromiseItem) -> ComingUpItem {
        ComingUpItem(
            id: item.id, text: promise.text, details: promise.details, countsAs: item.countsAs, label: item.label,
            friends: promise.friends.map { .init(name: $0.shortName, contactId: $0.contactId) }, promise: promise,
            shortSentence: item.shortSentence, repeats: promise.repeats?.words)
    }

    private static func item(_ promise: Components.Schemas.Bubble) -> ComingUpItem {
        ComingUpItem(
            id: promise.id, text: promise.text, details: promise.details,
            countsAs: CountsAs(rawValue: promise.countsAs.rawValue), label: promise.label,
            friends: promise.friends.map { .init(name: $0.shortName, contactId: $0.contactId) },
            promise: PromiseItem(promise), shortSentence: promise.shortSentence, repeats: promise._repeat?.value1.words)
    }
}
