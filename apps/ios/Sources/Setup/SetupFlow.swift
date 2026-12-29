import NudgeUI
import Observation
import SwiftUI

/// Where you are in the first setup and what you've picked so far (specs/019-first-setup). It stays on the phone until
/// you sign in.
@MainActor @Observable final class SetupFlow {
    enum Step: Int, CaseIterable {
        case opening, friend, closeness, news, bubble, signIn, flame, plan, tell
    }

    private(set) var step: Step
    /// Replayed from Settings: every step but signing in, and nothing is saved.
    let practice: Bool
    /// The opening played already, so going back to it lands on its last screen.
    private(set) var sawOpening = false
    private(set) var friend = FriendsStore.NewFriend(firstName: "")
    /// Their photo and numbers as Contacts handed them over, for the setup's own screens. Neither is ever sent.
    private(set) var photo: Image?
    private(set) var numbers: [ContactNumbers.Number] = []
    private(set) var news: SetupNews?
    /// What you did from the first bubble; nil after Not now.
    private(set) var did: CountsAs?
    /// The day you did it: signing in can come after midnight.
    private(set) var didOn = NudgeDay.of(.now)
    /// It was asking about what's new, so Nudge can say so.
    private var askedAboutNews = false
    /// Saving what you picked, from your first sign-in on.
    private(set) var saving: SetupSaving?
    /// The friend as they were saved.
    private(set) var saved: FriendItem?
    /// Your flame and stars as the server counts them; nil when they couldn't be read.
    private(set) var board: TodayBoard?
    /// Your account, once the friend is saved: planning something needs it.
    private(set) var api: Client?
    /// You made a promise with them on the plan step.
    var planned = false

    init(at step: Step = .opening, practice: Bool = false) {
        self.step = step
        self.practice = practice
    }

    /// What they're called inside a sentence.
    var name: String { plainName(friend.firstName) }
    /// First and last name, for their initials.
    var fullName: String { [friend.firstName, friend.lastName].filter { !$0.isEmpty }.joined(separator: " ") }

    func next() { move(by: 1) }
    /// From one screen only: a late tap or timer of the screen that's fading out moves nothing.
    func next(from here: Step) { if step == here { next() } }
    func back() { move(by: -1) }

    private func move(by steps: Int) {
        guard let moved = Step(rawValue: step.rawValue + steps) else { return }
        if step == .opening { sawOpening = true }
        step = practice && moved == .signIn ? .flame : moved
    }

    /// Someone from Contacts. False when their contact has no name: it has to be typed first.
    func pick(_ contact: PickedContact) -> Bool {
        meet(
            .init(
                firstName: Self.fitted(contact.firstName), middleName: Self.fitted(contact.middleName),
                lastName: Self.fitted(contact.lastName), contactId: contact.id, birthday: contact.birthday))
        photo = contact.photo
        numbers = contact.numbers
        return !friend.firstName.isEmpty
    }

    /// A typed name. For a contact without one, or with this same one, it's still that contact. Any other name is
    /// someone else, who mustn't get the contact's number.
    func type(first: String, last: String) {
        let (first, last) = (Self.fitted(first), Self.fitted(last))
        let same = friend.firstName == first && friend.lastName == last
        if friend.contactId != nil, same || friend.firstName.isEmpty {
            friend.firstName = first
            friend.lastName = last
        } else {
            meet(.init(firstName: first, lastName: last))
            photo = nil
            numbers = []
        }
    }

    /// You closed the name fields. A contact with no name yet goes too, so the next name typed doesn't get its number.
    func closeName() {
        guard friend.firstName.isEmpty else { return }
        friend = .init(firstName: "")
        photo = nil
        numbers = []
    }

    /// Someone else starts over: how close and what's new were about the friend before.
    private func meet(_ new: FriendsStore.NewFriend) {
        let same =
            new.contactId == friend.contactId && new.firstName == friend.firstName && new.lastName == friend.lastName
        var new = new
        if same { new.rhythmDays = friend.rhythmDays } else { news = nil }
        friend = new
    }

