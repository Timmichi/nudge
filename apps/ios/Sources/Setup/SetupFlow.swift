import NudgeUI
import Observation
import SwiftUI

/// Where you are in the first setup and what you've picked so far (specs/019-first-setup). It stays on the phone until
/// you sign in.
@MainActor @Observable final class SetupFlow {
    enum Step: Int, CaseIterable {
        case friend, closeness, news, bubble
    }

    private(set) var step: Step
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

    init(at step: Step = .friend) { self.step = step }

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
        step = moved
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

    /// The day Nudge brings them up by: a full stretch after what you did ("Sun Jan 10").
    var nextDay: String? {
        friend.rhythmDays.map { RhythmLine.day(LocalDay.adding($0, to: didOn)) }
    }

    private static func fitted(_ name: String) -> String {
        TypedLimit.name.fitted(name.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
