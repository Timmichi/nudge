import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// The flame's three full screens (specs/008-stars-streak, "Screens"): which one Today asks for, its words, and each one
/// showing once. The spec's example: a 22-day flame, Leo due Wed, Dec 30, so Sat, Jan 2 is his third late day.
@MainActor struct FlameScreensTests {
    private let defaults = UserDefaults(suiteName: "flame-screens-\(UUID().uuidString)")!
    private let names = ["leo": "Leo", "mom": "Mom", "sam": "Sam ❤️"]

    private func screens(_ account: String = "ana") -> FlameScreens {
        FlameScreens(account: account, defaults: defaults)
    }

    private func due(_ screens: FlameScreens, _ board: TodayBoard) -> FlameScreens.Screen? {
        screens.due(board) { names[$0] }
    }

    /// Today as the server sends it; `promised` friends are late from a missed promise that's still open, each one a day
    /// later than the one before.
    private func board(
        _ flame: String, on day: String = "2027-01-02", late: [String] = ["leo"], promised: [String] = [],
        outOn: String? = nil, gotTo: Int? = nil, save: String = "null"
    ) async throws -> TodayBoard {
        let json = today(flame, on: day, late: late, promised: promised, outOn: outOn, gotTo: gotTo, save: save)
        let api = api(StubTransport(json: json))
        guard case .loaded(let board) = await TodayBoard.load(from: api) else { throw CocoaError(.coderReadCorrupt) }
        return board
    }

    private func today(
        _ flame: String, on day: String = "2027-01-02", late: [String] = ["leo"], promised: [String] = [],
        outOn: String? = nil, gotTo: Int? = nil, save: String = "null", wentUp: String = "null"
    ) -> String {
        let bubbles = promised.enumerated().map { at, friend in
            #"{"id":"\#(friend)-\#(3 + at)","kind":"promise","nudgeType":null,"text":"Dinner","details":"","#
                + #""countsAs":"meet_up","stars":40,"day":"2026-12-30","time":null,"state":"open","label":"Promise","#
                + #""line":"","place":null,"firstDay":null,"keptYourWord":false,"bonusStars":0,"#
                + #""makesUpForBubbleId":null,"writtenBy":"you","daysLate":\#(3 + at),"#
                + #""friends":[{"id":"\#(friend)","shortName":"\#(names[friend] ?? "")","state":"open","doneOn":null}]}"#
        }
        let lates = late.map {
            #"{"friendId":"\#($0)","daysLate":3,"reason":"\#(promised.contains($0) ? "promise" : "due_day")"}"#
        }
        return
            #"{"hasFriends":true,"rerollsPaused":false,"stars":{"total":340,"week":240},"days":[{"date":"\#(day)","#
            + #""name":"Today","bubbles":[\#(bubbles.joined(separator: ","))],"friends":[],"done":0,"total":0}],"#
            + #""streak":{"days":\#(flame == "out" ? 0 : 22),"flame":"\#(flame)","#
            + #""outOn":\#(outOn.map { "\"\($0)\"" } ?? "null"),"gotTo":\#(gotTo.map(String.init) ?? "null"),"#
            + #""save":\#(save),"late":[\#(lates.joined(separator: ","))],"state":"at_risk","monthRing":false,"#
            + #""wentUp":\#(wentUp),"lost":null}}"#
    }

    private static let open = #"{"open":true,"savedToday":false,"nextOn":null}"#
    private static let saved = #"{"open":false,"savedToday":true,"nextOn":"2027-02-01"}"#

    // Break: a screen on a day that isn't one, or words that aren't the ones Tim agreed.
    @Test func eachScreenSaysWhatItIs() async throws {
        let screens = screens()
        #expect(due(screens, try await board("going", late: [])) == nil)
        #expect(due(screens, try await board("paused")) == nil)
        let going = due(screens, try await board("paused", save: Self.open))
        #expect(going?.kind == .goingOut(days: 22))
        #expect(going?.line == "Catch up with Leo today and it stays at 22.")
        #expect(going?.button == "Catch up with Leo" && going?.friendId == "leo")
        let saved = due(screens, try await board("paused", late: [], save: Self.saved))
        #expect(saved?.kind == .saved(days: 22) && saved?.line == "Your next save is on Feb 1.")
        let out = due(screens, try await board("out", outOn: "2027-01-02", gotTo: 22))
        #expect(out?.kind == .out)
        #expect(out?.line == "It got to 22 days. Catch up with Leo and a new one starts at 1.")
    }

