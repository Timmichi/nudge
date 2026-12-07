import Foundation
import Observation
import OpenAPIRuntime
import os

/// One friend as the Friends list shows them (spec F2; specs/003-friends, "The API").
struct FriendItem: Identifiable, Equatable {
    struct Birthday: Equatable {
        let month: Int
        let day: Int
        let year: Int?
    }

    let id: String
    /// The name shown nearly everywhere: the server's short name, "Sam" or "Sam K." when two friends are called Sam.
    let name: String
    let firstName: String
    /// nil is rhythm None.
    let rhythmDays: Int?
    let birthday: Birthday?
    let pips: Int
    /// On a break today: the day they're back ("YYYY-MM-DD"), or nil for "Until I'm ready". nil when not on a break.
    let onBreak: Break?
    /// The row's one line, worked out by the server in your time zone ("Rhythm 3 days overdue").
    let status: String

    struct Break: Equatable {
        let until: String?
    }
}

/// The Friends list's groups, in the server's "Who needs you" order. Friends on a break are folded at the bottom.
struct FriendGroup: Identifiable, Equatable {
    enum Kind: Equatable {
        case needsYou, thisWeek, everyoneElse, takingABreak
    }

    let kind: Kind
    let friends: [FriendItem]
    var id: Kind { kind }

    var title: String {
        switch kind {
        case .needsYou: "Needs you"
        case .thisWeek: "This week"
        case .everyoneElse: "Everyone else"
        case .takingABreak: "Taking a break"
        }
    }
}

/// Your friends from GET /v1/friends, and adding, changing and deleting them. After a change the list is read again,
/// because the server decides the groups and their order (specs/003-friends, question G).
@MainActor @Observable final class FriendsStore {
    enum State: Equatable {
        case loading
        case loaded([FriendGroup])
        case failed
    }

    private(set) var state = State.loading
    private let api: Client
    /// Reads started, and the latest one whose answer is showing: an older read that finishes late is ignored, so a
    /// list from before midnight never replaces today's (from CodeRabbit).
    private var readsStarted = 0
    private var readShown = 0
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    init(api: Client) { self.api = api }

    /// Every friend, whatever group they're in.
    var all: [FriendItem] {
        guard case .loaded(let groups) = state else { return [] }
        return groups.flatMap(\.friends)
    }

    /// Reads the list. A failed read keeps a list already showing, so going offline doesn't empty the screen.
    func load() async {
        readsStarted += 1
        let read = readsStarted
        do {
            let groups = try await api.listFriends().ok.body.json.groups.map { group in
                FriendGroup(kind: Self.kind(group.group), friends: group.friends.map(Self.item))
            }
            guard read > readShown else { return }
            readShown = read
            state = .loaded(groups)
        } catch {
            Self.log.error("GET /v1/friends failed: \(String(describing: type(of: error)), privacy: .public)")
            if case .loaded = state { return }
            state = .failed
        }
    }

    /// Adds a friend with POST /v1/friends. Only the name and rhythm are needed; "How close are you?" isn't sent, it
    /// only picked the rhythm. Answers whether the server added them.
    func add(name: String, rhythmDays: Int?, birthday: FriendItem.Birthday?) async -> Bool {
        let body = Operations.addFriend.Input.Body.jsonPayload(
            firstName: name, rhythmDays: rhythmDays,
            birthday: birthday.map { .init(month: $0.month, day: $0.day, year: $0.year) })
        return await answered("POST /v1/friends") {
            if case .created = try await api.addFriend(body: .json(body)) { return true }
            return false
        }
    }

    /// What can change about a friend with PATCH /v1/friends/:id. Only what's set is sent; the rest stays as it is.
    struct Change {
        var firstName: String?
        /// `.some(nil)` is rhythm None.
        var rhythmDays: Int??
        /// `.some(nil)` removes the birthday.
        var birthday: FriendItem.Birthday??
    }

