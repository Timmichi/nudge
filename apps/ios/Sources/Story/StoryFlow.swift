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
        /// The light, the flight and the talk.
        case arrival
        case hopes, help
        case friend, name, missed
        case comingUp, text, didText
        /// Your light reaching your friend, once you've texted.
        case light
        /// What you'd like with them, and how often.
        case care
        case signIn
        /// The day Nudge is back.
        case goodbye
    }

    private(set) var step: Step {
        // The one you start with isn't also someone for later.
        didSet {
            if step == .comingUp, let missed, Self.fullName(of: missed).lowercased() == fullName.lowercased() {
                self.missed = nil
            }
        }
    }
    /// Replayed from Settings: every screen but signing in, and nothing is saved.
    let practice: Bool
    /// You've talked with Nudge, so it doesn't introduce itself again.
    private(set) var hasMet = false
    private(set) var hopes: Set<Hope> = []
    private(set) var friend = FriendsStore.NewFriend(firstName: "")
    /// Their photo and numbers as Contacts handed them over, for the setup's own screens. Neither is ever sent.
    private(set) var photo: Image?
    private(set) var numbers: [ContactNumbers.Number] = []
    /// Someone you miss, saved for later.
    private(set) var missed: FriendsStore.NewFriend?
    /// What your friend has coming up, and when; nil until you say, and when you skip it.
    private(set) var news: StoryNews?
    private(set) var newsDay: String?
    /// What you wrote for "Something else".
    private(set) var typedNews = ""
    var text = ""
    /// Which of the three texts it is.
    private var draft = 0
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

    func meetNudge() {
        hasMet = true
        step = .hopes
    }

    /// Back from this screen; nil where there's nowhere to go back to.
    var back: Step? {
        switch step {
        case .arrival: nil
        case .hopes: .arrival
        case .help: .hopes
        case .friend: hopes.isEmpty ? .hopes : .help
        case .name, .missed: .friend
        case .comingUp: .friend
        case .text: .comingUp
        case .didText, .light, .goodbye: nil
        // Once you've texted, the next screen would only ask whether you want to.
        case .care: textedAt == nil ? .text : nil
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
        step = friend.firstName.isEmpty ? .name : .comingUp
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
        step = .comingUp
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

    /// What they have coming up and the text made from it, for someone new or when it was about suicide or self-harm.
    func forgetNews() {
        tell(nil)
        typedNews = ""
        text = ""
    }

    // MARK: What they have coming up, and the text

    var today: String { StoryTime.today(now()) }
    var hour: Int { StoryTime.hour(now()) }
    /// The days it can be on: today and the next five.
    var days: [String] { (0...5).map { LocalDay.adding($0, to: today) } }
    var morning: StoryReminder { .morning(today: today, hour: hour) }
    var evening: StoryReminder? { .evening(today: today, hour: hour) }

    /// "I'm not sure" needs no day, so it goes on. Nil is "Work or school" before you say which.
    func tell(_ news: StoryNews?) {
        if news != self.news {
            self.news = news
            newsDay = nil
            text = ""
        }
        if news == .unsure { goToText() }
    }

    func typeNews(_ words: String) {
        guard words != typedNews else { return }
        typedNews = words
        text = ""
    }

    /// Nil for "Later or not sure".
    func pickDay(_ day: String?) {
        if day != newsDay { text = "" }
        newsDay = day
        goToText()
    }

    func skipNews() {
        tell(nil)
        goToText()
    }

    private func goToText() {
        if news == .other, CrisisWords.match(typedNews) {
            crisisShown = true
            return
        }
        if text.isEmpty {
            draft = 0
            text = drafts[0]
        }
        step = .text
    }

    private var drafts: [String] { drafts(on: today) }

    private func drafts(on day: String) -> [String] {
        (news ?? .unsure).texts(
            to: name, when: newsDay.map { StoryTime.word(for: $0, today: day) },
            typed: typedNews.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// The text as it reads on the day you send it: "Good luck tomorrow!" is "Good luck today!" by then. Your own words
    /// stay as you wrote them.
    func text(on day: String) -> String {
        guard text == drafts[draft] else { return text }
        if let newsDay, newsDay < day { return StoryNews.unsure.texts(to: name, when: nil)[1] }
        return drafts(on: day)[draft]
    }

    func sayItDifferently() {
        draft = (draft + 1) % drafts.count
        text = drafts[draft]
    }

    /// False, with the crisis screen up, when it's about suicide or self-harm.
    func mayUseText() -> Bool {
        crisisShown = CrisisWords.match(text)
        return !crisisShown
    }

    func openedMessages() {
        openedMessagesAt = now()
        step = .didText
    }

    func texted() {
        textedAt = openedMessagesAt
        reminder = nil
        step = .light
    }

    /// Nil for "No thanks", which keeps nothing you wrote.
    func remind(_ reminder: StoryReminder?) {
        guard reminder == nil || mayUseText() else { return }
        self.reminder = reminder
        textedAt = nil
        step = .care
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
