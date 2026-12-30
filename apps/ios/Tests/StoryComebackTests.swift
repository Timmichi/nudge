import Foundation
import Testing

@testable import Nudge

/// Spec 019, screens 7 and 9: how often, and the day Nudge is back. It's 2 PM on Tuesday, Dec 29, 2026.
@MainActor struct StoryComebackTests {
    private func leo() throws -> StoryFlow {
        let now = try #require(
            Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 14)))
        let flow = StoryFlow(at: .friend, now: { now })
        flow.type(first: "Leo", last: "")
        return flow
    }

    /// What Leo has, its day, then the day Nudge is back, how it says so, why, and what for.
    typealias Case = (news: String, on: String?, day: String, when: String, why: String, what: String)
    nonisolated static let cases: [Case] = [
        ("the wedding", "2026-12-29", "2026-12-30", "tomorrow", "to hear how it went for Leo", "Ask Leo how it went"),
        ("the wedding", "2027-01-03", "2027-01-04", "Monday", "to hear how it went for Leo", "Ask Leo how it went"),
        ("the wedding", nil, "2027-01-03", "Sunday", "to ask how Leo's doing", "Ask Leo how it's going"),
        ("", nil, "2027-01-03", "Sunday", "to help you add a second friend", "Add a second friend"),
    ]

    /// Break: Nudge says it's back on a day it has nothing to do, or asks how it went before it's over.
    @Test(arguments: cases)
    func itsBackForWhatLeoHas(_ this: Case) throws {
        let flow = try leo()
        if !this.news.isEmpty { flow.tell(this.news, on: this.on) }
        let back = flow.comeback
        #expect(back.reminder == .init(day: this.day, hour: 10))
        #expect([back.when, back.why, back.what] == [this.when, this.why, this.what])
        #expect(back.details == this.news)
        #expect(back.about == (this.news.isEmpty ? .nobody : .friend))
    }

    /// Break: you asked to be reminded to text Leo, and Nudge comes back about something else or without the question.
    @Test func aTextToSendLaterComesFirst() throws {
        let flow = try leo()
        flow.askAnother()
        flow.remind(flow.morning)
        #expect(
            flow.comeback
                == .init(
                    reminder: .init(day: "2026-12-30", hour: 10), when: "tomorrow at 10", why: "to help you text Leo",
                    what: "Text Leo", details: "What did you and Leo last laugh about?"))
        #expect(flow.comeback.tellMe == "Tell me tomorrow at 10")

        flow.tell("the wedding", on: "2026-12-31")
        #expect(flow.comeback.what == "Text Leo")
        #expect(flow.comeback.details == "the wedding on Thursday, Dec 31")
    }

    /// Break: someone you miss is forgotten when Leo has nothing coming up.
    @Test func someoneYouMissComesNext() throws {
        let flow = try leo()
        flow.toggle(.back)
        flow.miss(first: "Priya", last: "", startNow: false)
        #expect(flow.comeback.what == "Say hi to Priya")
        #expect(flow.comeback.about == .missed)
        #expect(flow.comeback.tellMe == "Tell me on Sunday")
    }

    /// Break: what you'd like with Leo stops deciding how often.
    @Test func whatYoudLikeSuggestsHowOften() throws {
        let flow = try leo()
        #expect(flow.rhythmDays == 30)
        flow.toggle(.closer)
        #expect(flow.care == [.closer])
        #expect(flow.rhythmDays == 14)
        flow.toggleCare(.closer)
        flow.toggleCare(.back)
        #expect(flow.rhythmDays == nil)
        flow.toggleCare(.gentle)
        #expect(flow.rhythmDays == 30)
        flow.pickRhythm(7)
        flow.toggleCare(.closer)
        #expect(flow.rhythmDays == 7)
    }

    /// Break: skipping still saves what your hopes had picked for you.
    @Test func skippingSavesEveryMonthAndNothingElse() throws {
        let flow = try leo()
        flow.toggle(.closer)
        flow.pickRhythm(7)
        flow.skipCare()
        #expect(flow.care.isEmpty)
        #expect(flow.rhythmDays == 30)
    }
}
