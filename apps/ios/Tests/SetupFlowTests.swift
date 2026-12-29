import Contacts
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
        #expect(flow.step == .friend)
        for step in SetupFlow.Step.allCases.dropFirst() {
            flow.next()
            #expect(flow.step == step)
        }
        flow.next()
        #expect(flow.step == SetupFlow.Step.allCases.last)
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

    /// Break: a pasted name longer than the server's 60 letters, so saving fails after sign-in.
    @Test func namesFitTheServer() {
        #expect(flow(String(repeating: "a", count: 80), "").friend.firstName.count == 60)
    }

    /// Break: an emoji in the middle of a sentence, or a name with no words for its face.
    @Test func theirNameReadsWellInASentence() {
        #expect(flow("Leo 🌮", "").name == "Leo")
        #expect(flow("Leo", "").fullName == "Leo")
    }
}
