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

    /// Shows `sheet` over an empty page, as Home does.
    private func open(
        _ server: FakeServer, _ sheet: (TodayBoard) throws -> TodaySheet,
        _ check: (UIView, TodayStore) async throws -> Void
    ) async throws {
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: server, accessToken: { realToken })
        let store = TodayStore(api: api, clock: clock, retryPause: .zero)
        await store.load()
        let page = Color.clear.todaySheet(store, photos: ContactPhotos(), friends: FriendsStore(api: api))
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
                    wheel = Self.wheel(in: sheet)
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

    private static func wheel(in view: UIView) -> UIDatePicker? {
        view as? UIDatePicker ?? view.subviews.lazy.compactMap(wheel).first
    }
}
