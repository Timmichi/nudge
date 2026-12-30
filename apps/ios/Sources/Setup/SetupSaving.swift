import Foundation
import NudgeUI
import Observation

/// What the first-time setup holds on the phone until you sign in (specs/019-first-setup, steps 3 to 6).
struct SetupPicks {
    var friend: FriendsStore.NewFriend
    /// What you're hoping for, kept with your account.
    var hopes: [Hope] = []
    /// What's new with them, for a note on their page; empty saves none.
    var news = ""
    /// What you did from the first bubble; nil after "Not now".
    var did: CountsAs?
    /// The day you did it ("2026-12-27"), kept with it: signing in or trying again can come after midnight.
    var didOn = NudgeDay.of(.now)
    /// Someone you miss, for later.
    var missed: FriendsStore.NewFriend?
}

/// Saves the setup's picks once you're signed in, in order: the time zone and hopes, the friend, the note, what you did,
/// then someone you miss (specs/019-first-setup, "Rules"). A part that's saved isn't sent again, so Try again carries on from the one that
/// failed and never adds the friend twice.
@MainActor @Observable final class SetupSaving {
    /// The part that couldn't be saved, for the words on screen.
    enum Part: Equatable {
        case friend, news, did, missed
    }

    enum State: Equatable {
        case waiting, saving
        /// Every part that isn't saved.
        case failed([Part])
        case saved(FriendItem)
    }

    private(set) var state = State.waiting
    /// What's new mentioned suicide or self-harm: the note isn't saved and the crisis screen shows.
    var crisisShown = false
    /// The same picks for every try, so a resend is never answered with something else that was saved.
    private let picks: SetupPicks
    private let api: Client
    private let clock: any Clock<Duration>
    private let retryPause: Duration
    @ObservationIgnored private(set) var friend: FriendItem?
    @ObservationIgnored private(set) var missed: FriendItem?
    @ObservationIgnored private var newsSaved = false
    @ObservationIgnored private(set) var didSaved = false
    /// Made once, so a resend of either answers with what was already saved.
    private let newsId = UUID()
    private let didId = UUID()

    init(
        _ picks: SetupPicks, api: Client, clock: any Clock<Duration> = ContinuousClock(),
        retryPause: Duration = .seconds(2)
    ) {
        self.picks = picks
        self.api = api
        self.clock = clock
        self.retryPause = retryPause
    }

    /// Closing the app now loses the note or someone you miss at most. Going through the setup again could save what you
    /// did twice.
    var isKept: Bool {
        switch state {
        case .saved: true
        case .failed(let parts): !parts.contains(.friend) && !parts.contains(.did)
        case .waiting, .saving: false
        }
    }

    /// Saves what isn't saved yet. A second tap while it runs does nothing.
    func save(timeZone: String = TimeZone.current.identifier) async {
        guard state != .saving else { return }
        if case .saved = state { return }
        state = .saving
        if friend == nil {
            guard
                await AccountSync.send(timeZone: timeZone, hopes: picks.hopes.isEmpty ? nil : picks.hopes, to: api)
                    == .ready
            else {
                state = .failed(unsaved)
                return
            }
            friend = await findOrAdd(picks.friend)
        }
        guard let friend else {
            state = .failed(unsaved)
            return
        }
        // What you did is saved even when the note can't be (today's note may be in Recently deleted): you did text them.
        await saveNews(for: friend.id)
        await saveDid(for: friend.id)
        if missed == nil, let new = picks.missed { missed = await findOrAdd(new) }
        state = unsaved.isEmpty ? .saved(friend) : .failed(unsaved)
    }

    private var news: String {
        RememberAsk.fitted(picks.news.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var unsaved: [Part] {
        var parts: [Part] = []
        if friend == nil { parts.append(.friend) }
        if !newsSaved, !news.isEmpty { parts.append(.news) }
        if !didSaved, picks.did != nil { parts.append(.did) }
        if missed == nil, picks.missed != nil { parts.append(.missed) }
        return parts
    }

    /// Your friend from the same contact or with the same name, as they are; else added, or brought back from Recently
    /// deleted. The list is read first on every try: an add whose answer was lost may well have gone through.
    private func findOrAdd(_ new: FriendsStore.NewFriend) async -> FriendItem? {
        let friends = FriendsStore(api: api)
        await friends.load()
        // Without the list there's no telling whether they're already on it.
        guard case .loaded = friends.state else { return nil }
        if let known = Self.match(new, in: friends.all) { return known }
        let before = Set(friends.all.map(\.id))
        /// Them on the list, read once more if it couldn't be read right after the change.
        func find(_ them: ([FriendItem]) -> FriendItem?) async -> FriendItem? {
            if let found = them(friends.all) { return found }
            await friends.load()
            return them(friends.all)
        }
        switch await friends.add(new) {
        case .added: return await find { list in list.first { !before.contains($0.id) } }
        case .inRecentlyDeleted(let id):
            guard await friends.restore(id, contactId: new.contactId) else { return nil }
            return await find { list in list.first { $0.id == id } }
        case .failed: return nil
        }
    }

    /// The server's own rule for the same person (friends/routes.ts): the same contact, or the same whole name whatever
    /// the capitals, unless both are linked to different contacts (two people called Sam Kim). With two of that name it
    /// can't tell which you mean, so neither.
    static func match(_ new: FriendsStore.NewFriend, in friends: [FriendItem]) -> FriendItem? {
        if let contact = new.contactId, let same = friends.first(where: { $0.contactId == contact }) { return same }
        func words(_ parts: [String?]) -> [String] {
            parts.map { ($0 ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        }
        let name = words([new.firstName, new.middleName, new.lastName])
        let same = friends.filter {
            ($0.contactId == nil || new.contactId == nil) && words([$0.firstName, $0.middleName, $0.lastName]) == name
        }
        return same.count == 1 ? same[0] : nil
    }

    private func saveNews(for friendId: String) async {
        let text = news
        guard !newsSaved, !text.isEmpty else { return }
        let answer = await Saving.send("Setup's note", pause: retryPause, clock: clock) { [api, newsId] in
            // The lines call, not NoteCalls.addLine: it's the one that answers "crisis".
            await ChatCalls.addLines(
                api, [(actionId: newsId.uuidString.lowercased(), text: text, friendIds: [friendId])])
        }
        switch answer {
        case .saved: newsSaved = true
        case .refused("crisis"):
            newsSaved = true
            crisisShown = true
        case .refused, .failed: break
        }
    }

    private func saveDid(for friendId: String) async {
        guard !didSaved, let did = picks.did else { return }
        let answer = await Saving.send("Setup's catch-up", pause: retryPause, clock: clock) { [api, didId, picks] in
            await CatchUpCalls.caughtUp(api, friendId: friendId, id: didId.uuidString, countsAs: did, day: picks.didOn)
        }
        if case .saved = answer { didSaved = true }
    }
}
