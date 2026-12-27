import SwiftUI
import Testing
import UIKit

@testable import Nudge

/// What a sheet on Today shows while it slides away (spec "Every sheet uses one frame").
@MainActor struct SheetClosingTests {
    private let clock = ManualClock()

    private static func bubble(
        _ type: String, _ text: String, kind: String = "nudge", day: String, time: String = "null"
    ) -> String {
        #"{"id":"b1","kind":"\#(kind)","nudgeType":\#(type),"text":"\#(text)","details":"","countsAs":"call","#
            + #""stars":20,"day":"\#(day)","time":\#(time),"state":"open","label":"Nudge","line":null,"place":null,"#
            + #""firstDay":"\#(day)","keptYourWord":false,"bonusStars":0,"makesUpForBubbleId":null,"writtenBy":"nudge","#
            + #""friends":[{"id":"leo","shortName":"Leo","state":"open","doneOn":null}]}"#
    }

    private static func today(_ bubble: String, tomorrow: String = "") -> FakeServer.Answer {
        let day = { (date: String, name: String, bubbles: String) in
            #"{"date":"\#(date)","name":"\#(name)","bubbles":[\#(bubbles)],"friends":[],"done":0,"total":0}"#
        }
        return .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[\#(day("2026-12-30", "Wed", bubble)),"#
                + #"\#(day("2026-12-31", "Thu", tomorrow))],"stars":{"total":340,"week":240,"weekLimit":400},"#
                + #""toSettle":null}"#)
    }

    private static let caughtUp = FakeServer.Answer.json(
        .ok,
        #"{"bubble":\#(bubble("\"just_in_time\"", "Caught up", day: "2026-12-30")),"#
            + #""stars":{"kind":20,"keptYourWord":0,"noneBecause":null},"starTotal":360,"changeId":"change-1","#
            + #""rhythmRenewed":[],"stillWant":null,"streak":null}"#)

    private static let leo =
        #"{"id":"leo","firstName":"Leo","shortName":"Leo","rhythmDays":7,"birthday":null,"pips":2,"#
        + #""lastCaughtUpOn":null,"onBreak":null,"status":"No rhythm","nudgesADay":1,"birthdayNudges":true}"#
    private static let friendList = FakeServer.Answer.json(
        .ok, #"{"groups":[{"group":"needs_you","friends":[\#(leo)]}]}"#)

    /// Shows `sheet` over an empty page, as Home does; `friends` answers what Friends asks.
    private func open(
        _ server: FakeServer, friends: [FakeServer.Answer] = [], _ sheet: (TodayBoard) throws -> TodaySheet,
        _ check: (UIView, TodayStore) async throws -> Void
    ) async throws {
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: server, accessToken: { realToken })
        let store = TodayStore(api: api, clock: clock, retryPause: .zero)
        await store.load()
        let known = FriendsStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: FakeServer(friends),
                accessToken: { realToken }))
        await known.load()
        let page = Color.clear.todaySheet(store, photos: ContactPhotos(), friends: known)
        try await VoiceOver.onScreen(page) { view in
            store.sheet = try sheet(try #require(store.board))
            #expect(await eventually { Self.sheetView(over: view) != nil }, "The sheet never opened")
            try await check(view, store)
        }
    }

    /// The open sheet, or the one sliding away; nil once it's gone.
    private static func sheetView(over page: UIView) -> UIView? {
        page.window?.rootViewController?.presentedViewController?.viewIfLoaded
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

    private func press(_ label: String, over page: UIView) async throws {
        let sheet = try #require(Self.sheetView(over: page))
        #expect(try await VoiceOver.find(label, in: sheet).accessibilityActivate(), "\(label) did nothing")
    }

    // "Called" on "Catch up with Leo", and "Did it" on a nudge. Break: the sheet goes empty as it slides away (Tim's
    // recording, 2026-12-27), or once its bubble has left Today.
    @Test(arguments: [("rhythm", "Called"), ("just_in_time", "Did it")])
    func aClosingSheetKeepsWhatWasOnIt(type: String, answer: String) async throws {
        let server = FakeServer([Self.caughtUp])
        server.today = Self.today(Self.bubble("\"\(type)\"", "Ask about the new job", day: "2026-12-30"))
        try await open(server) { _ in
            .nudge("b1")
        } _: { page, store in
            let sheet = try #require(Self.sheetView(over: page))
            _ = try await VoiceOver.find(type == "rhythm" ? "Catch up with Leo" : answer, in: sheet)
            let full = try Self.ink(on: sheet)
            try #require(full > 500, "The sheet has words on it")
            if type == "rhythm" {
                // What the Called tile does: a test can't press it, as it answers only to a real touch.
                let leo = try #require(store.board?.days.first?.open.first)
                store.logOrAsk(leo, as: .call) { await store.caughtUp(leo, by: .call) }
            } else {
                try await press(answer, over: page)
            }
            var closing: [Int] = []
            while Self.sheetView(over: page) != nil {
                closing.append(try Self.ink(on: sheet))
                try #require(closing.count < 500, "The sheet never closed")
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(closing.count > 5, "It should slide away")
            let least = closing.min() ?? 0
            #expect(least * 10 > full * 9, "\(least) dark spots left of \(full) while it closed")
        }
    }

    // "Did it" pressed again while the sheet slides away, still showing it. Break: it's sent twice.
    @Test func aSecondPressWhileItClosesIsNotSent() async throws {
        let server = FakeServer([Self.caughtUp, Self.caughtUp])
        server.today = Self.today(Self.bubble("\"just_in_time\"", "Ask about the new job", day: "2026-12-30"))
        try await open(server) { _ in
            .nudge("b1")
        } _: { page, _ in
            let sheet = try #require(Self.sheetView(over: page))
            let button = try await VoiceOver.find("Did it", in: sheet)
            _ = button.accessibilityActivate()
            _ = button.accessibilityActivate()
            #expect(await eventually { Self.sheetView(over: page) == nil }, "The sheet never closed")
            let sent = server.requests.filter { $0.method == .post }.map { $0.path ?? "" }
            #expect(sent == ["/v1/bubbles/b1/done"])
        }
    }

    // Call it off, then "Still want to?" opens while the first sheet is still closing. Break: the next sheet shows the
    // closed one's words.
    @Test func theNextSheetShowsItsOwnWords() async throws {
        let server = FakeServer([Self.caughtUp])
        server.today = Self.today(Self.bubble("null", "Basketball", kind: "promise", day: "2026-12-30"))
        try await open(server) {
            .cantMakeIt(try #require($0.days.first?.open.first?.promise))
        } _: { page, _ in
            try await press("Call it off, Counts as a miss", over: page)
            var words: [String] = []
            #expect(
                await eventually {
                    words = Self.sheetView(over: page).map(VoiceOver.read) ?? []
                    return words.contains("Still want to?") && !words.contains("Keep the promise")
                }, "\(words)")
        }
    }

    /// Everything read on the sheet from now until it's gone.
    private func readWhileClosing(over page: UIView) async throws -> Set<String> {
        var (words, looks) = (Set<String>(), 0)
        while let sheet = Self.sheetView(over: page) {
            words.formUnion(VoiceOver.read(in: sheet))
            looks += 1
            try #require(looks < 500, "The sheet never closed")
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(looks > 5, "It should slide away")
        return words
    }

    // "Take a break" from Leo's sheet. Break: once taken, the sheet goes back to "Catch up with Leo" as it slides away.
    @Test func aTakenBreakStaysOnScreenAsItsSheetCloses() async throws {
        let server = FakeServer([])
        server.today = Self.today(Self.bubble("\"rhythm\"", "Catch up", day: "2026-12-30"))
        try await open(server, friends: [Self.friendList, .json(.ok, Self.leo), Self.friendList]) { _ in
            .nudge("b1")
        } _: { page, store in
            try await press("Take a break from Leo", over: page)
            try await press("Take a break", over: page)
            #expect(await eventually { store.sheet == nil }, "The break was never taken")
            let words = try await readWhileClosing(over: page)
            #expect(words.contains("Take a break from Leo?") && !words.contains("Catch up with Leo"), "\(words)")
        }
    }

    // Leo's sheet closed on its break page and tapped open again before it's gone. Break: it opens on that page.
    @Test func aSheetOpenedAgainWhileItClosesStartsAfresh() async throws {
        let server = FakeServer([])
        server.today = Self.today(Self.bubble("\"rhythm\"", "Catch up", day: "2026-12-30"))
        try await open(server, friends: [Self.friendList]) { _ in
            .nudge("b1")
        } _: { page, store in
            try await press("Take a break from Leo", over: page)
            let sheet = try #require(Self.sheetView(over: page))
            _ = try await VoiceOver.find("Take a break from Leo?", in: sheet)
            store.sheet = nil
            try await Task.sleep(for: .milliseconds(100))
            try #require(Self.sheetView(over: page) != nil, "It should still be sliding away")
            store.sheet = .nudge("b1")
            var words: [String] = []
            #expect(
                await eventually {
                    words = Self.sheetView(over: page).map(VoiceOver.read) ?? []
                    return words.contains("Catch up with Leo") && !words.contains("Take a break from Leo?")
                }, "\(words)")
        }
    }

    // Basketball is promised, its sheet closes and Today is read again with it. Break: the sheet slides away saying
    // "Already on Wed" about the promise it made.
    @Test func aNewPromiseIsntFoundAlreadyThereAsItsSheetCloses() async throws {
        let server = FakeServer([])
        server.today = Self.today("")
        try await open(server) { _ in
            .card(.new([.init(id: "leo", shortName: "Leo", contactId: nil, state: "open")], text: "Basketball"))
        } _: { page, store in
            _ = try await VoiceOver.find("New promise · Leo", in: try #require(Self.sheetView(over: page)))
            server.today = Self.today(Self.bubble("null", "Basketball", kind: "promise", day: "2026-12-30"))
            // What Promise it does once the server has made it.
            store.sheet = nil
            await store.load()
            let words = try await readWhileClosing(over: page)
            #expect(!words.contains { $0.localizedCaseInsensitiveContains("already on") }, "\(words)")
        }
    }

    // Return in a new reminder's title as its sheet slides away. Break: the reminder you closed is saved.
    @Test func returnOnAClosingReminderSavesNothing() async throws {
        let server = FakeServer([])
        server.today = Self.today("")
        try await open(server) { _ in
            .reminder(friendId: nil, day: nil, what: "Water the plants")
        } _: { page, store in
            let sheet = try #require(Self.sheetView(over: page))
            var title: (any UITextInput)?
            #expect(
                await eventually {
                    title = Self.first(in: sheet)
                    return title != nil
                }, "The title should be there")
            store.sheet = nil
            title?.insertText("\n")
            _ = try await readWhileClosing(over: page)
            #expect(server.requests.filter { $0.method != .get }.map { $0.path ?? "" } == [])
        }
    }

    // ＋ Promise closed before its keyboard has come. Break: the keyboard comes up as the sheet slides away.
    @Test func aSheetClosedAtOnceBringsNoKeyboard() async throws {
        let server = FakeServer([])
        server.today = Self.today("")
        try await open(server) { _ in
            .card(.new([]))
        } _: { page, store in
            store.sheet = nil
            var looks = 0
            while let sheet = Self.sheetView(over: page) {
                let title: (any UITextInput)? = Self.first(in: sheet)
                try #require((title as? UIView)?.isFirstResponder != true, "The title took the keyboard")
                looks += 1
                try #require(looks < 500, "The sheet never closed")
                try await Task.sleep(for: .milliseconds(10))
            }
        }
    }

    // The time wheel is still turning as the promise's sheet slides away. Break: the new time is saved after you closed
    // it, or on a promise you had answered.
    @Test func aWheelStillTurningAsItClosesChangesNothing() async throws {
        let server = FakeServer([])
        server.today = Self.today(
            Self.bubble("null", "Basketball", kind: "promise", day: "2026-12-30", time: "\"18:00\""))
        try await open(server) {
            .addTime(try #require($0.days.first?.open.first?.promise))
        } _: { page, store in
            let sheet = try #require(Self.sheetView(over: page))
            var wheel: UIDatePicker?
            #expect(
                await eventually {
                    wheel = Self.first(in: sheet)
                    return wheel != nil
                }, "The time wheel should be open")
            store.sheet = nil
            let picker = try #require(wheel)
            picker.date = picker.date.addingTimeInterval(3600)
            picker.sendActions(for: .valueChanged)
            for _ in 0..<50 {
                clock.advance(by: InPlaceEdits.quiet)
                try await Task.sleep(for: .milliseconds(10))
            }
            let sent = server.requests.filter { $0.method != .get }.map { $0.path ?? "" }
            #expect(sent == [])
        }
    }

    private static func first<Kind>(in view: UIView) -> Kind? {
        view as? Kind ?? view.subviews.lazy.compactMap { first(in: $0) }.first
    }
}
