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
        let out = try await board(
            streak: #"{"days":0,"flame":"out","outOn":"2026-12-29","late":[{"friendId":"leo","daysLate":5}],"#
                + #""state":"none","monthRing":false,"wentUp":null,"lost":null}"#)
        #expect(out.flame?.outSince == "Tue, Dec 29")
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

    private func bubble(_ friend: String, late: Int?, nudge: Bool = false) -> String {
        #"{"id":"\#(friend)-\#(nudge ? "nudge" : "promise")-\#(late ?? 0)","kind":"\#(nudge ? "nudge" : "promise")","#
            + #""nudgeType":\#(nudge ? #""rhythm""# : "null"),"text":"Dinner","details":"","countsAs":"meet_up","#
            + #""stars":40,"day":"2026-12-29","time":null,"state":"open","label":"Promise","#
            + #""line":"","place":null,"firstDay":null,"keptYourWord":false,"bonusStars":0,"#
            + #""makesUpForBubbleId":null,"writtenBy":"you","friends":[{"id":"\#(friend)","shortName":"\#(friend)","#
            + #""state":"open","doneOn":null}]\#(late.map { #","daysLate":\#($0)"# } ?? "")}"#
    }

    // The flame page's button opens what's waiting for Leo. Break: it opens another friend's, a promise that isn't late,
    // or nothing.
    @Test func theButtonOpensWhatLeoIsWaitingFor() async throws {
        let late =
            #"{"days":0,"flame":"out","outOn":"2026-12-29","late":[{"friendId":"leo","daysLate":3}],"#
            + #""state":"none","monthRing":false,"wentUp":null,"lost":null}"#
        let due = try await board(
            streak: late,
            bubbles: [bubble("mia", late: 4), bubble("leo", late: nil), bubble("leo", late: 3, nudge: true)])
        guard case .nudge("leo-nudge-3") = due.sheet(forLate: "leo") else {
            Issue.record("It should open Leo's late bubble, not \(String(describing: due.sheet(forLate: "leo")))")
            return
        }
        // Both 3 days late: only keeping the promise ends that.
        let both = try await board(
            streak: late, bubbles: [bubble("leo", late: 3, nudge: true), bubble("leo", late: 3)])
        guard case .card(.edit(let promise)) = both.sheet(forLate: "leo") else {
            Issue.record("It should open the missed promise")
            return
        }
        #expect(promise.id == "leo-promise-3")
        #expect(both.sheet(forLate: "sam") == nil)
    }

    // Break: a promise for today, or one missed after the friend's due day, taken for what puts the flame out.
    @Test func onlyThePromiseTheFriendIsLateFromCounts() async throws {
        let today = try await board(
            streak: #"{"days":22,"flame":"paused","late":[{"friendId":"leo","daysLate":2},"#
                + #"{"friendId":"mia","daysLate":2},{"friendId":"sam","daysLate":1}],"state":"at_risk","#
                + #""monthRing":false,"wentUp":null,"lost":null}"#,
            bubbles: [bubble("leo", late: 2), bubble("mia", late: 1), bubble("sam", late: nil)])
        #expect(today.latePromises == ["leo"])
        // Once it's out a new flame waits for Mia's promise too, though they were late before it was.
        let out = try await board(
            streak: #"{"days":0,"flame":"out","outOn":"2026-12-29","late":[{"friendId":"mia","daysLate":4}],"#
                + #""state":"none","monthRing":false,"wentUp":null,"lost":null}"#,
            bubbles: [bubble("mia", late: 4, nudge: true), bubble("mia", late: 1), bubble("sam", late: nil)])
        #expect(out.latePromises == ["mia"])
        guard case .card(.edit(let promise)) = out.sheet(forLate: "mia") else {
            Issue.record("It should open the missed promise, which a catch-up wouldn't keep")
            return
        }
        #expect(promise.id == "mia-promise-1")
    }

    // Break: a button that does nothing when Leo's old promise has left Today, or that leaves you on Friday's board.
    @Test func theButtonAlwaysGoesSomewhere() async throws {
        let json =
            #"{"hasFriends":true,"rerollsPaused":false,"stars":{"total":340,"week":240},"#
            + #""days":[{"date":"2026-12-31","name":"Today","#
            + #""bubbles":[\#(bubble("mia", late: 4, nudge: true)),\#(bubble("mia", late: 3))],"friends":[],"#
            + #""done":0,"total":2}],"streak":{"days":0,"flame":"out","outOn":"2026-12-29","#
            + #""late":[{"friendId":"leo","daysLate":8},{"friendId":"mia","daysLate":3}],"#
            + #""state":"none","monthRing":false,"wentUp":null,"lost":null}}"#
        let store = TodayStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: StubTransport(json: json),
                accessToken: { realToken }))
        await store.load()
        store.startANewFlame(.friend("mia"))
        #expect(store.sheet != nil)
        #expect(store.friendPage == nil)
        store.startANewFlame(.friend("leo"))
        #expect(store.sheet == nil)
        #expect(store.friendPage == "leo")
        store.startANewFlame(.today)
        #expect(store.goToDay == 0)
        // The flame screen's button goes to the same places, once nothing is over Today (from /code-review). Break: it
        // takes the place of the check-in, open by then.
        store.friendPage = nil
        store.covered = true
        store.catchUp(with: "mia")
        #expect(store.sheet == nil && store.friendPage == nil)
        store.covered = false
        store.catchUp(with: "leo")
        #expect(store.sheet == nil && store.friendPage == "leo")
        store.catchUp(with: "mia")
        // "Do what you promised Mia". Break: it opens their nudge, which is later but doesn't keep the promise.
        guard case .card(.edit(let promise)) = store.sheet else {
            Issue.record("It should open the promise, not \(String(describing: store.sheet))")
            return
        }
        #expect(promise.id == "mia-promise-3")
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

    // Leo was due Wed, Dec 30, so a flame of 22 went out on Sat, Jan 2 (spec 008, "Screens").
    // Break: the wrong person blamed, someone who also has to be caught up with left out, or a button with no
    // one behind it.
    @Test func onceItsOutThePageSaysWhyAndWhoStartsANewOne() throws {
        func out(
            _ late: [(String, Int)], _ today: String, _ promised: Set<String>, _ noRhythms: Bool = false
        ) throws -> FlameOut {
            var flame = flame(.out, late)
            flame.outOn = "2027-01-02"
            flame.gotTo = 22
            return try #require(flame.out(today: today, promised: promised, noRhythms: noRhythms) { names[$0] })
        }
        let leo = try out([("leo", 3)], "2027-01-02", [])
        #expect(leo.title == "It went out on Sat, Jan 2")
        #expect(
            leo.words == "It got to 22 days, then Leo was 3 days late. Catch up with Leo and a new one starts at 1.")
        #expect(leo.button?.title == "Catch up with Leo")
        #expect(leo.button?.next == .friend("leo"))
        // Two days on Leo is 5 days late; it still went out on the third.
        #expect(try out([("leo", 5)], "2027-01-04", []).words == leo.words)
        let two = try out([("leo", 3), ("mia", 3)], "2027-01-02", [])
        #expect(
            two.words
                == "It got to 22 days, then Leo and Mia were 3 days late. Catch up with Leo and Mia and a new one "
                + "starts at 1.")
        #expect(two.button?.title == "See who’s late")
        #expect(two.button?.next == .today)
        // Mia came due after it went out: not why, but a new one waits for them too.
        #expect(
            try out([("leo", 5), ("mia", 1)], "2027-01-04", []).words
                == "It got to 22 days, then Leo was 3 days late. Catch up with Leo and Mia and a new one starts at 1.")
        // Leo is late because of a missed promise: another catch-up doesn't end that.
        let promise = try out([("leo", 3)], "2027-01-02", ["leo"])
        #expect(
            promise.words == "It got to 22 days, then Leo was 3 days late. Keep your promise to Leo and a new one "
                + "starts at 1.")
        #expect(promise.button?.title == "Keep your promise to Leo")
        #expect(
            try out([("leo", 3), ("mia", 3)], "2027-01-02", ["leo"]).words
                == "It got to 22 days, then Leo and Mia were 3 days late. Catch up with Mia, keep your promise to Leo, "
                + "and a new one starts at 1.")
        // A server that doesn't say how far it got.
        var short = flame(.out, [("leo", 3)])
        short.outOn = "2027-01-02"
        #expect(
            short.out(today: "2027-01-02") { names[$0] }?.words
                == "Leo was 3 days late. Catch up with Leo and a new one starts at 1.")
        // You let a promise go: nobody is late, so there's no one to open.
        let letGo = try out([], "2027-01-02", [])
        #expect(letGo.words == "It got to 22 days. A new one starts at 1 on the next day nobody is late.")
        #expect(letGo.button == nil)
        #expect(
            try out([], "2027-01-02", [], true).words
                == "It got to 22 days. None of your friends has a rhythm. Set one and a new flame can start.")
        // Zoe's name hasn't loaded: still late, so nobody is told that they aren't.
        let unknown = try out([("leo", 3), ("zoe", 3)], "2027-01-02", [])
        #expect(
            unknown.words == "It got to 22 days, then Leo was 3 days late. Catch up with everyone who’s late and a new "
                + "one starts at 1.")
        #expect(unknown.button?.next == .today)
        #expect(try out([("zoe", 3)], "2027-01-02", []).button?.next == .today)
        // Today's server doesn't say which day: the page keeps its rule.
        #expect(flame(.out, [("leo", 3)]).out(today: "2027-01-02") { names[$0] } == nil)
    }
}
