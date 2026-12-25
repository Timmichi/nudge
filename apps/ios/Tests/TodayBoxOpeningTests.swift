import NudgeUI
import SwiftUI
import Testing
import UIKit

@testable import Nudge

/// The action bar's box over Today (spec 009, "Glass").
@MainActor
struct TodayBoxOpeningTests {
    /// The words are there from the first frame. Break: the box's glass growing out of the pill as it opens, which hid
    /// them for 0.4 seconds.
    @Test func theWordsShowFromTheFirstFrame() async throws {
        let chrome = ChromeState()
        let window = try await Self.show(chrome)
        defer { window.isHidden = true }
        withAnimation(NudgeMotion.chrome(reduceMotion: false)) { chrome.boxOpen = true }
        var looks: [Float] = []
        // Counted in looks, not seconds: on a slow machine the keyboard can hold a single one up for half a minute.
        #expect(await eventually { Self.wordsSeen(in: window).map { looks.append($0) } != nil }, "The box should open")
        let start = ContinuousClock.now
        while ContinuousClock.now - start < .seconds(1) {
            try await Task.sleep(for: .milliseconds(10))
            if let seen = Self.wordsSeen(in: window) { looks.append(seen) }
        }
        #expect(looks.allSatisfy { $0 > 0.99 }, "How much of the words showed: \(looks)")
    }

    /// Closing, it fades back into the pill. Break: the box gone in one frame. Any of a few closings: a slow machine can
    /// miss the fade between two looks.
    @Test func closingItFadesBackIntoThePill() async throws {
        let chrome = ChromeState()
        let window = try await Self.show(chrome)
        defer { window.isHidden = true }
        var faded = false
        for _ in 0..<5 where !faded {
            withAnimation(NudgeMotion.chrome(reduceMotion: false)) { chrome.boxOpen = true }
            #expect(await eventually { Self.wordsSeen(in: window) != nil })
            try await Task.sleep(for: .milliseconds(600))
            withAnimation(NudgeMotion.chrome(reduceMotion: false)) { chrome.boxOpen = false }
            let start = ContinuousClock.now
            while Self.wordsSeen(in: window) != nil, ContinuousClock.now - start < .seconds(20) {
                try await Task.sleep(for: .milliseconds(10))
                if let seen = Self.wordsSeen(in: window), seen < 0.9 { faded = true }
            }
        }
        #expect(faded)
    }

    /// Today's bottom on screen with words left in the box, once its pill has been drawn: with no pill yet, there's
    /// nothing for the box to grow out of.
    private static func show(_ chrome: ChromeState) async throws -> UIWindow {
        chrome.draft = "Dinner with Noah on Friday"
        let bottom = BottomChrome(
            chrome: chrome, speaking: nil, remindersLeft: 2, tray: AnyView(EmptyView()), question: nil,
            friends: [], photos: ContactPhotos(), onPromise: {}, onReminder: {}, onNote: {}, onSend: { _ in },
            onSoon: { _ in })
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: bottom)
        window.makeKeyAndVisible()
        try #require(await eventually { chrome.barFrame != .zero })
        try await Task.sleep(for: .milliseconds(300))
        return window
    }

    /// How much of the box's words shows now, 0 to 1, with what they sit in; nil with no box.
    private static func wordsSeen(in window: UIWindow) -> Float? {
        guard let field = field(in: window) else { return nil }
        return sequence(first: field.layer, next: \.superlayer)
            .reduce(1) { $1.isHidden ? 0 : $0 * ($1.presentation() ?? $1).opacity }
    }

    private static func field(in view: UIView) -> UIView? {
        if view is any UITextInput { return view }
        return view.subviews.lazy.compactMap { field(in: $0) }.first
    }
}
