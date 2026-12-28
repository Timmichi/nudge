import Foundation
import NudgeUI
import SwiftUI
import Testing

@testable import Nudge

/// "You promised to call Mom today. Was this that call?" (specs/008-stars-streak, "Was this that call?"). Today is Wed,
/// Dec 30.
@MainActor struct WasThatItTests {
    /// A promise on Today, or on `day` when that's later.
    struct Promised {
        var id = "call"
        var kind = "call"
        var day = "2026-12-30"
        var time = "null"
        var late: Int?
        var doneFrom = "2026-12-26"
        var friends = ["mom"]

        var json: String {
            let late = late.map { #""daysLate":\#($0),"doneFrom":"\#(doneFrom)","# } ?? ""
            let friends = friends.map {
                #"{"id":"\#($0)","shortName":"\#($0.capitalized)","state":"open","doneOn":null}"#
            }
            return #"{"id":"\#(id)","kind":"promise","nudgeType":null,"text":"Ring about the trip","details":"","#
                + #""countsAs":"\#(kind)","stars":20,"day":"\#(day)","time":\#(time),"state":"open","label":"Promise","#
                + #""line":null,"place":null,"firstDay":"\#(day)","keptYourWord":true,"bonusStars":10,"#
                + #""makesUpForBubbleId":null,\#(late)"friends":[\#(friends.joined(separator: ","))]}"#
        }
    }

    /// "Catch up with Mom", or a nudge to do something for them.
    static func nudge(_ type: String, _ kind: String = "call") -> String {
        #"{"id":"nudge","kind":"nudge","nudgeType":"\#(type)","text":"Ask about the garden","details":"","#
            + #""countsAs":"\#(kind)","stars":20,"day":"2026-12-30","time":null,"state":"open","label":"Nudge","#
            + #""line":null,"place":null,"firstDay":null,"keptYourWord":false,"bonusStars":0,"#
            + #""makesUpForBubbleId":null,"friends":[{"id":"mom","shortName":"Mom","state":"open","doneOn":null}],"#
            + #""writtenBy":"nudge"}"#
    }

    static func today(_ promises: [Promised], nudge: String? = nil) -> FakeServer.Answer {
        let days = ["2026-12-30", "2026-12-31"].map { day in
            var bubbles = promises.filter { ($0.day > "2026-12-30") == (day > "2026-12-30") }.map(\.json)
            if day == "2026-12-30", let nudge { bubbles.append(nudge) }
            return #"{"date":"\#(day)","name":"Wed","bubbles":[\#(bubbles.joined(separator: ","))],"friends":[],"#
                + #""done":0,"total":1}"#
        }
        return .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[\#(days.joined(separator: ","))],"#
                + #""stars":{"total":340,"week":240,"weekLimit":400},"toSettle":null}"#)
    }

    static func done(_ id: String, _ kind: String, bonus: Int) -> FakeServer.Answer {
        .json(
            kind == "caught_up" ? .created : .ok,
            #"{"bubble":{"id":"\#(id)","kind":"\#(kind)","nudgeType":null,"text":"Call Mom","details":"","#
                + #""countsAs":"call","stars":20,"day":"2026-12-30","time":null,"state":"done","label":"Done","#
                + #""line":null,"place":null,"firstDay":null,"keptYourWord":false,"bonusStars":0,"#
                + #""makesUpForBubbleId":null,"friends":[]},"#
                + #""stars":{"kind":20,"keptYourWord":\#(bonus),"noneBecause":null},"starTotal":370,"#
                + #""changeId":"change-1","rhythmRenewed":[],"stillWant":null}"#)
    }
    private static let kept = done("call", "promise", bonus: 10)

    func store(
        _ promises: [Promised], nudge: String? = nil, clock: ManualClock = ManualClock()
    ) async -> (TodayStore, FakeServer) {
        let (store, server) = await StopRepeatingTests.store(
            Self.today(promises, nudge: nudge), then: [], clock: clock)
        server.today = Self.today(promises, nudge: nudge)
        return (store, server)
    }

    /// Whatever sheet is up, as HomeView shows it.
    struct Sheets: View {
        let store: TodayStore
        /// Offline, so its own reads never take an answer meant for a save.
        let friends = FriendsStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: FakeServer([]),
                accessToken: { realToken }))
        var body: some View {
            if let sheet = store.sheet {
                TodaySheetView(sheet: sheet, store: store, photos: ContactPhotos(), friends: friends).id(sheet.id)
            }
        }
    }

