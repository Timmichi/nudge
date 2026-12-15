import Testing

@testable import Nudge

/// What the Staging rows say after Next day and Start over (specs/006-nudges, item 8 and "The API"). Tests build in
/// Debug, where the app has these rows (NUDGE_TEST_ERROR_BUTTON is the app target's condition, not this target's).
struct PretendDaysTests {
    private func api(_ transport: StubTransport) -> Client {
        APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: transport,
            accessToken: { realToken })
    }

    // "200 your new today": the row names the day you're on now. Break: showing the raw "2026-12-14", or calling
    // start-over's route for Next day.
    @Test func nextDayNamesTheNewDay() async {
        let transport = StubTransport(json: #"{"today":"2026-12-14"}"#)
        let said = await PretendDays.nextDay(using: api(transport))
        #expect(transport.requests.first?.path == "/v1/debug/next-day?days=1")
        #expect(said == "It's now Mon, Dec 14. Go back to Today for its nudges.")
    }

    // +7 days asks the server for seven nights in one call (Tim, 2026-12-15). Break: the row sending days=1, or
    // nothing, so it moves a single day.
    @Test func plusSevenAsksForSevenNights() async {
        let transport = StubTransport(json: #"{"today":"2026-12-20"}"#)
        let said = await PretendDays.nextDay(using: api(transport), days: 7)
        #expect(transport.requests.first?.path == "/v1/debug/next-day?days=7")
        #expect(said == "It's now Sun, Dec 20. Go back to Today for its nudges.")
    }

    // Start over goes back to the real today and keeps friends, rhythms and birthdays (spec "Pretend days only
    // move forward"). Break: saying friends were cleared too, or calling next-day's route.
    @Test func startOverSaysWhatWentAndWhatStayed() async {
        let transport = StubTransport(json: #"{"today":"2026-12-13"}"#)
        let said = await PretendDays.startOver(using: api(transport))
        #expect(transport.requests.first?.path == "/v1/debug/start-over")
        #expect(
            said
                == "Cleared your bubbles and catch-ups. It's Sun, Dec 13 again. Friends, rhythms and birthdays stayed."
        )
    }

    // Each night saves as it goes, so +7 with no answer may have moved part of the way (code review on #370). Break:
    // telling you to try again, which would add a whole week more.
    @Test func plusSevenWithNoAnswerSaysCheckFirst() async {
        let transport = StubTransport(status: .init(code: 500), json: "{}")
        #expect(await PretendDays.nextDay(using: api(transport), days: 7) == PretendDays.partWay)
    }

    // 409 shares_bubbles and production's 404 each get their own words, for every row. Break: either answer
    // falling through to "Couldn't reach Nudge", which sends you to retry something that will never work.
    @Test(arguments: [(409, PretendDays.sharesBubbles), (404, PretendDays.notHere)])
    func refusalsSayWhy(status: Int, words: String) async {
        let conflict = #"{"error":"shares_bubbles"}"#
        let notFound = #"{"error":"not_found"}"#
        let calls: [(Client) async -> String] = [
            { await PretendDays.nextDay(using: $0) }, { await PretendDays.nextDay(using: $0, days: 7) },
            { await PretendDays.startOver(using: $0) },
        ]
        for call in calls {
            let transport = StubTransport(status: .init(code: status), json: status == 409 ? conflict : notFound)
            #expect(await call(api(transport)) == words)
        }
    }
}
