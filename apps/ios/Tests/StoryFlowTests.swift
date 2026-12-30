import Contacts
import Testing

@testable import Nudge
@testable import NudgeUI

/// Spec 019, screens 3 and 4: what you're hoping for, and who you start with.
@MainActor struct StoryFlowTests {
    private func contact(_ first: String, _ last: String = "") -> PickedContact {
        let contact = CNMutableContact()
        contact.givenName = first
        contact.familyName = last
        contact.phoneNumbers = [.init(label: nil, value: CNPhoneNumber(stringValue: "555 0100"))]
        return PickedContact(contact)
    }

    /// Break: a contact with no name goes on as a friend called nothing.
    @Test func aContactWithNoNameHasToBeNamed() {
        let flow = StoryFlow(at: .friend)
        flow.pick(contact(""))
        #expect(flow.step == .name)
        flow.type(first: " Leo ", last: "")
        #expect(flow.step == .comingUp)
        #expect(flow.friend.firstName == "Leo")
        #expect(flow.numbers.count == 1)
    }

    /// Break: someone you type after picking a contact gets that contact's number, and your text goes to the wrong one.
    @Test func anotherNameLosesTheContactsNumber() {
        let flow = StoryFlow(at: .friend)
        flow.pick(contact("Leo"))
        flow.type(first: "Sam", last: "")
        #expect(flow.friend.contactId == nil)
        #expect(flow.numbers.isEmpty)
    }

    /// Break: Back from naming a contact keeps its number for the next name you type.
    @Test func closingTheNameForgetsANamelessContact() {
        let flow = StoryFlow(at: .friend)
        flow.pick(contact(""))
        flow.closeName()
        flow.type(first: "Sam", last: "")
        #expect(flow.friend.contactId == nil)
        #expect(flow.numbers.isEmpty)
    }

    /// Break: starting with the person you miss also saves them a second time for later.
    @Test func theOneYouStartWithIsNotAlsoForLater() {
        let flow = StoryFlow(at: .friend)
        flow.toggle(.back)
        flow.miss(first: "Priya", last: "", startNow: false)
        #expect(flow.step == .friend)
        #expect(flow.missed?.firstName == "Priya")
        flow.pick(contact("priya"))
        #expect(flow.missed == nil)
    }

    /// Break: someone you miss is saved though you took that hope back.
    @Test func takingTheHopeBackForgetsWhoYouMiss() {
        let flow = StoryFlow(at: .friend)
        flow.toggle(.back)
        flow.miss(first: "Priya", last: "", startNow: false)
        flow.toggle(.back)
        #expect(flow.missed == nil)
    }

    /// Break: you say you miss Priya, then go on with Priya as the one to start with, and both are saved.
    @Test func goingOnWithTheOneYouMissForgetsThem() {
        let flow = StoryFlow(at: .friend)
        flow.toggle(.back)
        flow.type(first: "Priya", last: "")
        flow.go(to: .friend)
        flow.miss(first: "Priya", last: "", startNow: false)
        #expect(flow.missed?.firstName == "Priya")
        flow.go(to: .comingUp)
        #expect(flow.missed == nil)
        // Under a fuller name too.
        flow.miss(first: "Priya", last: "", startNow: false)
        flow.miss(first: "Priya", last: "Shah", startNow: true)
        #expect(flow.missed == nil)
    }

    // MARK: Screens 5 and 6

    /// Break: picking Leo from Contacts a second time wipes the interview you told Nudge about.
    @Test func theSameContactKeepsWhatYouSaid() throws {
        let leo = contact("Leo")
        let flow = StoryFlow(at: .friend)
        flow.pick(leo)
        flow.tell(.interview)
        flow.go(to: .friend)
        flow.pick(leo)
        #expect(flow.news == .interview)
        flow.pick(contact("Leo"))
        #expect(flow.news == nil)
    }

    /// Break: Back after your text leads to "Not now", which forgets that you sent it.
    @Test func aSentTextCantBeUndoneByGoingBack() throws {
        let flow = try leo()
        flow.skipNews()
        flow.remind(nil)
        #expect(flow.back == .text)
        flow.openedMessages()
        flow.texted()
        flow.go(to: .care)
        #expect(flow.back == nil)
    }

    /// A flow that has met Leo, at an hour of Dec 29, 2026 on this phone's clock.
    private func leo(hour: Int = 14) throws -> StoryFlow {
        let now = try #require(
            Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 29, hour: hour)))
        let flow = StoryFlow(at: .friend, now: { now })
        flow.type(first: "Leo", last: "")
        return flow
    }

    /// Break: "Something else" loses what you wrote, or the day you gave.
    @Test func theTextUsesWhatYouSaid() throws {
        let flow = try leo()
        flow.tell(.other)
        flow.typeNews(" the wedding ")
        flow.pickDay("2026-12-31")
        #expect(flow.step == .text)
        #expect(flow.text == "Hey Leo, how are you feeling about the wedding?")

        flow.go(to: .comingUp)
        flow.tell(.interview)
        flow.pickDay("2026-12-31")
        #expect(flow.text == "Good luck Thursday! What time's the interview?")
    }

    /// Break: going back for a look throws away the text you wrote yourself.
    @Test func yourOwnTextStaysUntilTheNewsChanges() throws {
        let flow = try leo()
        flow.tell(.trip)
        flow.pickDay(nil)
        flow.text = "Have fun!"
        flow.go(to: .comingUp)
        flow.pickDay(nil)
        #expect(flow.text == "Have fun!")
    }

    /// Break: a new friend gets the text written for the one before.
    @Test func anotherFriendStartsOver() throws {
        let flow = try leo()
        flow.tell(.trip)
        flow.pickDay(nil)
        flow.go(to: .friend)
        flow.type(first: "Sam", last: "")
        #expect(flow.news == nil)
        #expect(flow.text.isEmpty)

        flow.skipNews()
        flow.go(to: .friend)
        flow.type(first: "Noah", last: "")
        flow.skipNews()
        #expect(flow.text == "Hey Noah! What have you got coming up?")
    }

    /// Break: words about suicide become a text or a reminder in place of the crisis screen.
    @Test func crisisWordsStopTheSetup() throws {
        let flow = try leo()
        flow.tell(.other)
        flow.typeNews("I keep thinking about killing myself")
        flow.pickDay(nil)
        #expect(flow.crisisShown)
        #expect(flow.step == .comingUp)

        let other = try leo()
        other.skipNews()
        other.text = "I keep thinking about killing myself"
        other.remind(other.morning)
        #expect(other.crisisShown)
        #expect(other.step == .text)
        #expect(other.reminder == nil)
    }

    /// Break: opening Messages counts as a text, though you said "Not yet".
    @Test func onlyYourYesCountsAsATextSent() throws {
        let flow = try leo()
        flow.skipNews()
        flow.openedMessages()
        #expect(flow.step == .didText)
        #expect(flow.textedAt == nil)
        flow.texted()
        #expect(flow.textedAt != nil)
        #expect(flow.step == .light)
    }

    /// Break: "This evening" is offered at 6 PM or at night, when it's nearly here or already over.
    @Test(arguments: [(7, false), (8, true), (17, true), (18, false)])
    func thisEveningIsOnlyOfferedByDay(hour: Int, isOffered: Bool) throws {
        let flow = try leo(hour: hour)
        #expect(flow.evening == (isOffered ? .init(day: "2026-12-29", hour: 19) : nil))
    }
}