    func press(_ label: String, in view: UIView) async throws {
        #expect(try await VoiceOver.find(label, in: view).accessibilityActivate())
    }

    /// Called, on "Catch up with Mom". A test can't press the tiles (`WhatYouDid` takes a real tap), so this is what one
    /// does.
    private func tapCalled(_ store: TodayStore) throws {
        let nudge = try #require(store.board?.days.first?.open.first { $0.id == "nudge" })
        store.sheet = .nudge("nudge")
        store.logOrAsk(nudge, as: .call) { await store.caughtUp(nudge, by: .call) }
    }

    // The spec's words for each day and kind. Break: a late promise asked about as today's, or "call" for a visit.
    @Test(arguments: [
        ("call", "2026-12-30", "You promised to call Mom today. Was this that call?"),
        ("call", "2026-12-25", "You promised to call Mom on Fri. Was this that call?"),
        ("call", "2026-12-18", "You promised to call Mom on Fri Dec 18. Was this that call?"),
        ("text", "2026-12-29", "You promised to text Mom on Tue. Was this that text?"),
        ("meet_up", "2026-12-30", "You promised to meet up with Mom today. Was this it?"),
    ]) func itSaysWhatYouPromisedAndForWhen(_ kind: String, _ day: String, _ words: String) async throws {
        let late = day == "2026-12-30" ? nil : 1
        let (store, _) = await store([Promised(kind: kind, day: day, late: late)])
        let did = try #require(CountsAs(rawValue: kind))
        #expect(store.wasThatIt(did, with: ["mom"])?.title == words)
    }

    // "Never about another kind, a later day, or for a day the promise can't be kept on." Break: a text asked about as
    // the promised call, tomorrow's call used up today, someone else's, or a day before the promise was made.
    @Test func itAsksOnlyWhenItCouldBeThePromise() async {
        let (store, _) = await store([Promised(late: nil)])
        #expect(store.wasThatIt(.call, with: ["mom"]) != nil)
        #expect(store.wasThatIt(.text, with: ["mom"]) == nil)
        #expect(store.wasThatIt(.call, with: ["leo"]) == nil)
        #expect(store.wasThatIt(.call, with: ["mom"], on: "2026-12-29") == nil)
        let (tomorrow, _) = await self.store([Promised(day: "2026-12-31")])
        #expect(tomorrow.wasThatIt(.call, with: ["mom"]) == nil)
        let (late, _) = await self.store([Promised(day: "2026-12-28", late: 2, doneFrom: "2026-12-27")])
        #expect(late.wasThatIt(.call, with: ["mom"], on: "2026-12-27")?.day == "2026-12-27")
        #expect(late.wasThatIt(.call, with: ["mom"], on: "2026-12-26") == nil)
    }

    // Two that fit: the one longest late. Break: whichever the board has first.
    @Test func theOneLongestLateIsAskedAbout() async {
        let (store, _) = await store([
            Promised(id: "now"), Promised(id: "old", day: "2026-12-26", late: 4),
            Promised(id: "newer", day: "2026-12-29", late: 1),
        ])
        #expect(store.wasThatIt(.call, with: ["mom"])?.promise.id == "old")
    }

    // The worked example: promised to call Mom today, and Call tapped on "Catch up with Mom". Yes: 20 + 10, once. Break:
    // the catch-up saved before you answer, or as well as the promise.
    @Test func yesKeepsThePromiseAndSavesNothingElse() async throws {
        let (store, server) = await store([Promised()], nudge: Self.nudge("rhythm", "text"))
        try tapCalled(store)
        try await VoiceOver.onScreen(Sheets(store: store)) { view in
            _ = try await VoiceOver.find("You promised to call Mom today. Was this that call?", in: view)
            #expect(server.changes.isEmpty)
            server.then(Self.kept)
            try await press("Yes, that was it", in: view)
            #expect(await eventually { store.pill != nil })
        }
        #expect(server.changes == ["POST /v1/bubbles/call/done {}"])
        #expect(store.pill?.kind == .done(.call, "Mom", stars: 20, keptYourWord: 10))
        #expect(store.sheet == nil)
    }