    func answer(rhythmDays: Int) { friend.rhythmDays = rhythmDays }

    /// What's new; nil for "I'm not sure".
    func answer(_ news: SetupNews?) { self.news = news }

    var ideas: [SetupIdea] { SetupIdea.all(for: news, name: name) }

    func finish(_ did: CountsAs, asked: Bool, now: Date = .now) {
        self.did = did
        didOn = NudgeDay.of(now)
        askedAboutNews = asked
    }

    /// "asked Leo about the new job", or "texted Leo".
    var didWords: String? {
        guard let did else { return nil }
        if askedAboutNews, let topic = news?.topic { return "asked \(name) about \(topic)" }
        return did.inASentence(with: name)
    }

    /// The day Nudge brings them up by: a full stretch after what you did ("Sun Jan 10"). Practice saves nobody to bring up.
    var nextDay: String? {
        practice ? nil : friend.rhythmDays.map { RhythmLine.day(LocalDay.adding($0, to: didOn)) }
    }

    /// Saves everything you picked, then goes on to the flame. A second call while it runs does nothing, and one after a
    /// failure sends only what isn't saved yet.
    func save(to api: Client) async {
        let saving =
            saving
            ?? SetupSaving(.init(friend: friend, news: news?.words ?? "", did: did, didOn: didOn), api: api)
        self.saving = saving
        guard saving.state != .saving else { return }
        await saving.save()
        guard case .saved(let friend) = saving.state, step == .signIn else { return }
        var board: TodayBoard?
        if case .loaded(let read) = await TodayBoard.load(from: api) { board = read }
        show(friend, board: board, api: api)
    }

    /// Your friend and what you did are saved, while Today may still be loading or the note couldn't be saved.
    var isSaved: Bool { saving?.isKept == true }

    /// Something saved leads to a notification (specs/012-reminders, decision 7): a friend with a rhythm, a catch-up or a
    /// promise. It counts what did get saved when a part beside it couldn't be.
    var leadsToNotifications: Bool {
        guard let saving, let friend = saving.friend else { return false }
        return friend.rhythmDays != nil || friend.nextRhythm != nil || saving.didSaved || planned
    }

    /// Signed out before it was saved: the next sign-in saves what's picked by then, to whichever account that is.
    func signedOut() { saving = nil }

    func show(_ friend: FriendItem, board: TodayBoard?, api: Client? = nil) {
        saved = friend
        self.board = board
        self.api = api
        step = .flame
    }

    /// The flame and stars you have now, for practice.
    func practise(with board: TodayBoard?) { self.board = board }

    /// The flame's days, while it burns. Practice shows a paused one too: it's the one on your Today.
    var flameDays: Int? {
        guard let board, board.streak > 0, board.flame?.state == .going || flamePaused else { return nil }
        return board.streak
    }

    var flamePaused: Bool { practice && board?.flame?.state == .paused }

    /// The day their next bubble comes; nil when none is due (no rhythm, or a break). It reads the saved friend: one you
    /// already had keeps their own rhythm.
    var dueOn: String? {
        guard let saved, let due = saved.rhythmDueOn else { return nil }
        // What you did starts a rhythm that was waiting for the next catch-up.
        guard did != nil, let days = saved.nextRhythm ?? saved.rhythmDays else { return due }
        return LocalDay.adding(days, to: didOn)
    }

    struct Earned: Equatable {
        let words: String
        let stars: Int
    }

    /// What your stars came from, when this setup is all there is; else the total.
    var earned: [Earned] {
        guard let total = board?.stars?.total else { return [] }
        let all = [Earned(words: "Your stars", stars: total)]
        guard !practice else { return all }
        var here = [Earned(words: "First friend", stars: Self.firstFriendStars)]
        if let did { here.append(.init(words: did.asAnEntry(with: name), stars: did.stars)) }
        return here.map(\.stars).reduce(0, +) == total ? here : all
    }

    /// Once, for the first friend you add (specs/008-stars-streak, "Stars").
    private static let firstFriendStars = 100

    private static func fitted(_ name: String) -> String {
        TypedLimit.name.fitted(name.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
