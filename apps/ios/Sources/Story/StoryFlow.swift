import NudgeUI
import Observation
import SwiftUI

/// What you're hoping for (specs/019-first-setup, screen 3), as the server keeps it.
enum Hope: String, CaseIterable {
    case closer, steady, back, words, gentle
    case other = "else"

    /// The ones that can also be for one friend, in the page's order.
    static let care: [Hope] = [.closer, .steady, .back, .gentle]

    var title: String {
        switch self {
        case .closer: "Get closer to my closest friends"
        case .steady: "Stop drifting apart from people"
        case .back: "Get back in touch with someone"
        case .words: "Know what to say"
        case .gentle: "Feel less nervous about reaching out"
        case .other: "Something else"
        }
    }
}

/// Where you are in the setup's story and what you've said so far. It all stays on the phone until you sign in.
@MainActor @Observable final class StoryFlow {
    enum Step {
        /// The lights, the flight and the landing.
        case arrival
        case friend, name, missed
        /// Your first bubble: texting them, and what they have coming up if you say so.
        case text, comingUp
        /// Back from Messages: you pop the bubble and your light reaches your friend.
        case light
        /// What you're hoping for, what you'd like with them, and how often.
        case hopes
        case care
        case signIn
        /// The day Nudge is back.
        case goodbye
    }

    private(set) var step: Step {
        // The one you start with isn't also someone for later.
        didSet {
            if step == .text, let missed, Self.fullName(of: missed).lowercased() == fullName.lowercased() {
                self.missed = nil
            }
        }
    }
    /// Replayed from Settings: every screen but signing in, and nothing is saved.
    let practice: Bool
    private(set) var hopes: Set<Hope> = []
    private(set) var friend = FriendsStore.NewFriend(firstName: "")
    /// Their photo and numbers as Contacts handed them over, for the setup's own screens. Neither is ever sent.
    private(set) var photo: Image?
    private(set) var numbers: [ContactNumbers.Number] = []
    /// Someone you miss, saved for later.
    private(set) var missed: FriendsStore.NewFriend?
    /// What your friend has coming up, in your words, and when; empty unless you say.
    private(set) var news = ""
    private(set) var newsDay: String?
    /// Which of the questions you're on.
    private var asked = 0
    /// When you asked to be reminded to text them.
    private(set) var reminder: StoryReminder?
    /// When Messages opened, and the same once you've said you sent it: that's the day it counts.
    private var openedMessagesAt: Date?
    private(set) var textedAt: Date?
    /// What you'd like with them, once you've changed what your hopes suggest.
    private var carePicked: Set<Hope>?
    private var rhythmPicked: Int?
    /// Something you typed was about suicide or self-harm. The setup doesn't go on with those words.
    var crisisShown = false
    /// The words the crisis screen last came up for.
    private var crisisWords: String?
    /// What's saved so far; nil until you sign in.
    var saving: SetupSaving?
    /// Made once, so trying again never makes a second reminder.
    let reminderId = UUID()
    let now: () -> Date

    init(at step: Step = .arrival, practice: Bool = false, now: @escaping () -> Date = { .now }) {
        self.step = step
        self.practice = practice
        self.now = now
    }

    func go(to step: Step) { self.step = practice && step == .signIn ? .goodbye : step }

    /// Back from this screen; nil where there's nowhere to go back to.
    var back: Step? {
        switch step {
        case .arrival: nil
        case .friend: .arrival
        case .name, .missed: .friend
        case .text: .friend
        case .comingUp: .text
        case .light, .goodbye: nil
        // Once you've texted, the screen before would only ask whether you want to.
        case .hopes: textedAt == nil ? .text : nil
        case .care: .hopes
        case .signIn: .care
        }
    }

    func toggle(_ hope: Hope) {
        hopes.formSymmetricDifference([hope])
        if !hopes.contains(.back) { missed = nil }
    }

    /// What they're called inside a sentence.
    var name: String { plainName(friend.firstName) }
    /// First and last name, for their initials.
    var fullName: String { Self.fullName(of: friend) }

    /// Someone from Contacts. Without a name there, it has to be typed first.
    func pick(_ contact: PickedContact) {
        meet(
            .init(
                firstName: Self.fitted(contact.firstName), middleName: Self.fitted(contact.middleName),
                lastName: Self.fitted(contact.lastName), contactId: contact.id, birthday: contact.birthday),
            photo: contact.photo, numbers: contact.numbers)
        step = friend.firstName.isEmpty ? .name : .text
    }

