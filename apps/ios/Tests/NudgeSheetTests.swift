import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// A nudge's details sheet (specs/006-nudges, "Screens"; frames `Sheet/details · rhythm nudge` and
/// `Sheet/details · nudge`): which answers it offers, and its words.
@MainActor struct NudgeSheetTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    /// Today with one nudge for Noah; `extra` adds the fields "A bubble reads" gains in F5.
    private static func today(type: String, label: String, line: String?, extra: String) -> FakeServer.Answer {
        let under = line.map { #""\#($0)""# } ?? "null"
        let nudge =
            #"{"id":"n1","kind":"nudge","nudgeType":"\#(type)","text":"Ask how the new job is going","details":"","#
            + #""countsAs":"call","stars":40,"day":"2026-12-13","time":null,"state":"open","label":"\#(label)","#
            + #""line":\#(under),"place":null,"firstDay":null,"keptYourWord":false,"bonusStars":0,"#
            + #""makesUpForBubbleId":null,"friends":[{"id":"noah","shortName":"Noah","state":"open","doneOn":null}],"#
            + #""writtenBy":"nudge"\#(extra)}"#
        return .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-13","name":"Sun","bubbles":[\#(nudge)],"#
                + #""friends":[],"done":0,"total":1}]}"#)
    }

    private func item(_ answer: FakeServer.Answer) async throws -> TodayBoard.Item {
        let store = TodayStore(
            api: APIClient.make(config: config, transport: FakeServer([answer]), accessToken: { realToken }),
            clock: ManualClock(), retryPause: .seconds(1))
        await store.load()
        return try #require(store.board?.days.first?.open.first)
    }

    private let noah = FriendItem(
        id: "noah", name: "Noah", firstName: "Noah", middleName: nil, lastName: nil, contactId: nil, rhythmDays: 14,
        lastCaughtUpOn: "2026-11-13", birthday: nil, pips: 3, onBreak: nil, status: "Rhythm due Fri")

    // Break: reading the server's notToday wrongly. A locked Not today shown as allowed sends a Not today the server
    // refuses (409 due_today); a birthday nudge given Not today has no Skip, its only no (spec flows 2 and 3).
    @Test func notTodayIsLockedOnTheDueDayAndSkipIsForTheRest() async throws {
        let due = try await item(
            Self.today(
                type: "rhythm", label: "Rhythm · due today", line: "This, or any catch-up today",
                extra: #","rerollsLeft":3,"notToday":"locked_due_today""#))
        #expect(due.nudge?.notToday == .lockedDueToday)
        let early = try await item(
            Self.today(
                type: "rhythm", label: "Rhythm · due Fri", line: "This, or any catch-up by Fri",
                extra: #","rerollsLeft":3,"notToday":"allowed""#))
        #expect(early.nudge?.notToday == .allowed)
        let birthday = try await item(Self.today(type: "birthday", label: "Birthday · Dec 19", line: nil, extra: ""))
        #expect(birthday.nudge?.notToday == nil)
    }

    // Tim, 2026-12-16: "Why is it only on a promise?" A nudge that would renew a friend's rhythm says so under its
    // title, as a promise's sheet does, from the same `renewsRhythmFor`; a rhythm nudge renews its own. Break: the line
    // missing on a just-in-time nudge for a friend whose rhythm is in its window, or shown for a friend with no rhythm.
    @Test func aNudgeSaysWhenDoingItRenewsTheRhythm() async throws {
        let inWindow = try await item(
            Self.today(
                type: "just_in_time", label: "Today only", line: nil,
                extra: #","renewsRhythmFor":[{"friendId":"noah","nextDueOn":"2026-12-27"}]"#))
        #expect(NudgeWords(item: inWindow, nudge: try #require(inWindow.nudge), friend: noah).renews == ["Noah"])
        let noRhythm = try await item(Self.today(type: "just_in_time", label: "Today only", line: nil, extra: ""))
        #expect(NudgeWords(item: noRhythm, nudge: try #require(noRhythm.nudge), friend: nil).renews.isEmpty)
        let rhythm = try await item(
            Self.today(
                type: "rhythm", label: "Rhythm · due Fri", line: "This, or any catch-up by Fri",
                extra: #","rerollsLeft":3,"notToday":"allowed""#))
        #expect(NudgeWords(item: rhythm, nudge: try #require(rhythm.nudge), friend: noah).renews == ["Noah"])
    }

    // Break: a nudge answered on another device (Did it, or Not today, which moves it to tomorrow) leaving its sheet
    // open and empty over Today; or a read that still has the nudge closing it.
    @Test func theSheetClosesOnceItsNudgeIsGone() async throws {
        let rhythm = Self.today(
            type: "rhythm", label: "Rhythm · due Fri", line: "This, or any catch-up by Fri",
            extra: #","rerollsLeft":3,"notToday":"allowed""#)
        let nudge =
            #"{"id":"n1","kind":"nudge","nudgeType":"rhythm","text":"Ask","details":"","countsAs":"call","stars":40,"#
            + #""day":"2026-12-14","time":null,"state":"open","label":"Rhythm","line":null,"place":null,"#
            + #""firstDay":null,"keptYourWord":false,"bonusStars":0,"makesUpForBubbleId":null,"friends":[],"#
            + #""writtenBy":"nudge","rerollsLeft":3}"#
        let empty = #"{"date":"2026-12-13","name":"Sun","bubbles":[],"friends":[],"done":1,"total":1}"#
        let gone = FakeServer.Answer.json(.ok, #"{"hasFriends":true,"rerollsPaused":false,"days":[\#(empty)]}"#)
        let tomorrow = FakeServer.Answer.json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[\#(empty),{"date":"2026-12-14","name":"Mon","#
                + #""bubbles":[\#(nudge)],"friends":[],"done":0,"total":1}]}"#)
        for answered in [gone, tomorrow] {
            let store = TodayStore(
                api: APIClient.make(
                    config: config, transport: FakeServer([rhythm, rhythm, answered]), accessToken: { realToken }),
                clock: ManualClock(), retryPause: .seconds(1))
            await store.load()
            store.sheet = .nudge("n1")
            await store.load()
            #expect(store.sheet?.id == TodaySheet.nudge("n1").id)
            await store.load()
            #expect(store.sheet == nil)
        }
    }

    // spec "A bubble reads": on the birthday itself the server still sends "Birthday · today" for older builds, and
    // `birthdayToday` draws the rainbow look. Break: ignoring it leaves the birthday as a plain blue nudge.
    @Test func theBirthdaysOwnNudgeGetsTheBirthdayLook() async throws {
        let today = try await item(
            Self.today(type: "birthday", label: "Birthday · today", line: nil, extra: #","birthdayToday":true"#))
        #expect(today.kind == .birthdayToday)
    }

    // The words of frame Sheet/details · rhythm nudge with board 4's "renews it" (decided 2026-12-12). Break: the
    // rhythm, the last catch-up or the server's due day dropped, or a pronoun guessed for Noah.
    @Test func aRhythmNudgeSaysWhyItsHere() async throws {
        let item = try await item(
            Self.today(
                type: "rhythm", label: "Rhythm · due Fri", line: "This, or any catch-up by Fri",
                extra: #","rerollsLeft":3,"notToday":"allowed""#))
        let words = NudgeWords(item: item, nudge: try #require(item.nudge), friend: noah)
        #expect(words.eyebrow == "Rhythm nudge · Noah")
        #expect(words.eyebrowEnd == "· due Fri")
        #expect(words.day(today: "2026-12-13") == "Due Fri, from your rhythm")
        #expect(words.why?.title == "Your rhythm")
        #expect(
            words.why?.text
                == "Every 2 weeks with Noah. Last caught up Nov 13. Any catch-up with Noah by Fri renews it.")
    }

    // spec "A bubble reads": a birthday nudge reads "BIRTHDAY · DEC 19" and "Turns 30". Break: either fact lost, or
    // the line pasted in as "Noah Turns 30".
    @Test func aBirthdayNudgeSaysWhoseBirthdayAndTheirAge() async throws {
        let item = try await item(Self.today(type: "birthday", label: "Birthday · Dec 19", line: "Turns 30", extra: ""))
        let words = NudgeWords(item: item, nudge: try #require(item.nudge), friend: noah)
        #expect(words.eyebrow == "Birthday nudge · Noah")
        #expect(words.eyebrowEnd == "· Dec 19")
        #expect(words.why?.text == "Noah's birthday is Dec 19. Noah turns 30.")
    }

    // spec "The API": promising a nudge is POST /bubbles/:id/promise with the card's words and day. Break: sent to the
    // promise-making route (a second bubble, the nudge left open), or a 409 not_open read as saved.
    @Test func promisingANudgeAnswersThatNudge() async throws {
        let promised =
            #"{"id":"n1","kind":"promise","nudgeType":null,"text":"Ask how the new job is going","details":"","#
            + #""countsAs":"call","stars":40,"day":"2026-12-14","time":null,"state":"open","label":"Promise","#
            + #""line":null,"place":null,"firstDay":"2026-12-14","keptYourWord":false,"bonusStars":0,"#
            + #""makesUpForBubbleId":null,"friends":[]}"#
        let transport = FakeServer([.json(.ok, promised), .json(.conflict, #"{"error":"not_open"}"#)])
        let api = APIClient.make(config: config, transport: transport, accessToken: { realToken })
        let fields = PromiseCalls.Fields(
            text: "Ask how the new job is going", details: "", countsAs: .call, day: "2026-12-14", time: nil, place: "",
            friendIds: ["noah"])
        guard case .saved(let saved) = await NudgeCalls.promise(api, id: "n1", actionId: "tap-1", fields) else {
            Issue.record("A 200 should be saved")
            return
        }
        // The promise as the server holds it, to set the card's words against.
        #expect(saved.promise.day == "2026-12-14" && saved.promise.text == "Ask how the new job is going")
        #expect(transport.requests.first?.path == "/v1/bubbles/n1/promise")
        guard case .refused(let reason) = await NudgeCalls.promise(api, id: "n1", actionId: "tap-1", fields) else {
            Issue.record("A 409 should be refused")
            return
        }
        #expect(reason == "not_open")
    }

    // An earlier try may have made the promise (its answer lost) with other words; the server answers that one as
    // it is. Break: the card closing on "Promised" while the server keeps the earlier words (CodeRabbit on #261:
    // A saved, B saved, back to A); or a change sent for a difference a save wouldn't make (spaces, a dropped place).
    @Test func aPromiseAlreadyMadeIsSetAgainstTheCard() {
        let saved = PromiseCalls.Fields(
            text: "Call Noah", details: "", countsAs: .call, day: "2026-12-14", time: nil, place: "",
            friendIds: ["noah"])
        var card = saved
        card.text = "Call Noah about the trip"
        #expect(!saved.sameAsSent(card))
        card = saved
        card.day = "2026-12-15"
        #expect(!saved.sameAsSent(card))
        card = saved
        card.text = "Call Noah "
        card.place = "The café"
        #expect(saved.sameAsSent(card))
    }

    // Break: "Promised" for a promise already made and since called off on another device (the server answers it as
    // it is).
    @Test func aPromiseCalledOffElsewhereIsNotPromised() async {
        let calledOff =
            #"{"id":"n1","kind":"promise","nudgeType":null,"text":"Call Noah","details":"","countsAs":"call","#
            + #""stars":40,"day":"2026-12-14","time":null,"state":"cancelled","label":"Promise","line":null,"#
            + #""place":null,"firstDay":"2026-12-14","keptYourWord":false,"bonusStars":0,"makesUpForBubbleId":null,"#
            + #""friends":[]}"#
        let api = APIClient.make(
            config: config, transport: FakeServer([.json(.ok, calledOff)]), accessToken: { realToken })
        let fields = PromiseCalls.Fields(
            text: "Call Noah", details: "", countsAs: .call, day: "2026-12-14", time: nil, place: "", friendIds: [])
        guard case .refused("not_open") = await NudgeCalls.promise(api, id: "n1", actionId: "tap-1", fields) else {
            Issue.record("A called-off promise should be refused as not open")
            return
        }
    }
}
