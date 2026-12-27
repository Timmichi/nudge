import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// The flame's rules in words (specs/008-stars-streak, "The flame"): who is late, the last day to save it, and the day
/// to catch up by. The spec's example: a 22-day flame, Leo due Wed, Dec 30; paused Thu and Fri, out on Sat, Jan 2.
@MainActor struct FlameTests {
    private let names = ["leo": "Leo", "mia": "Mia 🌸", "sam": "Sam"]

    private func flame(_ state: FlameState, _ late: [(String, Int)] = []) -> Flame {
        Flame(state: state, late: late.map { .init(friendId: $0.0, daysLate: $0.1) })
    }

    private func board(streak: String, bubbles: [String] = [], hasFriends: Bool = true) async throws -> TodayBoard {
        let json =
            #"{"hasFriends":\#(hasFriends),"rerollsPaused":false,"stars":{"total":340,"week":240},"#
            + #""days":[{"date":"2026-12-31","name":"Today","bubbles":[\#(bubbles.joined(separator: ","))],"friends":[],"done":0,"total":0}],"#
            + #""streak":\#(streak)}"#
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: StubTransport(json: json),
            accessToken: { realToken })
        guard case .loaded(let board) = await TodayBoard.load(from: api) else {
            throw CocoaError(.coderReadCorrupt)
        }
        return board
    }

    // Break: a paused flame drawn as going or out, who is late lost, or the server's "went up" not reaching the header.
    @Test func todayReadsTheFlame() async throws {
        let paused = try await board(
            streak: #"{"days":22,"flame":"paused","late":[{"friendId":"leo","daysLate":1}],"state":"at_risk","#
                + #""monthRing":false,"wentUp":null,"lost":null}"#)
        #expect(paused.streak == 22)
        #expect(paused.flame == flame(.paused, [("leo", 1)]))
        let up = try await board(
            streak: #"{"days":31,"flame":"going","late":[],"state":"going","monthRing":false,"#
                + #""wentUp":{"from":28,"to":31,"milestone":30},"lost":null}"#)
        #expect(up.flame?.wentUp == .init(from: 28, to: 31, milestone: 30))
    }

    // Today's staging server doesn't send `flame`: the header shows the number as it did. Break: Today failing to open,
    // or a paused look for someone whose server knows no pause.
    @Test func aServerWithoutTheFlameShowsTheNumberAlone() async throws {
        let old = try await board(
            streak: #"{"days":4,"state":"at_risk","monthRing":false,"#
                + #""wentUp":{"from":3,"to":4,"milestone":null},"lost":null}"#)
        #expect(old.streak == 4 && old.flame == nil)
    }

    // A day when no friend has a rhythm pauses the flame too, with nobody late. Break: it burning low, as if someone were a
    // day late.
    @Test func aPauseWithNobodyLateLeavesTheFlameAsItWas() async throws {
        let paused = try await board(
            streak:
                #"{"days":22,"flame":"paused","late":[],"state":"going","monthRing":false,"wentUp":null,"lost":null}"#)
        #expect(paused.flame?.state == .paused && paused.flame?.daysLate == 0 && paused.streak == 22)
        #expect(flame(.paused, [("leo", 2), ("mia", 1)]).daysLate == 2)
    }

    // On the second late day only. Break: the card on the first late day, after the flame is out, or naming someone who
    // has a day left as if they'd save it.
    @Test func theLastDayNamesWhoSavesTheFlame() {
        let words = { (flame: Flame) in flame.lastDayWords { names[$0] } }
        #expect(words(flame(.paused, [("leo", 1)])) == nil)
        #expect(words(flame(.out, [("leo", 3)])) == nil)
        #expect(words(flame(.paused, [("leo", 2), ("sam", 1)])) == "A call or a text to Leo is enough.")
        #expect(
            words(flame(.paused, [("leo", 2), ("mia", 2)])) == "A call or a text each to Leo and Mia is enough.")
    }

    // "A missed promise makes you late too" until you answer it, so no text to Leo ends that. Break: the card says a
    // text is enough, and the flame goes out the next morning.
    @Test func anOpenMissedPromiseHasToBeKept() {
        let words = { (flame: Flame, promised: Set<String>) in flame.lastDayWords(promised: promised) { names[$0] } }
        #expect(words(flame(.paused, [("leo", 2)]), ["leo"]) == "Keep your promise to Leo today.")
        #expect(
            words(flame(.paused, [("leo", 2), ("mia", 2)]), ["mia"])
                == "Call or text Leo, and keep your promise to Mia.")
        let card = flame(.paused, [("leo", 1)]).card(today: "2026-12-31", promised: ["leo"]) { names[$0] }
        #expect(card.words.hasSuffix("third. Keep your promise to Leo by Fri, Jan 1 to save it."))
    }

    // Break: a promise for today, or one missed after the friend's due day, taken for what puts the flame out.
    @Test func onlyThePromiseTheFriendIsLateFromCounts() async throws {
        let promise = { (friend: String, late: Int?) in
            #"{"id":"\#(friend)-\#(late ?? 0)","kind":"promise","nudgeType":null,"text":"Dinner","details":"","#
                + #""countsAs":"meet_up","stars":40,"day":"2026-12-29","time":null,"state":"open","label":"Promise","#
                + #""line":"","place":null,"firstDay":null,"keptYourWord":false,"bonusStars":0,"#
                + #""makesUpForBubbleId":null,"writtenBy":"you","friends":[{"id":"\#(friend)","shortName":"\#(friend)","#
                + #""state":"open","doneOn":null}]\#(late.map { #","daysLate":\#($0)"# } ?? "")}"#
        }
        let today = try await board(
            streak: #"{"days":22,"flame":"paused","late":[{"friendId":"leo","daysLate":2},"#
                + #"{"friendId":"mia","daysLate":2},{"friendId":"sam","daysLate":1}],"state":"at_risk","#
                + #""monthRing":false,"wentUp":null,"lost":null}"#,
            bubbles: [promise("leo", 2), promise("mia", 1), promise("sam", nil)])
        #expect(today.latePromises == ["leo"])
    }

    // Leo was due Wed, Dec 30. On Thu, Dec 31 and Fri, Jan 1 the day to keep it by is Fri, Jan 1. Break: a day off,
    // the wrong year's end, or a promise to keep a flame that's already out.
    @Test func theFlamePageSaysWhoIsLateAndByWhen() {
        let card = { (flame: Flame, today: String) in flame.card(today: today) { names[$0] } }
        let rule =
            "Your flame grows every day nobody is late. It pauses for 2 late days and goes out on the third."
        let first = card(flame(.paused, [("leo", 1)]), "2026-12-31")
        #expect(first.title == "Leo is 1 day late")
        #expect(first.words == rule + " Catch up by Fri, Jan 1 to keep it.")
        let second = card(flame(.paused, [("leo", 2)]), "2027-01-01")
        #expect(second.title == "Leo is 2 days late")
        #expect(second.words == rule + " Catch up by Fri, Jan 1 to keep it.")
        // Sat, Jan 2 with this month's save left: today is the day.
        #expect(
            card(flame(.paused, [("leo", 3)]), "2027-01-02").words == rule + " Catch up by Sat, Jan 2 to keep it.")
        #expect(card(flame(.out, [("leo", 3)]), "2027-01-02") == ("Leo is 3 days late", rule))
        #expect(card(flame(.going), "2026-12-30") == ("How your flame grows", rule))
        // Only Leo has to be caught up with by today; Mia has a day more.
        let two = card(flame(.paused, [("leo", 2), ("mia", 1)]), "2027-01-01")
        #expect(two.title == "Leo and Mia are late")
        #expect(two.words == rule + " Catch up with Leo by Fri, Jan 1 to keep it.")
    }

    /// The flame page's card for a paused flame, from what the server sends.
    private func pausedCard(
        late: String = "", saved: Bool = false, hasFriends: Bool = true
    ) async throws -> (title: String, words: String) {
        let save = saved ? #"{"open":false,"savedToday":true,"nextOn":"2027-02-01"}"# : "null"
        let today = try await board(
            streak: #"{"days":22,"flame":"paused","save":\#(save),"late":[\#(late)],"state":"at_risk","#
                + #""monthRing":false,"wentUp":null,"lost":null}"#, hasFriends: hasFriends)
        return try #require(today.flame).card(today: "2027-01-02") { names[$0] }
    }

    // The words Tim agreed. Break: the rule alone the day you saved it, or a friend who is late again left out.
    @Test func theDayYouSavedItTheCardSaysSo() async throws {
        #expect(
            try await pausedCard(saved: true)
                == ("You saved your flame", "It grows again tomorrow if nobody is late."))
        let late = try await pausedCard(late: #"{"friendId":"leo","daysLate":1}"#, saved: true)
        #expect(late.title == "Leo is 1 day late")
    }

    // Break: a flame that never grows, and nothing says a rhythm is missing; or that said to someone with no friends.
    @Test func withNoRhythmsTheCardSaysToSetOne() async throws {
        #expect(
            try await pausedCard()
                == (
                    "Your flame is paused", "None of your friends has a rhythm. Set one and your flame can grow again."
                ))
        #expect(try await pausedCard(hasFriends: false).title == "How your flame grows")
    }
}
