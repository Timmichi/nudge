import Foundation
import NudgeUI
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

    /// Optional, and only for counting ("What's my ratio of girls to guys?"): Nudge's words use names, and nothing
    /// guesses it from a name (specs/003-friends, "Pronouns"). The raw values are the API's.
    enum Pronouns: String, CaseIterable {
        case she, he, they

        var words: String {
            switch self {
            case .she: "She/her"
            case .he: "He/him"
            case .they: "They/them"
            }
        }
    }

    let id: String
    /// The name shown nearly everywhere: the server's short name, "Sam" or "Sam K." when two friends are called Sam.
    let name: String
    let firstName: String
    let middleName: String?
    let lastName: String?
    /// The phone's Contacts identifier, for their photo; nil when they weren't added from Contacts.
    let contactId: String?
    /// nil is rhythm None.
    let rhythmDays: Int?
    /// The running rhythm's due day ("YYYY-MM-DD"); nil with no rhythm or on a break.
    var rhythmDueOn: String? = nil
    /// A less often rhythm waiting for the next catch-up, or nil.
    var nextRhythm: Int? = nil
    /// What you'd like with them (specs/019-first-setup, screen 7); empty when never picked.
    var hopes: [Hope] = []
    /// "Nudges about Noah a day": 1, 2 or 3.
    var nudgesADay = 1
    var birthdayNudges = true
    /// The last catch-up's day ("YYYY-MM-DD"); nil before the first.
    var lastCaughtUpOn: String? = nil
    let birthday: Birthday?
    var pronouns: Pronouns? = nil
    let pips: Int
    /// On a break today: the day they're back ("YYYY-MM-DD"), or nil for "Until I'm ready". nil when not on a break.
    let onBreak: Break?
    /// The row's one line, worked out by the server in your time zone ("Caught up Dec 3").
    let status: String
    /// Their tag, days late and due day; nil from a server that doesn't send them yet.
    var standing: FriendStanding? = nil
    /// "On time, last 90 days: 13 of 16"; nil when nothing has come due yet, and from a server that doesn't send it.
    var onTime: OnTime? = nil
    /// Stars earned with them; nil from a server that doesn't send them yet.
    var stars: Int? = nil

    struct OnTime: Equatable {
        let good: Int
        let of: Int
    }

    struct Break: Equatable {
        let until: String?
    }

    /// "Priya Anjali Shah": for their page and for search.
    var fullName: String { [firstName, middleName, lastName].compactMap { $0 }.joined(separator: " ") }
    /// "Priya Shah": what the ghost's initials are taken from, the first word of the first name and the last name only
    /// (Priya Anjali Shah is PS, never PA; Mary Jane Shah is MS).
    var initialsName: String {
        [firstName.split(separator: " ").first.map(String.init), lastName].compactMap { $0 }.joined(separator: " ")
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
    /// Changes that went through (added, changed, a break, deleted, caught up, Undo). HomeView reads Today again after
    /// each: Today stays loaded under Friends (spec 009), and a new friend gets nudges, a deleted one's go.
    private(set) var changes = 0
    /// The last "We caught up", until its Undo's time ends.
    private(set) var done: Done?
    @ObservationIgnored private var undone: Done?
    /// A change from the menu, or an Undo, that didn't go through, said under the chips (from CodeRabbit).
    var problem: String?
    /// Runs once a friend is saved with a rhythm: their due day's notifications are on for everyone
    /// (specs/012-reminders, decision 7). HomeView asks iOS's question; a store with nothing set asks nothing.
    var askToNotify: () -> Void = {}
    private let api: Client
    private let lastUpdated: LastUpdated
    /// Reads started, and the latest one whose answer is showing: an older read that finishes late is ignored, so a
    /// list from before midnight never replaces today's (from CodeRabbit).
    private var readsStarted = 0
    /// Goes up each time the server's list shows: a friend's open page reads its own parts again then.
    private(set) var readShown = 0
    @ObservationIgnored private var histories: [String: FriendHistoryStore] = [:]
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    /// - Parameter lastUpdated: told how each read of the list went.
    init(api: Client, lastUpdated: LastUpdated = LastUpdated()) {
        self.api = api
        self.lastUpdated = lastUpdated
    }

    /// What Nudge knows about one of them, for their page.
    func knows(_ id: String) -> FriendKnowsStore { FriendKnowsStore(api: api, friendId: id) }

    /// Your notes about one of them, for their page.
    func notes(_ id: String) -> FriendNotesStore { FriendNotesStore(api: api, friendId: id) }

    /// What happened with one of them, for their page. Kept, so a page opened again starts with what it last showed and
    /// nothing moves while it's read.
    func history(_ id: String) -> FriendHistoryStore {
        if let kept = histories[id] { return kept }
        let history = FriendHistoryStore(api: api, friendId: id)
        histories[id] = history
        return history
    }

    /// Every friend, whatever group they're in.
    var all: [FriendItem] {
        guard case .loaded(let groups) = state else { return [] }
        return groups.flatMap(\.friends)
    }

    /// Shows the list as this phone last read it, when none is showing (specs/020-offline, "Opening"). The server's
    /// answer replaces it. False with nothing to show.
    @discardableResult func openSaved() async -> Bool {
        if case .loaded = state { return true }
        let copy = try? await SavedCopy.$reading.withValue(true) { try await groups() }
        if case .loaded = state { return true }
        guard let copy else { return false }
        state = .loaded(copy)
        lastUpdated.opened(.friends)
        return true
    }

    private func groups() async throws -> [FriendGroup] {
        try await api.listFriends().ok.body.json.groups.map { group in
            FriendGroup(kind: Self.kind(group.group), friends: group.friends.map(Self.item))
        }
    }

    /// Reads the list. A failed read keeps a list already showing, so going offline doesn't empty the screen.
    func load() async {
        readsStarted += 1
        let read = readsStarted
        lastUpdated.started(.friends)
        defer { lastUpdated.ended(.friends) }
        do {
            let groups = try await groups()
            guard read > readShown else { return }
            readShown = read
            state = .loaded(groups)
            lastUpdated.answered(.friends)
        } catch {
            // Cancelled on purpose (Today loaded again, the tab closed): nothing failed. A newer read is on its way.
            guard !Task.isCancelled, read == readsStarted else { return }
            Self.log.error("GET /v1/friends failed: \(String(describing: type(of: error)), privacy: .public)")
            lastUpdated.missed(.friends)
            let opened = await openSaved()
            if !opened { state = .failed }
        }
    }

    /// What repeats with a friend, soonest first; nil when it can't be read.
    func repeats(with id: String) async -> [RepeatItem]? {
        do {
            return try await api.listRegulars(query: .init(friendId: id)).ok.body.json.regulars
                .compactMap { RepeatItem($0) }
        } catch {
            guard !Task.isCancelled else { return nil }
            Self.log.error("GET /v1/regulars failed: \(String(describing: type(of: error)), privacy: .public)")
            return nil
        }
    }

    /// A friend to add. Only the first name is needed; an empty middle or last name isn't sent.
    struct NewFriend {
        var firstName: String
        var middleName = ""
        var lastName = ""
        var contactId: String?
        var rhythmDays: Int?
        var birthday: FriendItem.Birthday?
        var pronouns: FriendItem.Pronouns?
        /// What you'd like with them, from the setup.
        var hopes: [Hope] = []
    }

    /// What adding a friend came to.
    enum Added: Equatable {
        case added
        /// Someone with the same contact or whole name is in Recently deleted: the add sheet asks "Bring back your
        /// history with Sam?" (specs/005-promises, "F2 follow-up").
        case inRecentlyDeleted(id: String)
        case failed
    }

    /// Adds a friend with POST /v1/friends. "How close are you?" isn't sent; it only picked the rhythm. `startFresh`
    /// adds them as someone new even when they match a friend in Recently deleted, who then stays there.
    func add(_ friend: NewFriend, startFresh: Bool = false) async -> Added {
        let body = Operations.addFriend.Input.Body.jsonPayload(
            firstName: friend.firstName, middleName: Self.sent(friend.middleName), lastName: Self.sent(friend.lastName),
            contactId: friend.contactId, rhythmDays: friend.rhythmDays,
            birthday: friend.birthday.map { .init(month: $0.month, day: $0.day, year: $0.year) },
            pronouns: friend.pronouns.flatMap { .init(rawValue: $0.rawValue) },
            hopes: friend.hopes.isEmpty ? nil : friend.hopes.compactMap { .init(rawValue: $0.rawValue) },
            startFresh: startFresh ? true : nil)
        var added = Added.failed
        _ = await answered("POST /v1/friends") {
            switch try await api.addFriend(body: .json(body)) {
            case .created:
                added = .added
                return true
            case .conflict(let conflict):
                // Not a failure: the sheet asks about them. (True only keeps it out of the error log.)
                added = .inRecentlyDeleted(id: try conflict.body.json.id)
                return true
            default:
                return false
            }
        }
        if added == .added, friend.rhythmDays != nil { askToNotify() }
        return added
    }

    /// A friend's pips, by their id; nil until the list has loaded, or for a friend not on it.
    func pips(of id: String) -> Int? {
        guard case .loaded(let groups) = state else { return nil }
        return groups.lazy.flatMap(\.friends).first { $0.id == id }?.pips
    }

    /// Brings a friend back from Recently deleted with everything of theirs (POST /v1/friends/:id/restore). A contact
    /// picked while adding them again is linked when the restored friend has none, so their photo shows.
    func restore(_ id: String, contactId: String? = nil) async -> Bool {
        var unlinked = false
        var hasRhythm = false
        let restored = await answered("POST /v1/friends/:id/restore") {
            guard case .ok(let ok) = try await api.restoreFriend(path: .init(id: id)) else { return false }
            let friend = try ok.body.json
            unlinked = friend.contactId == nil
            hasRhythm = friend.rhythmDays != nil
            return true
        }
        guard restored else { return false }
        // Restored either way; a failed link only means no photo until it's linked from Edit.
        if unlinked, let contactId { _ = await change(id, .init(contactId: .some(contactId))) }
        if hasRhythm { askToNotify() }
        return true
    }

    /// What can change about a friend with PATCH /v1/friends/:id. Only what's set is sent; the rest stays as it is.
    struct Change: Equatable {
        var firstName: String?
        /// For each: `.some("")` clears it.
        var middleName: String?
        var lastName: String?
        /// `.some(nil)` unlinks the contact.
        var contactId: String??
        /// `.some(nil)` is rhythm None.
        var rhythmDays: Int??
        /// `.some(nil)` removes the birthday.
        var birthday: FriendItem.Birthday??
        /// `.some(nil)` clears them.
        var pronouns: FriendItem.Pronouns??
        /// Empty clears them.
        var hopes: [Hope]?
        var nudgesADay: Int?
        var birthdayNudges: Bool?

        /// What Save on Edit friend sends: only what's different from `friend`, or nil when nothing is. An emptied middle
        /// or last name is cleared.
        static func editing(
            _ friend: FriendItem, firstName: String, middleName: String, lastName: String, contactId: String?,
            birthday: FriendItem.Birthday?, pronouns: FriendItem.Pronouns?
        ) -> Change? {
            var change = Change()
            let first = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
            if first != friend.firstName { change.firstName = first }
            let middle = middleName.trimmingCharacters(in: .whitespacesAndNewlines)
            if middle != (friend.middleName ?? "") { change.middleName = middle }
            let last = lastName.trimmingCharacters(in: .whitespacesAndNewlines)
            if last != (friend.lastName ?? "") { change.lastName = last }
            if contactId != friend.contactId { change.contactId = .some(contactId) }
            if birthday != friend.birthday { change.birthday = .some(birthday) }
            if pronouns != friend.pronouns { change.pronouns = .some(pronouns) }
            return change == Change() ? nil : change
        }
    }

    func change(_ id: String, _ change: Change) async -> Bool {
        // An emptied name part, an unlinked contact and unpicked pronouns are cleared with `remove`, since requests never send null.
        var removed: [Operations.changeFriend.Input.Body.jsonPayload.removePayloadPayload] = []
        if let middle = change.middleName, Self.sent(middle) == nil { removed.append(.middleName) }
        if let last = change.lastName, Self.sent(last) == nil { removed.append(.lastName) }
        if case .some(nil) = change.contactId { removed.append(.contactId) }
        if case .some(nil) = change.pronouns { removed.append(.pronouns) }
        let body = Operations.changeFriend.Input.Body.jsonPayload(
            firstName: change.firstName, middleName: change.middleName.flatMap(Self.sent),
            lastName: change.lastName.flatMap(Self.sent), contactId: change.contactId.flatMap { $0 },
            rhythm: change.rhythmDays.map { .init(days: $0) },
            birthday: change.birthday.flatMap { $0 }.map { .init(month: $0.month, day: $0.day, year: $0.year) },
            removeBirthday: change.birthday.map { $0 == nil ? true : nil } ?? nil,
            pronouns: change.pronouns.flatMap { $0 }.flatMap { .init(rawValue: $0.rawValue) },
            hopes: change.hopes.map { $0.compactMap { .init(rawValue: $0.rawValue) } },
            remove: removed.isEmpty ? nil : removed, nudgesADay: change.nudgesADay,
            birthdayNudges: change.birthdayNudges)
        let changed = await answered("PATCH /v1/friends/:id") {
            if case .ok = try await api.changeFriend(path: .init(id: id), body: .json(body)) { return true }
            return false
        }
        if changed, case .some(.some) = change.rhythmDays { askToNotify() }
        return changed
    }

    /// What Save on the rhythm sheet would do with each choice (GET /v1/friends/:id/rhythm-choices). nil when it
    /// couldn't be read; the sheet still saves, without its line.
    func rhythmChoices(_ id: String) async -> [RhythmChoice]? {
        do {
            let read = try await api.getRhythmChoices(path: .init(id: id)).ok.body.json
            return read.choices.map {
                RhythmChoice(rhythm: $0.rhythm, dueOn: $0.dueOn, waitsForCatchUp: $0.waitsForCatchUp)
            }
        } catch {
            guard !Task.isCancelled else { return nil }
            Self.log.error(
                "GET /v1/friends/:id/rhythm-choices failed: \(String(describing: type(of: error)), privacy: .public)")
            return nil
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

    /// Moves a friend and your whole history with them to Recently deleted for 30 days (DELETE /v1/friends/:id).
    func delete(_ id: String) async -> Bool {
        await answered("DELETE /v1/friends/:id") {
            if case .noContent = try await api.deleteFriend(path: .init(id: id)) { return true }
            return false
        }
    }

    /// What "We caught up" made: the done bubble and its change, for Undo, and what it counted as and earned, as the
    /// server saved it.
    struct CaughtUp: Equatable {
        let bubbleId: String
        let changeId: String
        let kind: CountsAs
        let stars: Int
        /// It reached the week's 800: its pill says so, and "Full week ★" plays.
        var weekFull = false
        /// Made by an earlier try whose answer was lost (200): its 10 s of Undo started then, so none is offered now.
        var earlier = false
    }

    struct Done: Equatable {
        let made: CaughtUp
        /// The friend's name, as the pill says it.
        let name: String
    }

    func show(_ made: CaughtUp, with name: String) {
        problem = nil
        let shown = Done(made: made, name: name)
        done = shown
        Task {
            try? await Task.sleep(for: NudgeMotion.undoWindow)
            if done == shown { done = nil }
        }
    }

    /// The done pill for the last "We caught up": what you did, its stars and Undo.
    var pill: ToastStack? {
        guard let done else { return nil }
        let made = done.made
        let stars = made.stars > 0 ? made.stars : nil
        // Saved by an earlier try, whose Undo time has passed: the pill without Undo.
        if made.earlier {
            return ToastStack(
                Toast(made.kind.done(with: done.name), systemImage: made.kind.systemImage, stars: stars),
                message: made.changeId)
        }
        return DoneToast(made.kind, with: done.name, stars: stars, weekFull: made.weekFull) {
            self.undo(done)
        }
        .stack(message: made.changeId)
    }

    /// Undo on the pill for `shown`, whatever shows by now. A second tap while the pill fades out does nothing.
    func undo(_ shown: Done) {
        guard undone != shown else { return }
        undone = shown
        if done == shown { done = nil }
        Task {
            problem = await undo(shown.made) ? nil : "Couldn't undo catching up with \(shown.name). It's still saved."
        }
    }

    /// "We caught up" with POST /v1/friends/:id/caught-up: a done bubble of `countsAs` on `day` ("YYYY-MM-DD"; nil is
    /// today), with what to remember in its details. `id` is the bubble's, made once per sheet, so a retry never makes
    /// a second one. nil when it wasn't saved. Answers as soon as it's saved, so the done pill's 6 s of Undo fit in
    /// the server's 10; the list is read again after.
    func caughtUp(_ friendId: String, id: UUID, countsAs: CountsAs, remember: String, day: String?) async -> CaughtUp? {
        guard let kind = Operations.caughtUp.Input.Body.jsonPayload.countsAsPayload(rawValue: countsAs.rawValue) else {
            Self.log.error("POST /v1/friends/:id/caught-up: no API value for a kind")
            return nil
        }
        let body = Operations.caughtUp.Input.Body.jsonPayload(
            id: id.uuidString.lowercased(), countsAs: kind, details: Self.sent(remember), day: day)
        let made: CaughtUp
        do {
            // 201 made now; 200 made by an earlier try of this same sheet, which is what's shown.
            switch try await api.caughtUp(path: .init(id: friendId), body: .json(body)) {
            case .created(let created):
                let answer = try created.body.json
                made = Self.caughtUp(
                    answer.bubble, changeId: answer.changeId, stars: answer.stars.kind,
                    weekFull: answer.stars.weekFull == true)
            case .ok(let ok):
                let answer = try ok.body.json
                var earlier = Self.caughtUp(
                    answer.bubble, changeId: answer.changeId, stars: answer.stars.kind,
                    weekFull: answer.stars.weekFull == true)
                earlier.earlier = true
                made = earlier
            default:
                Self.log.error("POST /v1/friends/:id/caught-up was refused")
                return nil
            }
        } catch {
            Self.log.error(
                "POST /v1/friends/:id/caught-up failed: \(String(describing: type(of: error)), privacy: .public)")
            return nil
        }
        changes += 1
        Task { await load() }
        return made
    }

    private static func caughtUp(
        _ bubble: Components.Schemas.Bubble, changeId: String, stars: Int, weekFull: Bool
    ) -> CaughtUp {
        CaughtUp(
            bubbleId: bubble.id, changeId: changeId, kind: CountsAs(rawValue: bubble.countsAs.rawValue) ?? .text,
            stars: stars, weekFull: weekFull)
    }

    /// Undo from the done pill (POST /v1/bubbles/:id/undo): takes the catch-up back. False when it's too late (over
    /// 10 s) or didn't go through.
    func undo(_ done: CaughtUp) async -> Bool {
        await answered("POST /v1/bubbles/:id/undo") {
            let answer = try await api.undoChange(
                path: .init(id: done.bubbleId), body: .json(.init(changeId: done.changeId)))
            if case .ok = answer { return true }
            return false
        }
    }

    /// Runs one change, logging only what failed (never the friend's name), and answers whether the server made it.
    /// After a change it reads the list again, so the friend shows where the server now puts them; if that read fails
    /// the change still counts as made, and the list already showing stays (from CodeRabbit).
    private func answered(_ call: String, _ run: () async throws -> Bool) async -> Bool {
        do {
            if try await run() {
                changes += 1
                await load()
                return true
            }
            Self.log.error("\(call, privacy: .public) was refused")
        } catch {
            Self.log.error("\(call, privacy: .public) failed: \(String(describing: type(of: error)), privacy: .public)")
        }
        return false
    }

    /// A name part as sent: trimmed, and left out when empty.
    private static func sent(_ part: String) -> String? {
        let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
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
            id: friend.id, name: friend.shortName, firstName: friend.firstName, middleName: friend.middleName,
            lastName: friend.lastName, contactId: friend.contactId, rhythmDays: friend.rhythmDays,
            rhythmDueOn: friend.rhythmDueOn, nextRhythm: friend.nextRhythm,
            hopes: (friend.hopes ?? []).compactMap { Hope(rawValue: $0.rawValue) }, nudgesADay: friend.nudgesADay,
            birthdayNudges: friend.birthdayNudges, lastCaughtUpOn: friend.lastCaughtUpOn,
            birthday: friend.birthday.map { .init(month: $0.month, day: $0.day, year: $0.year) },
            pronouns: friend.pronouns.flatMap { .init(rawValue: $0.rawValue) }, pips: friend.pips,
            onBreak: friend.onBreak.map { .init(until: $0.until) }, status: friend.status,
            standing: friend.standing.map(FriendStanding.init),
            onTime: friend.onTime.flatMap { $0.of > 0 ? .init(good: $0.good, of: $0.of) : nil }, stars: friend.stars)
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

    /// What a catch-up starts, in a sentence: "a new week", "a new 2 weeks", "a new half year".
    static func stretch(_ days: Int) -> String {
        switch days {
        case 1: "a new day"
        case 7: "a new week"
        case 14: "a new 2 weeks"
        case 30: "a new month"
        case 90: "a new 3 months"
        case 182: "a new half year"
        case 365: "a new year"
        default: "a new \(days) days"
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
