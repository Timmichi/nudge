import Contacts
import Foundation
import Testing

@testable import Nudge

/// The setup's picks before sign-in (specs/019-first-setup, steps 3 to 5).
@MainActor struct SetupFlowTests {
    private func flow(_ first: String = "Leo", _ last: String = "Park") -> SetupFlow {
        let flow = SetupFlow(at: .friend)
        flow.type(first: first, last: last)
        return flow
    }

    /// Break: a screen left out, or Next running off the end.
    @Test func goesThroughTheStepsAndBack() {
        let flow = SetupFlow()
        flow.back()
        #expect(flow.step == .opening)
        for step in SetupFlow.Step.allCases.dropFirst() {
            flow.next()
            #expect(flow.step == step)
        }
        flow.next()
        #expect(flow.step == SetupFlow.Step.allCases.last)
    }

    /// Break: the opening plays from the start when you go back to it.
    @Test func goingBackToTheOpeningDoesNotReplayIt() {
        let flow = SetupFlow()
        #expect(!flow.sawOpening)
        flow.next()
        flow.back()
        #expect(flow.step == .opening && flow.sawOpening)
    }

    /// Break: Leo's rhythm and news saved for Sam after you go back and pick Sam.
    @Test func someoneElseStartsOver() {
        let flow = flow()
        flow.answer(rhythmDays: 14)
        flow.answer(.job)
        flow.type(first: " Leo ", last: "Park")
        #expect(flow.friend.rhythmDays == 14 && flow.news == .job)
        flow.type(first: "Sam", last: "")
        #expect(flow.friend.firstName == "Sam" && flow.friend.rhythmDays == nil && flow.news == nil)
    }

    /// Break: a card's delayed move, or a second Return, skipping the screen after its own.
    @Test func aScreenMovesOnOnlyFromItself() {
        let flow = flow()
        flow.next(from: .friend)
        flow.next(from: .friend)
        #expect(flow.step == .closeness)
        flow.back()
        flow.next(from: .closeness)
        #expect(flow.step == .friend)
    }

    /// A contact with only a number, its name typed. Break: going back drops the contact, or Sam gets Leo's number.
    @Test func aContactKeepsItsNumberUntilTheNameChanges() {
        let contact = CNMutableContact()
        let flow = SetupFlow()
        #expect(!flow.pick(PickedContact(contact)))
        for _ in 1...2 {
            flow.type(first: "Leo", last: "")
            #expect(flow.friend.firstName == "Leo" && flow.friend.contactId == contact.identifier)
        }
        flow.answer(.job)
        flow.type(first: "Sam", last: "")
        #expect(flow.friend.firstName == "Sam" && flow.friend.contactId == nil && flow.news == nil)
    }

    /// Break: you give up on a contact with no name, type Sam, and Sam gets that contact's number.
    @Test func closingTheNameFieldsDropsAContactWithNoName() {
        let flow = SetupFlow()
        #expect(!flow.pick(PickedContact(CNMutableContact())))
        flow.closeName()
        flow.type(first: "Sam", last: "")
        #expect(flow.friend.firstName == "Sam" && flow.friend.contactId == nil)
        flow.closeName()
        #expect(flow.friend.firstName == "Sam")
    }

    /// Break: a pasted name longer than the server's 60 letters, so saving fails after sign-in.
    @Test func namesFitTheServer() {
        #expect(flow(String(repeating: "a", count: 80), "").friend.firstName.count == 60)
    }

    /// Break: an emoji in the middle of a sentence, or a name with no words for its face.
    @Test func theirNameReadsWellInASentence() {
        #expect(flow("Leo 🌮", "").name == "Leo")
        #expect(flow("Leo", "").fullName == "Leo")
    }

    /// Break: "asked about the new job" when you called about something else, or a day that isn't a full 2 weeks on.
    @Test func saysWhatYouDidAndWhenNext() throws {
        let flow = flow()
        #expect(flow.didWords == nil)
        flow.answer(rhythmDays: 14)
        flow.answer(.job)
        let evening = try #require(
            Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 21)))
        flow.finish(.text, asked: true, now: evening)
        #expect(flow.didWords == "asked Leo about the new job")
        #expect(flow.didOn == "2026-12-27")
        #expect(flow.nextDay == "Sun Jan 10")
        flow.finish(.give, asked: false, now: evening)
        #expect(flow.didWords == "gave Leo something")
        flow.answer(.typed("got a puppy"))
        flow.finish(.text, asked: true, now: evening)
        #expect(flow.didWords == "texted Leo")
    }

    /// Break: a bubble that asks about something you didn't say, or your own words run into a sentence.
    @Test(
        arguments: [
            (SetupNews.job, "Ask about the new job", "Hey Leo, how’s the new job going? I want to hear about it."),
            (.moved, "Ask about the new place", "Hey Leo, how’s the new place? Are you settled in yet?"),
            (.trip, "Ask about the trip", "Hey Leo, when do you leave for your trip? Tell me where you’re going."),
            (.hardWeek, "Ask about the week", "Hey Leo, how are you doing this week? I’m around if you want to talk."),
            (.typed("got a puppy"), "Ask how it’s going", "Hey Leo, it’s been a while. How have you been?"),
            (nil, "Say hi", "Hey Leo, it’s been a while. How have you been?"),
        ] as [(SetupNews?, String, String)])
    func theFirstIdeaIsAboutWhatsNew(news: SetupNews?, title: String, text: String) {
        #expect(SetupIdea.all(for: news, name: "Leo").first == SetupIdea(title: title, text: text))
    }
}