    func change(_ id: String, _ change: Change) async -> Bool {
        let body = Operations.changeFriend.Input.Body.jsonPayload(
            firstName: change.firstName, rhythm: change.rhythmDays.map { .init(days: $0) },
            birthday: change.birthday.flatMap { $0 }.map { .init(month: $0.month, day: $0.day, year: $0.year) },
            removeBirthday: change.birthday.map { $0 == nil ? true : nil } ?? nil)
        return await answered("PATCH /v1/friends/:id") {
            if case .ok = try await api.changeFriend(path: .init(id: id), body: .json(body)) { return true }
            return false
        }
    }

    /// Takes a break from a friend until a day ("YYYY-MM-DD"), or until you're ready (nil): no nudges, the rhythm
    /// stops and pips stay as they are (PUT /v1/friends/:id/break).
    func takeBreak(_ id: String, until: String?) async -> Bool {
        await answered("PUT /v1/friends/:id/break") {
            if case .ok = try await api.takeBreak(path: .init(id: id), body: .json(.init(until: until))) { return true }
            return false
        }
    }

    /// Ends a break today; the rhythm counts again from today (DELETE /v1/friends/:id/break).
    func endBreak(_ id: String) async -> Bool {
        await answered("DELETE /v1/friends/:id/break") {
            if case .ok = try await api.endBreak(path: .init(id: id)) { return true }
            return false
        }
    }

    /// Deletes a friend and your whole history with them, for good (DELETE /v1/friends/:id).
    func delete(_ id: String) async -> Bool {
        await answered("DELETE /v1/friends/:id") {
            if case .noContent = try await api.deleteFriend(path: .init(id: id)) { return true }
            return false
        }
    }

    /// Runs one change, logging only what failed (never the friend's name), and answers whether the server made it.
    /// After a change it reads the list again, so the friend shows where the server now puts them; if that read fails
    /// the change still counts as made, and the list already showing stays (from CodeRabbit).
    private func answered(_ call: String, _ run: () async throws -> Bool) async -> Bool {
        do {
            if try await run() {
                await load()
                return true
            }
            Self.log.error("\(call, privacy: .public) was refused")
        } catch {
            Self.log.error("\(call, privacy: .public) failed: \(String(describing: type(of: error)), privacy: .public)")
        }
        return false
    }

    private typealias ListedGroup = Operations.listFriends.Output.Ok.Body.jsonPayload.groupsPayloadPayload

    private static func kind(_ group: ListedGroup.groupPayload) -> FriendGroup.Kind {
        switch group {
        case .needs_you: .needsYou
        case .this_week: .thisWeek
        case .everyone_else: .everyoneElse
        case .taking_a_break: .takingABreak
        }
    }

    private static func item(_ friend: Components.Schemas.Friend) -> FriendItem {
        FriendItem(
            id: friend.id, name: friend.shortName, firstName: friend.firstName, rhythmDays: friend.rhythmDays,
            birthday: friend.birthday.map { .init(month: $0.month, day: $0.day, year: $0.year) }, pips: friend.pips,
            onBreak: friend.onBreak.map { .init(until: $0.until) }, status: friend.status)
    }
}

/// Rhythms in words, and the answers to "How close are you?" that fill one in (specs/003-friends: closeness is a
/// question, not a column).
enum Rhythm {
    /// The choices on the rhythm sheet (frame Friend/rhythm), in days.
    static let choices = [7, 14, 30, 90, 182, 365]

    /// "Every week", "Every 2 weeks" … or "Every 10 days" for any other number; "No rhythm" for None.
    static func words(_ days: Int?) -> String {
        switch days {
        case nil: "No rhythm"
        case 7: "Every week"
        case 14: "Every 2 weeks"
        case 30: "Every month"
        case 90: "Every 3 months"
        case 182: "Twice a year"
        case 365: "Once a year"
        case 1: "Every day"
        case let days?: "Every \(days) days"
        }
    }

    /// "How close are you?": each answer, the line under it, and the rhythm it fills in (Dunbar's layers, spec F2).
    static let closeness: [(title: String, subtitle: String, days: Int)] = [
        ("Inner circle", "Your closest few, about 5", 7),
        ("Close friends", "About 15", 14),
        ("Good friends", "About 50", 30),
        ("Keeping in touch", "About 150", 90),
    ]
}
