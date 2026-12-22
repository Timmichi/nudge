import Foundation
import NudgeUI
import Observation
import OpenAPIRuntime
import os

/// A promise, a friend, a reminder or a day's note in Recently deleted, waiting 30 days to be deleted for good.
struct DeletedThing: Identifiable, Equatable {
    enum Kind: Equatable {
        case promise, friend, reminder, note
    }

    let kind: Kind
    /// The promise's, the friend's or the reminder's id, or the note's day (YYYY-MM-DD).
    let thingId: String
    /// "Dinner with Noah", the friend's whole name, the reminder's words, or the note's name or day.
    let title: String
    let deletedAt: Date
    /// The day it's deleted for good, "YYYY-MM-DD".
    let wipedOn: String
    var id: String { "\(kind)-\(thingId)" }

    /// "Deleted Dec 8 · gone for good Jan 7".
    var line: String { "Deleted \(Self.monthDay(deletedAt)) · gone for good \(Self.monthDay(wipedOn))" }

    /// "Dec 8", in the phone's time zone.
    static func monthDay(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        style.timeZone = .current
        style.locale = Locale(identifier: "en_US")
        return date.formatted(style)
    }

    /// "2027-01-07" → "Jan 7": a calendar day, read and written in UTC so no time zone moves it.
    static func monthDay(_ date: String) -> String {
        let parsed = Date.ISO8601FormatStyle().year().month().day().dateSeparator(.dash)
        guard let day = try? parsed.parse(date) else { return date }
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        style.timeZone = .gmt
        style.locale = Locale(identifier: "en_US")
        return day.formatted(style)
    }
}

/// Settings → Recently deleted (specs/005-promises, "Deleting"; specs/003-friends, question H): what can still be
/// brought back, from GET /v1/recently-deleted; Restore, and Delete now, which can't be undone.
@MainActor @Observable final class RecentlyDeletedStore {
    enum State: Equatable {
        case loading
        case loaded(promises: [DeletedThing], friends: [DeletedThing], reminders: [DeletedThing], notes: [DeletedThing])
        case failed
    }

    private(set) var state = State.loading
    private let api: Client
    /// Reads started, and the latest one showing, so a read that finishes late (from opening the screen) never puts
    /// back what was just restored or deleted.
    private var readsStarted = 0
    private var readShown = 0
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    init(api: Client) { self.api = api }

    func load() async {
        readsStarted += 1
        let read = readsStarted
        do {
            let body = try await api.getRecentlyDeleted().ok.body.json
            guard read > readShown else { return }
            readShown = read
            state = .loaded(
                promises: body.promises.map { promise in
                    let item = ComingUpItem(
                        id: promise.id, text: promise.text, details: promise.details, countsAs: nil,
                        label: promise.label,
                        friends: promise.friends.map { .init(name: $0.shortName, contactId: nil) },
                        shortSentence: promise.shortSentence)
                    return DeletedThing(
                        kind: .promise, thingId: promise.id, title: item.title, deletedAt: promise.deletedAt,
                        wipedOn: promise.wipedOn)
                },
                friends: body.friends.map { friend in
                    let name = [friend.firstName, friend.middleName, friend.lastName].compactMap { $0 }
                        .joined(separator: " ")
                    return DeletedThing(
                        kind: .friend, thingId: friend.id, title: name, deletedAt: friend.deletedAt,
                        wipedOn: friend.wipedOn)
                },
                // A reminder deleted with its friend (at the same moment) comes back with them, so it isn't listed
                // apart: restored alone, it would show nowhere while its friend is deleted. One deleted on its own
                // before stays listed, since restoring the friend leaves it deleted.
                reminders: body.reminders.filter { reminder in
                    !body.friends.contains { $0.id == reminder.friendId && $0.deletedAt == reminder.deletedAt }
                }.map { reminder in
                    DeletedThing(
                        kind: .reminder, thingId: reminder.id, title: reminder.what, deletedAt: reminder.deletedAt,
                        wipedOn: reminder.wipedOn)
                },
                notes: body.notes.map { note in
                    DeletedThing(
                        kind: .note, thingId: note.day, title: Self.noteTitle(note.title, day: note.day),
                        deletedAt: note.deletedAt, wipedOn: note.wipedOn)
                })
        } catch {
            guard !Task.isCancelled, read == readsStarted else { return }
            Self.log.error("GET /v1/recently-deleted failed: \(String(describing: type(of: error)), privacy: .public)")
            if case .loaded = state { return }
            state = .failed
        }
    }

    /// Brings it back as it was (a promise whose day passed meanwhile comes back called off). Answers whether it did.
    func restore(_ thing: DeletedThing) async -> Bool {
        await answered("restore", thing) {
            switch thing.kind {
            case .promise:
                if case .ok = try await api.restorePromise(path: .init(id: thing.thingId)) { return true }
            case .friend:
                if case .ok = try await api.restoreFriend(path: .init(id: thing.thingId)) { return true }
            case .reminder:
                if case .ok = try await api.restoreReminder(path: .init(id: thing.thingId)) { return true }
            case .note:
                if case .ok = try await api.restoreNote(path: .init(day: thing.thingId)) { return true }
            }
            return false
        }
    }

    /// Deletes it for good, now. Its stars stay in your total.
    func deleteNow(_ thing: DeletedThing) async -> Bool {
        await answered("delete now", thing) {
            switch thing.kind {
            case .promise:
                if case .noContent = try await api.deletePromiseNow(path: .init(id: thing.thingId)) { return true }
            case .friend:
                if case .noContent = try await api.deleteFriendNow(path: .init(id: thing.thingId)) { return true }
            case .reminder:
                if case .noContent = try await api.deleteReminderNow(path: .init(id: thing.thingId)) { return true }
            case .note:
                if case .noContent = try await api.deleteNoteNow(path: .init(day: thing.thingId)) { return true }
            }
            return false
        }
    }

    /// A note's name ("Camping plan"), or its day ("Monday, Dec 21") when it has none.
    static func noteTitle(_ title: String, day: String) -> String {
        title.isEmpty ? NotePage.Line.LineDate.format(day, "EEEE, MMM d") : title
    }

    /// Runs one change, logging only what failed (never the name), then reads the list again, also after a refusal:
    /// a 404 means it's already gone (the 30 days ran out, or another phone got there first).
    private func answered(_ what: String, _ thing: DeletedThing, _ run: () async throws -> Bool) async -> Bool {
        do {
            if try await run() {
                // Gone from here whatever the read after says, so a failed read can't leave it to be tapped again.
                if case .loaded(let promises, let friends, let reminders, let notes) = state {
                    state = .loaded(
                        promises: promises.filter { $0.id != thing.id }, friends: friends.filter { $0.id != thing.id },
                        reminders: reminders.filter { $0.id != thing.id }, notes: notes.filter { $0.id != thing.id })
                    // A read already on its way may still hold it: only reads started from now on may show.
                    readShown = readsStarted
                }
                await load()
                return true
            }
            Self.log.error("Recently deleted: \(what, privacy: .public) was refused")
            await load()
        } catch {
            Self.log.error(
                "Recently deleted: \(what, privacy: .public) failed: \(String(describing: type(of: error)), privacy: .public)"
            )
        }
        return false
    }
}