    // The same, No: 20, and the promise is still open. Break: the promise kept anyway, or nothing saved.
    @Test func noSavesWhatYouDidAndLeavesThePromise() async throws {
        let (store, server) = await store([Promised()], nudge: Self.nudge("rhythm", "text"))
        try tapCalled(store)
        try await VoiceOver.onScreen(Sheets(store: store)) { view in
            server.then(Self.done("made", "caught_up", bonus: 0))
            try await press("No, keep my promise", in: view)
            #expect(await eventually { store.pill != nil })
        }
        #expect(server.changes.count == 1)
        #expect(server.changes.first?.hasPrefix("POST /v1/friends/mom/caught-up ") == true)
        #expect(store.board?.days.first?.open.contains { $0.id == "call" } == true)
    }

    // Break: a nudge's Did it going straight through, so the call you promised is still asked of you.
    @Test func didItOnANudgeAsks() async throws {
        let (store, server) = await store([Promised()], nudge: Self.nudge("just_in_time"))
        store.sheet = .nudge("nudge")
        try await VoiceOver.onScreen(Sheets(store: store)) { view in
            try await press("Did it", in: view)
            _ = try await VoiceOver.find("You promised to call Mom today. Was this that call?", in: view)
        }
        #expect(server.changes.isEmpty)
    }

    // Yes on a nudge you ticked off: the promise is kept, the nudge goes too, and Undo brings both back. Break: the nudge
    // staying on Today, where a second Did it would save the same call again, or Undo leaving it gone.
    @Test func yesAnswersTheNudgeYouTickedOff() async throws {
        let (store, server) = await store([Promised()], nudge: Self.nudge("just_in_time"))
        let nudge = try #require(store.board?.days.first?.open.first { $0.id == "nudge" })
        store.logOrAsk(nudge, as: .call) { Issue.record("saved as well") }
        guard case .wasThatIt(let asked, _, _)? = store.sheet else { throw Missing() }
        server.then(Self.kept)
        server.then(Self.done("nudge", "nudge", bonus: 0))
        await store.thatWasIt(asked)
        #expect(await eventually { store.pill?.undo?.nudge != nil })
        #expect(
            server.changes.map { $0.components(separatedBy: " {")[0] } == [
                "POST /v1/bubbles/call/done", "POST /v1/bubbles/nudge/skip",
            ])
        #expect(store.pill?.kind == .done(.call, "Mom", stars: 20, keptYourWord: 10))