    // Every friend on their third day has to be caught up with. A missed promise ends only once it's answered. Break: one
    // of them left out, or "Catch up with Mom" when that wouldn't save it.
    @Test func theWordsNameEveryoneAndAskForAMissedPromise() async throws {
        let screens = screens()
        let two = due(screens, try await board("paused", late: ["leo", "sam"], save: Self.open))
        #expect(two?.line == "Catch up with Leo & Sam today and it stays at 22.")
        #expect(two?.button == "Catch up with Leo")
        let promise = due(screens, try await board("paused", late: ["mom"], promised: ["mom"], save: Self.open))
        #expect(promise?.line == "Do what you promised Mom today and it stays at 22.")
        #expect(promise?.button == "Do what you promised Mom" && promise?.friendId == "mom")
        let both = try await board("paused", late: ["mom", "leo"], promised: ["mom"], save: Self.open)
        #expect(
            due(screens, both)?.line == "Catch up with Leo and do what you promised Mom today and it stays at 22.")
        #expect(both.lateBubble(for: "mom")?.id == "mom-3" && both.lateBubble(for: "leo") == nil)
        // The one that has the flame going out, past one missed since.
        let missedTwice = try await board("paused", late: ["mom"], promised: ["mom", "mom"], save: Self.open)
        #expect(missedTwice.lateBubble(for: "mom")?.id == "mom-4")
        let out = try await board(
            "out", late: ["leo", "mom"], promised: ["mom"], outOn: "2027-01-02", gotTo: 1)
        #expect(
            due(screens, out)?.line
                == "It got to 1 day. Catch up with Leo and do what you promised Mom, and a new one starts at 1.")
    }

    // Break: a screen again when Today is read again, when the app opens again the same day, or for the next days a flame
    // stays out; or none for the next flame.
    @Test func eachShowsOnce() async throws {
        let first = screens()
        let going = try await board("paused", save: Self.open)
        first.show(try #require(due(first, going)))
        #expect(first.showing?.kind == .goingOut(days: 22))
        first.close()
        #expect(first.showing == nil && due(first, going) == nil && due(screens(), going) == nil)
        let out = try await board("out", outOn: "2027-01-02", gotTo: 22)
        first.show(try #require(due(first, out)))
        #expect(due(screens(), try await board("out", on: "2027-01-05", outOn: "2027-01-02", gotTo: 22)) == nil)
        #expect(due(screens(), try await board("out", on: "2027-03-05", outOn: "2027-03-05", gotTo: 9)) != nil)
        #expect(due(screens(), try await board("paused", on: "2027-02-10", save: Self.open)) != nil)
    }

    // Undo brings the board back to the flame going out, and the same save again saves it again. Break: either screen a
    // second time.
    @Test func savedAgainAfterAnUndoStaysQuiet() async throws {
        let screens = screens()
        let saved = try await board("paused", late: [], save: Self.saved)
        screens.show(try #require(due(screens, saved)))
        screens.close()
        #expect(due(screens, try await board("paused", save: Self.open)) == nil)
        #expect(due(screens, saved) == nil)
    }

    // Break: one account's screens counted as seen for the next one on this phone, or shown again after signing back in.
    @Test func whatHasShownIsKeptForEachAccount() async throws {
        let going = try await board("paused", save: Self.open)
        let ana = screens("ana")
        ana.show(try #require(due(ana, going)))
        #expect(due(screens("ben"), going) != nil && due(screens("ana"), going) == nil)
        ana.forget()
        #expect(due(screens("ana"), going) != nil)
    }

    // Break: "Catch up with  today", for a friend whose name hasn't been read yet.
    @Test func itWaitsForEveryName() async throws {
        #expect(due(screens(), try await board("paused", late: ["leo", "noah"], save: Self.open)) == nil)
    }

    // The screens go by a board read since you came back, or since the check-in's answers were saved. Break: yesterday's
    // board, or one read before those answers, opening one.
    @Test func onlyABoardReadSinceCounts() async {
        let store = TodayStore(api: api(StubTransport(json: today("going", late: []))))
        #expect(!store.fresh)
        await store.load()
        #expect(store.fresh)
        store.wentAway()
        #expect(!store.fresh)
        await store.load()
        #expect(store.fresh)
        // An answer saved as you put the phone away reads Today in the background, and it's morning when you're back.
        store.cameBack()
        #expect(!store.fresh)
    }

    enum Busy: CaseIterable { case question, held, wasThatIt }

    // Nothing of the flame's opens over what you're doing, and it's there once you're done (from /code-review). Break: a
    // full screen over "Also promise ...?", a bubble in your hand or "Was this that call?".
    @Test(arguments: Busy.allCases) func theFlameWaitsForWhatYouAreDoing(busy: Busy) async throws {
        let transport = StubTransport(json: today("paused", late: ["mom"], promised: ["mom"], save: Self.open))
        let (store, chrome, screens) = (TodayStore(api: api(transport)), ChromeState(), screens())
        await store.load()
        let promise = try #require(store.board?.days.first?.open.first?.promise)
        switch busy {
        case .question:
            let mom = FriendItem(
                id: "mom", name: "Mom", firstName: "Mom", middleName: nil, lastName: nil, contactId: nil,
                rhythmDays: nil, birthday: nil, pips: 0, onBreak: nil, status: "")
            let call = ReminderItem(
                id: "r1", friendId: "mom", what: "Call Mom", details: "", happensOn: nil, day: "2027-01-02", pings: [])
            store.question = PromiseQuestion(call, friend: mom)
        case .held: chrome.staged = true
        case .wasThatIt: store.sheet = wasThatIt(promise)
        }
        let screen = TodayScreen(store: store, photos: ContactPhotos(), refresh: 0, flameScreens: screens)
        try await VoiceOver.onScreen(screen.environment(chrome)) { _ in
            try await Task.sleep(for: .seconds(1))
            #expect(screens.showing == nil)
            store.question = nil
            chrome.staged = false
            store.sheet = nil
            for _ in 0..<50 where screens.showing == nil { try await Task.sleep(for: .milliseconds(100)) }
            #expect(screens.showing?.kind == .goingOut(days: 22))
        }
    }

    // Break: the flame going up behind "Was this that call?", where you'd miss it.
    @Test func theFlameGoesUpAfterWasThisThatCall() async throws {
        let up = #"{"from":21,"to":22,"milestone":null}"#
        let transport = StubTransport(json: today("going", late: [], promised: ["mom"], wentUp: up))
        let store = TodayStore(api: api(transport))
        await store.load()
        store.sheet = wasThatIt(try #require(store.board?.days.first?.open.first?.promise))
        // The server hears once it has gone up.
        let wentUp = { transport.requests.contains { $0.method == .post } }
        let screen = TodayScreen(store: store, photos: ContactPhotos(), refresh: 0, flameScreens: screens())
        try await VoiceOver.onScreen(screen) { _ in
            try await Task.sleep(for: .seconds(1))
            #expect(!wentUp())
            store.sheet = nil
            for _ in 0..<50 where !wentUp() { try await Task.sleep(for: .milliseconds(100)) }
            #expect(wentUp())
        }
    }

    private func api(_ transport: StubTransport) -> Client {
        APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: transport, accessToken: { realToken })
    }

    private func wasThatIt(_ promise: PromiseItem) -> TodaySheet {
        .wasThatIt(
            WasThatIt(promise: promise, friends: promise.openFriends, day: nil, today: "2027-01-02", nudgeId: nil),
            log: {})
    }
}
