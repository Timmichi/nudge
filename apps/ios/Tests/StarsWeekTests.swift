import Foundation
import NudgeUI
import OpenAPIRuntime
import Testing

@testable import Nudge

/// The week's stars on Today (specs/008-stars-streak, "Stars"): within 50 of the 400 the stars chip shows the week
/// ("370 / 400"), "Full week ★" comes under the pill that reaches it, a friend's other bubbles show what they'd still add
/// right after a done, and the streak and stars page lists each kind's value.
@MainActor struct StarsWeekTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    /// Today with Sam's meet-up (★`meetUp`) and his text (★`text`, no number when 0), and your stars.
    private static func today(week: Int, meetUp: Int = 40, text: Int = 10) -> FakeServer.Answer {
        let bubble = { (id: String, words: String, kind: String, stars: Int) in
            #"""
            {"id":"\#(id)","kind":"promise","nudgeType":null,"text":"\#(words)","details":"","countsAs":"\#(kind)",
             "stars":\#(stars),"day":"2026-12-08","time":null,"state":"open","label":"Promise","line":null,"place":null,
             "firstDay":"2026-12-08","keptYourWord":false,"bonusStars":0,"makesUpForBubbleId":null,
             "friends":[{"id":"sam","shortName":"Sam","state":"open","doneOn":null}],"friend":null}
            """#
        }
        let bubbles = [
            bubble("meet", "Basketball", "meet_up", meetUp), bubble("text", "Send the photos", "text", text),
        ]
        return .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-08","name":"Tue","bubbles":["#
                + bubbles.joined(separator: ",") + #"],"friends":[],"done":0,"total":2}],"#
                + #""stars":{"total":1210,"week":\#(week),"weekLimit":400},"#
                + #""streak":{"days":4,"state":"going","monthRing":false,"wentUp":null,"lost":null},"toSettle":null}"#)
    }

    /// The done answer for `id`, paying `paid` of what it showed.
    private static func kept(_ id: String, paid: Int, noneBecause: String? = nil, weekFull: Bool = false)
        -> FakeServer.Answer
    {
        let none = noneBecause.map { #""\#($0)""# } ?? "null"
        return .json(
            .ok,
            #"{"bubble":{"id":"\#(id)","kind":"promise","nudgeType":null,"text":"Basketball","details":"","#
                + #""countsAs":"meet_up","stars":40,"day":"2026-12-08","time":null,"state":"done","label":"Promise","#
                + #""line":null,"place":null,"firstDay":"2026-12-08","keptYourWord":false,"bonusStars":0,"#
                + #""makesUpForBubbleId":null,"friends":[]},"#
                + #""stars":{"kind":\#(paid),"keptYourWord":0,"noneBecause":\#(none),"weekFull":\#(weekFull)},"#
                + #""starTotal":\#(1210 + paid),"changeId":"change-1","rhythmRenewed":[],"stillWant":null,"streak":null}"#
        )
    }

    private let clock = ManualClock()

    private func store(_ answers: [FakeServer.Answer], transport: FakeServer? = nil) async -> TodayStore {
        let store = TodayStore(
            api: APIClient.make(
                config: config, transport: transport ?? FakeServer(answers), accessToken: { realToken }),
            clock: clock, retryPause: .seconds(1))
        await store.load()
        return store
    }

    private func open(_ store: TodayStore, _ id: String) throws -> TodayBoard.Item {
        try #require(store.board?.days.first?.open.first { $0.id == id })
    }

    // Spec 008, "Stars": the chip shows "370 / 400" within 50 of the limit, from 350; below that, your total. Break: the
    // chip showing the total all week, or the week from the start.
    @Test(arguments: [(349, nil), (350, 350), (370, 370), (400, 400)] as [(Int, Int?)])
    func theStarsChipShowsTheWeekWithin50OfTheLimit(week: Int, shown: Int?) async {
        let store = await store([Self.today(week: week)])
        #expect(store.chipWeek?.stars == shown)
        #expect(store.chipWeek?.limit == (shown == nil ? nil : 400))
        #expect(store.starTotal == 1210)
    }

    // The limit is the server's. Break: a number written into the app, so a change of the limit leaves old phones wrong,
    // or a guess at it when the server doesn't say (today's staging).
    @Test func theLimitIsTheOneTheServerSends() {
        #expect(TodayStore.chipWeek(560, limit: 600, flying: 0).map { [$0.stars, $0.limit] } == [560, 600])
        #expect(TodayStore.chipWeek(560, limit: nil, flying: 0) == nil)
    }

    // The pill that reaches the 400 pays what's left ("Met up with Sam ★ +30") and brings "Full week ★" under it.
    // Break: the answer's weekFull not reaching the pill.
    @Test func thePillThatReachesTheLimitBringsFullWeek() async throws {
        let store = await store([Self.today(week: 370), Self.kept("meet", paid: 30, weekFull: true)])
        await store.keep(try #require(open(store, "meet").promise))
        #expect(
            store.pill?.kind == .done(.meetUp, "Sam", stars: 30, keptYourWord: 0, noStars: nil, weekFull: true))
        #expect(store.chipWeek?.stars == 400)
    }

    // The week moves at once by the bubble's number, then by what was really paid: a ★40 meet-up that paid nothing
    // (Sam already earned today) leaves 360 at 360, not "400 / 400". Today can't be read again here (offline), so only
    // the answer can put it right. Break: the week left at what the bubble showed.
    @Test func theWeekEndsOnWhatTheDonePaidNotWhatTheBubbleShowed() async throws {
        let store = await store([Self.today(week: 360), Self.kept("meet", paid: 0, noneBecause: "friend_today")])
        await store.keep(try #require(open(store, "meet").promise))
        #expect(store.chipWeek?.stars == 360)
    }

    // Two dones at once, the older answer last: each settles the week by what it paid. At 370, Basketball (★40) waits
    // to try again while Sam's text (★10) goes through and pays 10; then Basketball pays nothing (Sam already earned
    // today): 380. Today can't be read again here, so only the answers can put it right. Break: only the newest answer
    // settling the week, so the meet-up's 40 stays and the chip shows "400 / 400".
    @Test func overlappingDonesEachSettleTheWeek() async throws {
        let transport = FakeServer([Self.today(week: 370)])
        let store = await store([], transport: transport)
        transport.answers = [.offline]
        let meet = try #require(open(store, "meet").promise)
        let text = try #require(open(store, "text").promise)
        let first = Task { await store.keep(meet) }
        await clock.waitForSleepers()
        transport.answers = [Self.kept("text", paid: 10)]
        await store.keep(text)
        transport.answers = [Self.kept("meet", paid: 0, noneBecause: "friend_today")]
        clock.advance(by: .seconds(1))
        await first.value
        #expect(store.chipWeek?.stars == 380)
    }

    // Stars still flying are held back from the chip, and only then is the week checked against 350 and 400: at 390 a
    // ★40 done counts up from "390 / 400", and at 330 it shows the total until the week reaches 350. Break: the 400 cap
    // or the 350 cut applied before the flying stars are taken off ("360 / 400" on the way to 400, or "330 / 400").
    @Test(arguments: [(430, 40, 390), (430, 0, 400), (370, 40, nil), (370, 0, 370)] as [(Int, Int, Int?)])
    func theChipHoldsBackStarsStillFlyingBeforeTheLimits(week: Int, flying: Int, shown: Int?) {
        #expect(TodayStore.chipWeek(week, limit: 400, flying: flying)?.stars == shown)
    }

    // Text Sam, and his meet-up goes from ★40 to ★30 and his other text shows no number, never ★ 0, right after the
    // done. Break: Today not read again after a done, so the bubbles keep their old numbers.
    @Test func aFriendsBubblesTakeTheirNewNumberRightAfterADone() async throws {
        let store = await store([
            Self.today(week: 100), Self.kept("text", paid: 10), Self.today(week: 110, meetUp: 30, text: 0),
        ])
        #expect(try open(store, "meet").stars == 40)
        await store.keep(try #require(open(store, "text").promise))
        #expect(try open(store, "meet").stars == 30)
    }

    // GET /v1/stars, as the streak and stars page lists it: each kind with its own value, in the order of spec 022, point 1. The
    // values are all different here so a swap shows. Break: a kind shown with another kind's value.
    @Test func thePageListsEachKindWithItsOwnValue() async throws {
        let answer = FakeServer.Answer.json(
            .ok,
            #"{"total":1210,"week":370,"weekLimit":400,"values":{"text":1,"call":3,"think_of_them":2,"play":4,"#
                + #""give":5,"help":6,"meet_up":7},"yourself":8}"#)
        let read = try #require(
            await StarsRead.load(
                from: APIClient.make(config: config, transport: FakeServer([answer]), accessToken: { realToken })))
        #expect(read.values.map(\.kind) == [.text, .call, .meetUp, .play, .give, .help, .thinkOfThem])
        #expect(read.values.map(\.stars) == [1, 3, 7, 4, 5, 6, 2])
        #expect(read.week == 370 && read.weekLimit == 400)
    }
}
