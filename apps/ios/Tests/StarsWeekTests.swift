import Foundation
import NudgeUI
import OpenAPIRuntime
import Testing

@testable import Nudge

/// The week's stars on Today (main spec F7, "Stars"): within 100 of the 800 the stars chip shows the week ("770 /
/// 800"), "Full week ★" comes under the pill that reaches it, a friend's other bubbles show what they'd still add
/// right after a done, and the stars sheet lists each kind's value.
@MainActor struct StarsWeekTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    /// Today with Sam's meet-up (★`meetUp`) and his text (★`text`, no number when 0), and your stars.
    private static func today(week: Int, meetUp: Int = 80, text: Int = 10) -> FakeServer.Answer {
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
                + #""stars":{"total":1210,"week":\#(week)},"#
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
                + #""countsAs":"meet_up","stars":80,"day":"2026-12-08","time":null,"state":"done","label":"Promise","#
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

    // Main spec F7: "within 100 of it the stars chip shows the week ('770 / 800')"; below that, your total. Break: the
    // chip showing the total all week, or the week from the start.
    @Test(arguments: [(699, nil), (700, 700), (770, 770), (800, 800)] as [(Int, Int?)])
    func theStarsChipShowsTheWeekWithin100OfTheLimit(week: Int, shown: Int?) async {
        let store = await store([Self.today(week: week)])
        #expect(store.chipWeek == shown)
        #expect(store.starTotal == 1210)
    }

    // Main spec F7: the pill that reaches the 800 pays what's left ("Met up with Sam ★ +30") and brings "Full week ★"
    // under it. Break: the answer's weekFull not reaching the pill.
    @Test func thePillThatReachesTheLimitBringsFullWeek() async throws {
        let store = await store([Self.today(week: 770), Self.kept("meet", paid: 30, weekFull: true)])
        await store.keep(try #require(open(store, "meet").promise))
        #expect(
            store.pill?.kind == .done(.meetUp, "Sam", stars: 30, keptYourWord: 0, noStars: nil, weekFull: true))
        #expect(store.chipWeek == 800)
    }

    // The week moves at once by the bubble's number, then by what was really paid: a ★80 meet-up that paid nothing
    // (Sam already earned today) leaves 720 at 720, not "800 / 800". Today can't be read again here (offline), so only
    // the answer can put it right. Break: the week left at what the bubble showed.
    @Test func theWeekEndsOnWhatTheDonePaidNotWhatTheBubbleShowed() async throws {
        let store = await store([Self.today(week: 720), Self.kept("meet", paid: 0, noneBecause: "friend_today")])
        await store.keep(try #require(open(store, "meet").promise))
        #expect(store.chipWeek == 720)
    }

    // Two dones at once, the older answer last: each settles the week by what it paid. At 770, Basketball (★80) waits
    // to try again while Sam's text (★10) goes through and pays 10; then Basketball pays nothing (Sam already earned
    // today): 780. Today can't be read again here, so only the answers can put it right. Break: only the newest answer
    // settling the week, so the meet-up's 80 stays and the chip shows "800 / 800".
    @Test func overlappingDonesEachSettleTheWeek() async throws {
        let transport = FakeServer([Self.today(week: 770)])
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
        #expect(store.chipWeek == 780)
    }

    // Stars still flying are held back from the chip, and only then is the week checked against 700 and 800: at 790 a
    // ★80 done counts up from "790 / 800", and at 650 it shows the total until the week reaches 700. Break: the 800 cap
    // or the 700 cut applied before the flying stars are taken off ("720 / 800" on the way to 800, or "650 / 800").
    @Test(arguments: [(870, 80, 790), (870, 0, 800), (730, 80, nil), (730, 0, 730)] as [(Int, Int, Int?)])
    func theChipHoldsBackStarsStillFlyingBeforeTheLimits(week: Int, flying: Int, shown: Int?) {
        #expect(TodayStore.chipWeek(week, flying: flying) == shown)
    }

    // Main spec F7: "text Sam, and his meet-up goes from ★80 to ★70" and his other text shows no number, never ★ 0,
    // right after the done. Break: Today not read again after a done, so the bubbles keep their old numbers.
    @Test func aFriendsBubblesTakeTheirNewNumberRightAfterADone() async throws {
        let store = await store([
            Self.today(week: 100), Self.kept("text", paid: 10), Self.today(week: 110, meetUp: 70, text: 0),
        ])
        #expect(try open(store, "meet").stars == 80)
        await store.keep(try #require(open(store, "text").promise))
        #expect(try open(store, "meet").stars == 70)
    }

    // GET /v1/stars, as the stars sheet lists it: each kind with its own value, in the main spec's order, then a
    // promise to yourself. The values are all different here so a swap shows. Break: a kind shown with another
    // kind's value.
    @Test func theStarsSheetListsEachKindWithItsOwnValue() async throws {
        let answer = FakeServer.Answer.json(
            .ok,
            #"{"total":1210,"week":770,"weekLimit":800,"values":{"text":1,"call":3,"think_of_them":2,"play":4,"#
                + #""give":5,"help":6,"meet_up":7},"yourself":8}"#)
        let read = try #require(
            await StarsRead.load(
                from: APIClient.make(config: config, transport: FakeServer([answer]), accessToken: { realToken })))
        #expect(read.values.map(\.kind) == [.text, .thinkOfThem, .call, .play, .give, .help, .meetUp])
        #expect(read.values.map(\.stars) == [1, 2, 3, 4, 5, 6, 7])
        #expect(read.week == 770 && read.weekLimit == 800 && read.yourself == 8)
    }
}
