import Foundation
import Testing

@testable import Nudge

/// Spec 019, "What gets saved" and "Rules": what the story sends once you sign in. It's 2 PM on Tuesday, Dec 29, 2026.
@MainActor struct StorySavingTests {
    private func leo() throws -> StoryFlow {
        let now = try #require(
            Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 14)))
        let flow = StoryFlow(at: .friend, now: { now })
        flow.type(first: "Leo", last: "")
        return flow
    }

    /// Break: "I'm not sure" leaves a note on Leo's page, or the note says "tomorrow", which is wrong a day later.
    @Test func theNoteSaysWhatAndWhichDay() throws {
        let flow = try leo()
        flow.tell(.interview)
        flow.pickDay("2026-12-31")
        #expect(flow.note == "Interview on Thursday, Dec 31")

        let undated = try leo()
        undated.tell(.job)
        undated.pickDay(nil)
        #expect(undated.note == "New job")

        let unsure = try leo()
        unsure.tell(.unsure)
        #expect(unsure.note.isEmpty)
    }

    /// Break: a text you didn't send is saved as a catch-up, which pays stars and moves Leo's due day.
    @Test func onlyATextYouSentIsACatchUp() throws {
        let flow = try leo()
        flow.skipNews()
        flow.openedMessages()
        #expect(flow.picks.did == nil)
        flow.texted()
        #expect(flow.picks.did == .text)
        #expect(flow.picks.didOn == "2026-12-29")
    }

    /// Break: someone you miss gets a rhythm, so you're late with them before you've talked.
    @Test func someoneYouMissHasNoRhythm() throws {
        let flow = try leo()
        flow.toggle(.back)
        flow.miss(first: "Priya", last: "", startNow: false)
        #expect(flow.picks.missed?.firstName == "Priya")
        #expect(flow.picks.missed?.rhythmDays == nil)
        #expect(flow.picks.hopes == [.back])
    }

    /// Break: a reminder whose hour has passed is refused by the server and lost.
    @Test func aReminderWhoseTimeHasPassedWaitsInTodaysTray() throws {
        let flow = try leo()
        flow.skipNews()
        flow.text = "Good luck!"
        flow.remind(.init(day: "2026-12-29", hour: 19))
        let back = flow.comeback
        let evening = back.draft(friendId: "leo", tellsMe: true, at: flow.now())
        #expect(evening.happensOn == "2026-12-29")
        #expect(evening.pings == [.init(day: "2026-12-29", time: "19:00")])

        let late = back.draft(friendId: "leo", tellsMe: true, at: flow.now().addingTimeInterval(24 * 3600))
        #expect(late.happensOn == "2026-12-30")
        #expect(late.pings == [])
        #expect(late.details == "Good luck!")
    }

    /// Break: signed out after a failed save, you start with Sam instead, and the next sign-in still saves Leo.
    @Test func aNewSignInSavesWhatsPickedNow() async throws {
        let flow = try leo()
        flow.go(to: .signIn)
        let refused = FakeServer.Answer.json(.badRequest, #"{"error":"bad_request"}"#)
        await flow.save(to: api(FakeServer([refused])))
        #expect(flow.saving?.state == .failed([.friend]))
        #expect(flow.step == .signIn)
        #expect(!flow.isSaved)
        flow.signedOut()
        flow.type(first: "Sam", last: "")
        #expect(flow.saving == nil)
        #expect(flow.picks.friend.firstName == "Sam")
    }

    /// Spec 015: words the server flags are never saved. Break: they come back in the reminder and its text, or the crisis
    /// screen opens again each time you try to save someone you miss.
    @Test func refusedWordsArentInTheReminder() async throws {
        let flow = try leo()
        flow.toggle(.back)
        flow.miss(first: "Priya", last: "", startNow: false)
        flow.tell(.other)
        flow.typeNews("words only the server knows")
        flow.pickDay(nil)
        flow.remind(flow.morning)
        flow.go(to: .signIn)
        let leo =
            #"{"id":"leo","firstName":"Leo","lastName":null,"shortName":"Leo","contactId":null,"rhythmDays":null,"#
            + #""birthday":null,"pips":3,"lastCaughtUpOn":null,"onBreak":null,"status":"","nudgesADay":1,"#
            + #""birthdayNudges":true}"#
        let list = FakeServer.Answer.json(
            .ok,
            #"{"groups":[{"group":"needs_you","friends":[]},{"group":"this_week","friends":[]},"#
                + #"{"group":"everyone_else","friends":[\#(leo)]},{"group":"taking_a_break","friends":[]}]}"#)
        let refused = FakeServer.Answer.json(.badRequest, #"{"error":"bad_request"}"#)
        let server = FakeServer([
            .json(.ok, meJSON(id: "me", timeZone: "America/New_York")), list,
            .json(.unprocessableContent, #"{"error":"crisis"}"#), refused, refused,
        ])
        await flow.save(to: api(server))
        #expect(flow.crisisShown)
        #expect(flow.saving?.state == .failed([.missed]))
        #expect(flow.isSaved)
        #expect(flow.comeback.what == "Text Leo")
        #expect(!flow.comeback.details.contains("server knows"))

        flow.crisisShown = false
        await flow.save(to: api(server))
        #expect(!flow.crisisShown)
    }

    /// Break: replaying it asks you to sign in again, over the account you're in, or saves what you played with.
    @Test func practiceHasNoSignIn() {
        let flow = StoryFlow(at: .care, practice: true)
        flow.go(to: .signIn)
        #expect(flow.step == .goodbye)

        let skipped = StoryFlow(at: .care, practice: true)
        skipped.skipCare()
        #expect(skipped.step == .goodbye)
    }

    private func api(_ server: FakeServer) -> Client {
        APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: server, accessToken: { realToken })
    }

    /// Break: "I'll check the app myself" still sends a notification.
    @Test func checkingTheAppYourselfSendsNoPing() throws {
        let flow = try leo()
        flow.skipNews()
        let draft = flow.comeback.draft(friendId: nil, tellsMe: false, at: flow.now())
        #expect(draft.happensOn == "2027-01-03")
        #expect(draft.pings == [])
    }
}
