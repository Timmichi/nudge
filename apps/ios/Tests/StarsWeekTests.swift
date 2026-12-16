import Foundation
import NudgeUI
import OpenAPIRuntime
import Testing

@testable import Nudge

/// The week's stars on Today (main spec F7, "Stars"): within 100 of the 800 the stars chip shows the week ("770 /
/// 800"), the pill that reaches it says "week's stars full", and a friend's other bubbles show what they'd still add
/// right after a done.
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

    private func store(_ answers: [FakeServer.Answer]) async -> TodayStore {
        let store = TodayStore(
            api: APIClient.make(config: config, transport: FakeServer(answers), accessToken: { realToken }),
            clock: ManualClock(), retryPause: .seconds(1))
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

    // Main spec F7: the pill that reaches the 800 pays what's left and says so ("Met up with Sam ★ +30 · week's stars
    // full"). Break: the answer's weekFull not reaching the pill.
    @Test func thePillThatReachesTheLimitSaysTheWeeksStarsAreFull() async throws {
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
}
