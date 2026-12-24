import NudgeUI
import SwiftUI
import Testing
import UIKit

@testable import Nudge
@testable import NudgeUI

/// The streak and stars page (Tim, 2026-12-23; `specs/008-stars-streak`, item 6): two tiles, and what's behind the
/// picked one under them. The tiles are read and pressed as VoiceOver does it.
@MainActor struct StreakAndStarsTests {
    // Main spec, "Today": "stars of 10,000 or more show as '12.4k'". Break: a rounded-up number ("1000k" at 999,999),
    // or thousands from 1,000 on.
    @Test(arguments: [
        (999, "999"), (1000, "1000"), (9999, "9999"), (10_000, "10k"), (12_400, "12.4k"), (999_999, "999.9k"),
    ])
    func fromTenThousandTheStarsAreInThousands(stars: Int, shown: String) {
        #expect(StarCount.shown(stars) == shown)
    }

    // Break: a tap that leaves the old side there, VoiceOver reading the side nobody sees, or not saying which tile is
    // picked.
    @Test func aTapOnATileSwapsWhatsUnderThem() async throws {
        try await onScreen(page(streakSide: 100, starsSide: 100)) { view in
            let stars = try await find("12400 stars", in: view)
            let streak = try await find("41 day streak", in: view)
            #expect(streak.accessibilityTraits.isSuperset(of: [.button, .selected]))
            #expect(stars.accessibilityTraits.contains(.button) && !stars.accessibilityTraits.contains(.selected))
            #expect(read(in: view) == ["41 day streak", "12400 stars", "Streak side"])
            #expect(stars.accessibilityActivate())
            _ = try await find("Stars side", in: view)
            #expect(read(in: view) == ["41 day streak", "12400 stars", "Stars side"])
            #expect(try await find("12400 stars", in: view).accessibilityTraits.contains(.selected))
        }
    }

    // Break: a page as tall as the side that shows, so a tap on a tile makes the sheet jump.
    @Test(arguments: [(100.0, 300.0), (300.0, 100.0)])
    func thePageIsAsTallAsItsTallerSide(streakSide: Double, starsSide: Double) {
        let height = { (side: StreakStarsSide, streakSide: Double, starsSide: Double) in
            UIHostingController(rootView: page(opensOn: side, streakSide: streakSide, starsSide: starsSide))
                .sizeThatFits(in: CGSize(width: 354, height: 10_000)).height
        }
        let tall = height(.streak, 300, 300)
        #expect(height(.streak, streakSide, starsSide) == tall)
        #expect(height(.stars, streakSide, starsSide) == tall)
    }

    private func page(opensOn: StreakStarsSide = .streak, streakSide: Double, starsSide: Double) -> some View {
        StreakStarsPage(streak: 41, stars: 12_400, opensOn: opensOn) {
            Text("Streak side").frame(height: streakSide)
        } starsSide: {
            Text("Stars side").frame(height: starsSide)
        }
    }

    /// Shows `screen` in the test host's own scene, read by VoiceOver, while `check` runs.
    private func onScreen(_ screen: some View, _ check: (UIView) async throws -> Void) async throws {
        try Self.readScreens(true)
        defer { try? Self.readScreens(false) }
        let host = UIHostingController(rootView: screen)
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await check(host.view)
    }

    /// Waits for what VoiceOver reads as `label`.
    private func find(_ label: String, in view: UIView) async throws -> NSObject {
        var found: NSObject?
        for _ in 0..<50 where found == nil {
            found = Self.elements(in: view).first { $0.accessibilityLabel == label }
            if found == nil { try await Task.sleep(for: .milliseconds(100)) }
        }
        return try #require(found, "VoiceOver should read \(label)")
    }

    /// Everything VoiceOver reads in `view`, in order.
    private func read(in view: UIView) -> [String] { Self.elements(in: view).compactMap(\.accessibilityLabel) }

    /// SwiftUI describes a screen to VoiceOver only while something reads it. This is the switch UI tests turn on; iOS
    /// has no public one.
    private static func readScreens(_ on: Bool) throws {
        let library = try #require(dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW))
        let turn = try #require(dlsym(library, "_AXSSetAutomationEnabled"))
        unsafeBitCast(turn, to: (@convention(c) (Int32) -> Void).self)(on ? 1 : 0)
    }

    /// Everything VoiceOver can stop on inside `object`.
    private static func elements(in object: NSObject) -> [NSObject] {
        if object.isAccessibilityElement { return [object] }
        let inside = (object.accessibilityElements as? [NSObject]) ?? []
        return (inside.isEmpty ? (object as? UIView)?.subviews ?? [] : inside).flatMap(elements)
    }
}