    /// A typed name. For a contact without one, or with this same one, it's still that contact. Any other name is
    /// someone else, who mustn't get the contact's number.
    func type(first: String, last: String) {
        let (first, last) = (Self.fitted(first), Self.fitted(last))
        if friend.contactId != nil, friend.firstName.isEmpty {
            friend.firstName = first
            friend.lastName = last
        } else if friend.firstName != first || friend.lastName != last {
            meet(.init(firstName: first, lastName: last))
        }
        step = .text
    }

    /// Back from typing a name. A contact with no name yet goes too, so the next name typed doesn't get its number.
    func closeName() {
        if friend.firstName.isEmpty { meet(.init(firstName: "")) }
        step = .friend
    }

    /// Someone you miss: kept for later, or the one to start with.
    func miss(first: String, last: String, startNow: Bool) {
        missed = startNow ? nil : .init(firstName: Self.fitted(first), lastName: Self.fitted(last))
        if startNow { type(first: first, last: last) } else { step = .friend }
    }

    private func meet(
        _ new: FriendsStore.NewFriend, photo: Image? = nil, numbers: [ContactNumbers.Number] = []
    ) {
        let isSame = new.contactId != nil && new.contactId == friend.contactId && Self.fullName(of: new) == fullName
        friend = new
        self.photo = photo
        self.numbers = numbers
        // Picked again from Contacts: what you said about them stays.
        guard !isSame else { return }
        forgetNews()
        reminder = nil
        textedAt = nil
        carePicked = nil
        rhythmPicked = nil
    }

    /// What they have coming up, for someone new or when it was about suicide or self-harm.
    func forgetNews() {
        news = ""
        newsDay = nil
        asked = 0
    }

    // MARK: What you could text them

    var today: String { StoryTime.today(now()) }
    var hour: Int { StoryTime.hour(now()) }
    /// The days it can be on: today and the next five.
    var days: [String] { (0...5).map { LocalDay.adding($0, to: today) } }
    var morning: StoryReminder { .morning(today: today, hour: hour) }
    var evening: StoryReminder? { .evening(today: today, hour: hour) }

    /// What they have coming up, and a day or nil for "Later or not sure". The crisis screen shows, and nothing is kept,
    /// when it's about suicide or self-harm.
    func tell(_ words: String, on day: String?) {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !CrisisWords.match(words) else {
            crisisWords = words
            crisisShown = true
            return
        }
        news = words
        newsDay = day
        asked = 0
        step = .text
    }

    /// Back from what they have coming up: what you typed stays, and emptying the box takes it back. Words the crisis
    /// screen has already shown for are dropped, so Back always leads out.
    func leaveNews(_ words: String) {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard words != news, words != crisisWords else { return go(to: .text) }
        guard words.isEmpty else { return tell(words, on: newsDay) }
        forgetNews()
        go(to: .text)
    }

    private var questions: [String] { StoryQuestion.all(for: name, hasNews: !news.isEmpty) }
    var question: String { questions[asked] }
    func askAnother() { asked = (asked + 1) % questions.count }

    func openedMessages() {
        openedMessagesAt = now()
        step = .light
    }

    func texted() {
        textedAt = openedMessagesAt
        reminder = nil
    }

    /// Nil for "No thanks".
    func remind(_ reminder: StoryReminder?) {
        self.reminder = reminder
        textedAt = nil
        step = .hopes
    }

    // MARK: What you'd like with them, and how often

    static let rhythms = [7, 14, 30, 90]

    var care: Set<Hope> { carePicked ?? hopes.intersection(Hope.care) }
    /// Nil for no rhythm: with only Get back in touch there's none until you've talked.
    var rhythmDays: Int? { rhythmPicked ?? (care == [.back] ? nil : care.contains(.closer) ? 14 : 30) }

    func toggleCare(_ hope: Hope) { carePicked = care.symmetricDifference([hope]) }

    func pickRhythm(_ days: Int) { rhythmPicked = days }

    /// Every month, and nothing else.
    func skipCare() {
        carePicked = []
        rhythmPicked = nil
        go(to: .signIn)
    }

    private static func fullName(of friend: FriendsStore.NewFriend) -> String {
        [friend.firstName, friend.lastName].filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func fitted(_ name: String) -> String {
        TypedLimit.name.fitted(name.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