        let undo = try #require(store.pill?.undo)
        server.then(.json(.ok, Promised().json))
        server.then(.json(.ok, Self.nudge("just_in_time")))
        await store.undo(undo)
        #expect(
            server.changes.suffix(2).map { $0.components(separatedBy: " {")[0] } == [
                "POST /v1/bubbles/call/undo", "POST /v1/bubbles/nudge/undo",
            ])
    }

    /// The nudge ticked off, then "Yes, that was it".
    private func tickAndSayYes(_ store: TodayStore) async throws {
        let nudge = try #require(store.board?.days.first?.open.first { $0.id == "nudge" })
        store.logOrAsk(nudge, as: .call) { Issue.record("saved as well") }
        guard case .wasThatIt(let asked, _, _)? = store.sheet else { throw Missing() }
        await store.thatWasIt(asked)
    }

    /// "Yes, that was it" on a nudge ticked off, with the server's answer to the nudge's Skip held back.
    private func yesWithTheSkipStillOut(
        clock: ManualClock = ManualClock()
    ) async throws -> (TodayStore, FakeServer, FakeServer.Held) {
        let (store, server) = await store([Promised()], nudge: Self.nudge("just_in_time"), clock: clock)
        let skip = FakeServer.Held(Self.done("nudge", "nudge", bonus: 0))
        server.then(Self.kept)
        server.then(.held(skip))
        try await tickAndSayYes(store)
        await skip.sent()
        return (store, server, skip)
    }

    private func sent(_ server: FakeServer) -> [String] { server.changes.map { $0.components(separatedBy: " {")[0] } }

    // Break: Undo tapped before the Skip has answered undoes the promise alone, then the Skip lands and the nudge is gone
    // for good.
    @Test func undoBeforeTheSkipAnswersBringsTheNudgeBack() async throws {
        let (store, server, skip) = try await yesWithTheSkipStillOut()
        let undo = try #require(store.pill?.undo)
        server.then(.json(.ok, Promised().json))
        server.then(.json(.ok, Self.nudge("just_in_time")))
        let undone = Task { await store.undo(undo) }
        #expect(await eventually { store.pill == nil })
        skip.release()
        await undone.value
        #expect(
            sent(server) == [
                "POST /v1/bubbles/call/done", "POST /v1/bubbles/nudge/skip", "POST /v1/bubbles/call/undo",
                "POST /v1/bubbles/nudge/undo",
            ])
    }

    // Break: a pill that closed by itself taken for a tap on Undo, so the nudge comes back unasked.
    @Test func aPillThatClosesByItselfLeavesTheNudgeSkipped() async throws {
        let clock = ManualClock()
        let (store, server, skip) = try await yesWithTheSkipStillOut(clock: clock)
        await clock.waitForSleepers()
        clock.advance(by: NudgeMotion.undoWindow)
        #expect(await eventually { store.pill == nil })
        skip.release()
        #expect(await eventually { !store.saving.contains("nudge") })
        #expect(sent(server) == ["POST /v1/bubbles/call/done", "POST /v1/bubbles/nudge/skip"])
    }

    // Break: a Skip that couldn't get through waiting behind Try again, which skips the nudge after the promise it
    // answered was undone.
    @Test func tryAgainAfterUndoDoesNotSkipTheNudge() async throws {
        let (store, server) = await store([Promised()], nudge: Self.nudge("just_in_time"))
        server.then(Self.kept)
        try await tickAndSayYes(store)
        #expect(await eventually { sent(server).count == 4 && !store.saving.contains("nudge") })
        server.then(.json(.ok, Promised().json))
        await store.undo(try #require(store.pill?.undo))
        await store.tryAgain()
        #expect(
            sent(server).dropFirst() == [
                "POST /v1/bubbles/nudge/skip", "POST /v1/bubbles/nudge/skip", "POST /v1/bubbles/nudge/skip",
                "POST /v1/bubbles/call/undo",
            ])
    }

    private struct Missing: Error {}

    // The promise was answered on another phone while the question was up. Break: Yes trying to keep it again, and the
    // call you logged saved nowhere.
    @Test func theQuestionClosesOnceItsPromiseIsAnswered() async throws {
        let (store, server) = await store([Promised()], nudge: Self.nudge("just_in_time"))
        store.sheet = .wasThatIt(try #require(store.wasThatIt(.call, with: ["mom"])), log: {})
        await store.load()
        #expect(store.sheet != nil)
        server.today = Self.today([], nudge: Self.nudge("just_in_time"))
        await store.load()
        #expect(store.sheet == nil)
    }

    // Break: a kept promise asking about itself, or about another promise of the same kind.
    @Test func keepingAPromiseNeverAsks() async throws {
        let (store, _) = await store([Promised(), Promised(id: "other", day: "2026-12-29", late: 1)])
        let item = try #require(store.board?.days.first?.open.first { $0.id == "call" })
        var logged = false
        store.logOrAsk(item, as: .call) { logged = true }
        #expect(await eventually { logged })
        #expect(store.sheet == nil)
    }

    // "Only the ones you logged are kept", on the day you picked. Break: Leo's part of a promise kept by a call to Mom,
    // or an earlier call counted today.
    @Test func onlyWhoYouLoggedAndTheDayYouPicked() async throws {
        let (store, server) = await store([Promised(day: "2026-12-28", late: 2, friends: ["mom", "leo"])])
        let asked = try #require(store.wasThatIt(.call, with: ["mom"], on: "2026-12-28"))
        #expect(asked.title == "You promised to call Mom on Mon. Was this that call?")
        server.then(Self.kept)
        await store.thatWasIt(asked)
        #expect(server.changes == [#"POST /v1/bubbles/call/done {"day":"2026-12-28","friendIds":["mom"]}"#])
    }

    // "We caught up" on Mom's page. Yes keeps the promise and what you typed to remember. Break: a second catch-up, or
    // the words lost.
    @Test func weCaughtUpKeepsThePromiseAndWhatToRemember() async throws {
        let (store, server) = await store([Promised()])
        let mom = FriendItem(
            id: "mom", name: "Mom", firstName: "Mom", middleName: nil, lastName: nil, contactId: nil, rhythmDays: 7,
            birthday: nil, pips: 0, onBreak: nil, status: "")
        var closed = false
        let sheet = CaughtUpSheet(
            friend: mom, store: FriendsStore(api: store.api), board: store, photos: ContactPhotos(),
            saved: { _ in Issue.record("no catch-up of its own") }, close: { closed = true },
            kind: .call, remember: "New garden")
        try await VoiceOver.onScreen(sheet) { sheet in
            // The question is a sheet of its own over it.
            let view = try #require(sheet.window)
            try await press("Save", in: view)
            _ = try await VoiceOver.find("You promised to call Mom today. Was this that call?", in: view)
            #expect(server.changes.isEmpty)
            server.then(.json(.created, #"{"id":"l1","text":"New garden","day":"2026-12-30","friendIds":["mom"]}"#))
            server.then(Self.kept)
            try await press("Yes, that was it", in: view)
            #expect(await eventually { store.pill != nil })
        }
        #expect(closed)
        #expect(
            server.changes == [
                #"POST /v1/notes/today/lines {"friendIds":["mom"],"text":"New garden"}"#,
                "POST /v1/bubbles/call/done {}",
            ])
    }

    // Today's note is in Recently deleted, so the line is refused every time. Break: the promise never kept, or the
    // sheet not saying why the words weren't saved.
    @Test func aRefusedLineStillKeepsThePromise() async throws {
        let (store, server) = await store([Promised()])
        let mom = FriendItem(
            id: "mom", name: "Mom", firstName: "Mom", middleName: nil, lastName: nil, contactId: nil, rhythmDays: 7,
            birthday: nil, pips: 0, onBreak: nil, status: "")
        let sheet = CaughtUpSheet(
            friend: mom, store: FriendsStore(api: store.api), board: store, photos: ContactPhotos(),
            saved: { _ in Issue.record("no catch-up of its own") }, close: { Issue.record("closed") },
            kind: .call, remember: "New garden")
        try await VoiceOver.onScreen(sheet) { sheet in
            // The question is a sheet of its own over it.
            let view = try #require(sheet.window)
            try await press("Save", in: view)
            server.then(.json(.conflict, #"{"error":"in_recently_deleted"}"#))
            server.then(Self.kept)
            try await press("Yes, that was it", in: view)
            _ = try await VoiceOver.find(ChatWords.todaysPageDeleted, in: view)
            #expect(await eventually { store.pill != nil })
            // Save again sends only the line.
            server.then(.json(.conflict, #"{"error":"in_recently_deleted"}"#))
            try await press("Save", in: view)
            #expect(await eventually { server.changes.count == 3 })
        }
        #expect(server.changes.filter { $0.hasPrefix("POST /v1/bubbles/call/done") }.count == 1)
    }

    // "We caught up" takes 2,000 characters and a note line 500. Break: a long one the server refuses for good, or words
    // lost where it's cut.
    @Test func aLongLineIsCutBetweenWords() {
        let long = String(repeating: "garden ", count: 200)
        let lines = RememberAsk.lines(long)
        #expect(lines.joined() == long)
        #expect(lines.allSatisfy { $0.utf16.count <= 500 && $0.hasSuffix(" ") })
        #expect(RememberAsk.lines("").isEmpty)
    }
}
