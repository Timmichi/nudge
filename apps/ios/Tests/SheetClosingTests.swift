import SwiftUI
import Testing
import UIKit

@testable import Nudge

/// What a sheet on Today shows while it slides away (spec "Every sheet uses one frame").
@MainActor struct SheetClosingTests {
    private let clock = ManualClock()

    private static let did = WasThatItTests.done("nudge", "nudge", bonus: 0)
    private static let mom =
        #"{"id":"mom","firstName":"Mom","shortName":"Mom","rhythmDays":7,"birthday":null,"pips":2,"#
        + #""lastCaughtUpOn":null,"onBreak":null,"status":"No rhythm","nudgesADay":1,"birthdayNudges":true}"#
    private static let friendList = FakeServer.Answer.json(
        .ok, #"{"groups":[{"group":"needs_you","friends":[\#(mom)]}]}"#)

    /// Something else has the screen, as a full screen of the flame's does.
    @MainActor @Observable final class Wait { var on = false }

    private struct Page: View {
        let store: TodayStore
        let friends: FriendsStore
        let wait: Wait

        var body: some View {
            Color.clear.todaySheet(store, photos: ContactPhotos(), friends: friends, waits: wait.on)
        }
    }

    /// The sheet a test opened over an empty page, as Home does.
    @MainActor private struct Opened {
        let page: UIView
        let store: TodayStore
        let server: FakeServer
        let wait: Wait

        /// The open sheet, or the one sliding away; nil once it's gone.
        var sheet: UIView? { page.window?.rootViewController?.presentedViewController?.viewIfLoaded }

        func show(_ next: TodaySheet) async {
            store.sheet = next
            #expect(await eventually { sheet != nil }, "The sheet never opened")
        }

        /// The promise on Today.
        func promise() throws -> PromiseItem { try #require(store.board?.days.first?.open.first?.promise) }

        func press(_ label: String) async throws {
            let button = try await VoiceOver.find(label, in: try #require(sheet))
            #expect(button.accessibilityActivate(), "\(label) did nothing")
        }

        /// The sheet's text field or time wheel.
        func field<Kind>() async throws -> Kind {
            var found: Kind?
            #expect(
                await eventually {
                    found = sheet.flatMap { Self.first(in: $0) }
                    return found != nil
                }, "\(Kind.self) should be on the sheet")
            return try #require(found)
        }

        static func first<Kind>(in view: UIView) -> Kind? {
            view as? Kind ?? view.subviews.lazy.compactMap { first(in: $0) }.first
        }

        /// Looks at the sheet again and again as it slides away, until it's gone.
        func whileItCloses(_ look: (UIView) throws -> Void) async throws {
            var looks = 0
            while let sheet {
                try look(sheet)
                looks += 1
                try #require(looks < 500, "The sheet never closed")
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(looks > 5, "It should slide away")
        }

        /// Everything read on it until then.
        func readWhileItCloses() async throws -> Set<String> {
            var words = Set<String>()
            try await whileItCloses { words.formUnion(VoiceOver.read(in: $0)) }
            return words
        }
    }

    /// An empty page over `today`; `answers` are what the server says to each change.
    private func open(
        _ today: FakeServer.Answer = WasThatItTests.today([]), answers: [FakeServer.Answer] = [],
        friends: [FakeServer.Answer] = [Self.friendList], _ check: (Opened) async throws -> Void
    ) async throws {
        let (store, server) = await StopRepeatingTests.store(today, then: answers, clock: clock)
        server.today = today
        let known = FriendsStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: FakeServer(friends),
                accessToken: { realToken }))
        await known.load()
        let wait = Wait()
        try await VoiceOver.onScreen(Page(store: store, friends: known, wait: wait)) { view in
            try await check(Opened(page: view, store: store, server: server, wait: wait))
        }
    }

    /// How much is written and drawn on the sheet: its dark spots, in a picture taken now.
    private static func ink(on sheet: UIView) throws -> Int {
        let (width, height) = (Int(sheet.bounds.width), Int(sheet.bounds.height))
        let grey = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        grey.setFillColor(gray: 1, alpha: 1)
        grey.fill(CGRect(x: 0, y: 0, width: width, height: height))
        sheet.layer.render(in: grey)
        return UnsafeRawBufferPointer(start: grey.data, count: width * height).count { $0 < 128 }
    }

    // "Called" on "Catch up with Mom", and "Did it" on a nudge. Break: the sheet goes empty as it slides away (Tim's
    // recording, 2026-12-27), or once its bubble has left Today.
    @Test(arguments: [("rhythm", "Called"), ("just_in_time", "Did it")])
    func aClosingSheetKeepsWhatWasOnIt(type: String, answer: String) async throws {
        try await open(WasThatItTests.today([], nudge: WasThatItTests.nudge(type)), answers: [Self.did]) { opened in
            await opened.show(.nudge("nudge"))
            let sheet = try #require(opened.sheet)
            _ = try await VoiceOver.find(type == "rhythm" ? "Catch up with Mom" : answer, in: sheet)
            let full = try Self.ink(on: sheet)
            try #require(full > 500, "The sheet has words on it")
            if type == "rhythm" {
                // What the Called tile does: a test can't press it, as it answers only to a real touch.
                let (store, mom) = (opened.store, try #require(opened.store.board?.days.first?.open.first))
                store.logOrAsk(mom, as: .call) { await store.caughtUp(mom, by: .call) }
            } else {
                try await opened.press(answer)
            }
            var least = full
            try await opened.whileItCloses { _ in least = min(least, try Self.ink(on: sheet)) }
            #expect(least * 10 > full * 9, "\(least) dark spots left of \(full) while it closed")
        }
    }

    // "Did it" pressed again while the sheet slides away, still showing it. Break: it's sent twice.
    @Test func aSecondPressWhileItClosesIsNotSent() async throws {
        try await open(
            WasThatItTests.today([], nudge: WasThatItTests.nudge("just_in_time")), answers: [Self.did, Self.did]
        ) { opened in
            await opened.show(.nudge("nudge"))
            let button = try await VoiceOver.find("Did it", in: try #require(opened.sheet))
            _ = button.accessibilityActivate()
            _ = button.accessibilityActivate()
            #expect(await eventually { opened.sheet == nil }, "The sheet never closed")
            #expect(opened.server.changes.map { $0.prefix(27) } == ["POST /v1/bubbles/nudge/done"])
        }
    }

    // Call it off, then "Still want to?" opens while the first sheet is still closing. Break: the next sheet shows the
    // closed one's words.
    @Test func theNextSheetShowsItsOwnWords() async throws {
        try await open(WasThatItTests.today([.init()]), answers: [Self.did]) { opened in
            try await opened.show(.cantMakeIt(opened.promise()))
            try await opened.press("Call it off, Counts as a miss")
            var words: [String] = []
            #expect(
                await eventually {
                    words = opened.sheet.map(VoiceOver.read) ?? []
                    return words.contains("Still want to?") && !words.contains("Keep the promise")
                }, "\(words)")
        }
    }

    // "Take a break" from Mom's sheet. Break: once taken, the sheet goes back to "Catch up with Mom" as it slides away.
    @Test func aTakenBreakStaysOnScreenAsItsSheetCloses() async throws {
        try await open(
            WasThatItTests.today([], nudge: WasThatItTests.nudge("rhythm")),
            friends: [Self.friendList, .json(.ok, Self.mom), Self.friendList]
        ) { opened in
            await opened.show(.nudge("nudge"))
            try await opened.press("Take a break from Mom")
            try await opened.press("Take a break")
            #expect(await eventually { opened.store.sheet == nil }, "The break was never taken")
            let words = try await opened.readWhileItCloses()
            #expect(words.contains("Take a break from Mom?") && !words.contains("Catch up with Mom"), "\(words)")
        }
    }

    // Mom's sheet closed on its break page and tapped open again before it's gone. Break: it opens on that page.
    @Test func aSheetOpenedAgainWhileItClosesStartsAfresh() async throws {
        try await open(WasThatItTests.today([], nudge: WasThatItTests.nudge("rhythm"))) { opened in
            await opened.show(.nudge("nudge"))
            try await opened.press("Take a break from Mom")
            _ = try await VoiceOver.find("Take a break from Mom?", in: try #require(opened.sheet))
            opened.store.sheet = nil
            try await Task.sleep(for: .milliseconds(100))
            try #require(opened.sheet != nil, "It should still be sliding away")
            opened.store.sheet = .nudge("nudge")
            var words: [String] = []
            #expect(
                await eventually {
                    words = opened.sheet.map(VoiceOver.read) ?? []
                    return words.contains("Catch up with Mom") && !words.contains("Take a break from Mom?")
                }, "\(words)")
        }
    }

    // A call is promised, its sheet closes and Today is read again with it. Break: the sheet slides away saying
    // "Already on Wed" about the promise it made.
    @Test func aNewPromiseIsntFoundAlreadyThereAsItsSheetCloses() async throws {
        try await open { opened in
            let mom = PromiseItem.Friend(id: "mom", shortName: "Mom", contactId: nil, state: "open")
            await opened.show(.card(.new([mom], text: "Ring about the trip")))
            _ = try await VoiceOver.find("New promise · Mom", in: try #require(opened.sheet))
            opened.server.today = WasThatItTests.today([.init()])
            // What Promise it does once the server has made it.
            opened.store.sheet = nil
            await opened.store.load()
            let words = try await opened.readWhileItCloses()
            #expect(!words.contains { $0.localizedCaseInsensitiveContains("already on") }, "\(words)")
        }
    }

    // A full screen comes up over Mom's sheet, and her nudge turns into Sam's before it's closed. Break: the sheet
    // stays in its way, or comes back empty or with the old nudge on it.
    @Test func aSheetThatWaitedComesBackUpToDate() async throws {
        let nudge = WasThatItTests.nudge("rhythm")
        try await open(WasThatItTests.today([], nudge: nudge)) { opened in
            await opened.show(.nudge("nudge"))
            _ = try await VoiceOver.find("Catch up with Mom", in: try #require(opened.sheet))
            opened.wait.on = true
            #expect(await eventually { opened.sheet == nil }, "It never made way")
            opened.server.today = WasThatItTests.today([], nudge: nudge.replacing("Mom", with: "Sam"))
            await opened.store.load()
            opened.wait.on = false
            #expect(await eventually { opened.sheet != nil }, "It never came back")
            _ = try await VoiceOver.find("Catch up with Sam", in: try #require(opened.sheet))
        }
    }

    // Return in a new reminder's title as its sheet slides away. Break: the reminder you closed is saved.
    @Test func returnOnAClosingReminderSavesNothing() async throws {
        try await open { opened in
            await opened.show(.reminder(friendId: nil, day: nil, what: "Water the plants"))
            let title: any UITextInput = try await opened.field()
            opened.store.sheet = nil
            title.insertText("\n")
            try await opened.whileItCloses { _ in }
            #expect(opened.server.changes == [])
        }
    }

    // ＋ Promise closed before its keyboard has come. Break: the keyboard comes up as the sheet slides away.
    @Test func aSheetClosedAtOnceBringsNoKeyboard() async throws {
        try await open { opened in
            await opened.show(.card(.new([])))
            opened.store.sheet = nil
            try await opened.whileItCloses { sheet in
                let title: (any UITextInput)? = Opened.first(in: sheet)
                try #require((title as? UIView)?.isFirstResponder != true, "The title took the keyboard")
            }
        }
    }

    // The time wheel is still turning as the promise's sheet slides away. Break: the new time is saved after you closed
    // it, or on a promise you had answered.
    @Test func aWheelStillTurningAsItClosesChangesNothing() async throws {
        try await open(WasThatItTests.today([.init(time: "\"18:00\"")])) { opened in
            try await opened.show(.addTime(opened.promise()))
            let wheel: UIDatePicker = try await opened.field()
            opened.store.sheet = nil
            wheel.date = wheel.date.addingTimeInterval(3600)
            wheel.sendActions(for: .valueChanged)
            for _ in 0..<50 {
                clock.advance(by: InPlaceEdits.quiet)
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(opened.server.changes == [])
        }
    }
}
