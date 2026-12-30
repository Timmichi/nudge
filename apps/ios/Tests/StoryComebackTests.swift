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
    typealias Case = (news: StoryNews, on: String?, day: String, when: String, why: String, what: String)
    nonisolated static let cases: [Case] = [
        (.trip, "2026-12-31", "2026-12-30", "tomorrow", "before Leo's trip", "Wish Leo a good trip"),
        (.trip, "2026-12-30", "2026-12-31", "Thursday", "to hear about Leo's trip", "Ask Leo how it went"),
        (.interview, "2027-01-03", "2027-01-04", "Monday", "to hear about Leo's interview", "Ask Leo how it went"),
        (.job, "2026-12-29", "2026-12-30", "tomorrow", "to hear about Leo's first day", "Ask Leo how it went"),
        (.other, "2026-12-30", "2026-12-31", "Thursday", "to hear about Leo's big day", "Ask Leo how it went"),
        (.job, nil, "2027-01-03", "Sunday", "to ask about Leo's new job", "Ask Leo about the new job"),
        (.other, nil, "2027-01-03", "Sunday", "to ask how Leo's doing", "Ask Leo about the wedding"),
        (.unsure, nil, "2027-01-03", "Sunday", "to help you add a second friend", "Add a second friend"),
    ]

    /// Break: Nudge says it's back on a day it has nothing to do, or the wish for a trip comes after Leo has left.
    @Test(arguments: cases)
    func itsBackForWhatLeoHas(_ this: Case) throws {
        let flow = try leo()
        flow.tell(this.news)
        if this.news == .other { flow.typeNews("the wedding") }
        if this.news != .unsure { flow.pickDay(this.on) }
        let back = flow.comeback
        #expect(back.reminder == .init(day: this.day, hour: 10))
        #expect([back.when, back.why, back.what] == [this.when, this.why, this.what])
        #expect(back.about == (this.news == .unsure ? .nobody : .friend))
    }

    /// Break: you asked to be reminded of the text, and Nudge comes back about something else or without your words.
    @Test func aTextToSendLaterComesFirst() throws {
        let flow = try leo()
        flow.tell(.interview)
        flow.pickDay("2026-12-31")
        flow.text = "Good luck!"
        flow.remind(flow.morning)
        #expect(
            flow.comeback
                == .init(
                    reminder: .init(day: "2026-12-30", hour: 10), when: "tomorrow at 10", why: "to help you text Leo",
                    what: "Text Leo", details: "Good luck!"))
        #expect(flow.comeback.tellMe == "Tell me tomorrow at 10")
    }

    /// Break: on Wednesday the reminder hands you Tuesday's words, "Good luck tomorrow!", for an interview that day.
    @Test(arguments: [
        ("2026-12-29", "Hey Leo, you've been on my mind. How have you been?"),
        ("2026-12-30", "Good luck today! What time's the interview?"),
        ("2026-12-31", "Good luck tomorrow! What time's the interview?"),
    ])
    func aTextForLaterReadsRightThatDay(interview: String, text: String) throws {
        let flow = try leo()
        flow.tell(.interview)
        flow.pickDay(interview)
        flow.remind(flow.morning)
        #expect(flow.comeback.details == text)
    }

    /// Break: someone you miss is forgotten when Leo has nothing coming up.
    @Test func someoneYouMissComesNext() throws {
        let flow = try leo()
        flow.toggle(.back)
        flow.miss(first: "Priya", last: "", startNow: false)
        flow.skipNews()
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
