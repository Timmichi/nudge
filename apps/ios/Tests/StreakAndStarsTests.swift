import NudgeUI
import SwiftUI
import Testing
import UIKit

@testable import Nudge
@testable import NudgeUI

/// The streak and the stars: the stars in short words, and the streak sheet's Stars row, which opens the stars sheet,
/// also with no streak (Tim, 2026-12-23; `specs/008-stars-streak`, item 6). The row is pressed as VoiceOver presses it,
/// on the sheet as it stands in the app.
@MainActor struct StreakAndStarsTests {
    // Main spec, "Today": "stars of 10,000 or more show as '12.4k'". Break: a rounded-up number ("1000k" at 999,999),
    // or thousands from 1,000 on.
    @Test(arguments: [
        (999, "999"), (1000, "1000"), (9999, "9999"), (10_000, "10k"), (12_400, "12.4k"), (999_999, "999.9k"),
    ])
    func fromTenThousandTheStarsAreInThousands(stars: Int, shown: String) {
        #expect(StarCount.shown(stars) == shown)
    }

    // Break: the row still showing the total near the week's limit, when the top of Today shows the week.
    @Test func nearTheWeeksLimitTheStarsAreTheWeeks() {
        #expect(StarCount.shown(12_400, week: (770, 800)) == "770 / 800")
    }

    // Break: the row opening nothing, or missing when the streak can't be loaded (nil); or a count that isn't Today's.
    @Test(arguments: [0, 41, nil])
    func theStarsRowOpensTheStarsSheet(streak: Int?) async throws {
        let read = streak.map {
            FakeServer.Answer.json(
                .ok, #"{"days":\#($0),"best":41,"daysShowedUp":212,"nextMilestone":50,"month":[]}"#)
        }
        let store = makeStore(Self.today(streak: streak ?? 41), read ?? .offline)
        await store.load()
        store.sheet = .streak
        let sheet = TodaySheetView(
            sheet: .streak, store: store, photos: ContactPhotos(), friends: FriendsStore(api: store.api))
        try await press("Stars", on: sheet) { #expect($0.accessibilityValue == "12.4k") }
        guard case .stars = store.sheet else {
            Issue.record("The row should open the stars sheet, not \(String(describing: store.sheet))")
            return
        }
    }

    private func makeStore(_ answers: FakeServer.Answer...) -> TodayStore {
        TodayStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: FakeServer(answers),
                accessToken: { realToken }))
    }

    /// Shows `screen` in the test host's own scene, waits for the button VoiceOver reads as `label`, checks it and
    /// presses it.
    private func press(_ label: String, on screen: some View, check: (NSObject) -> Void) async throws {
        try Self.readScreens(true)
        defer { try? Self.readScreens(false) }
        let host = UIHostingController(rootView: screen)
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        var found: NSObject?
        for _ in 0..<50 where found == nil {
            try await Task.sleep(for: .milliseconds(100))
            found = Self.elements(in: host.view).first { $0.accessibilityLabel == label }
        }
        let button = try #require(found, "VoiceOver should read a button, \(label)")
        #expect(button.accessibilityTraits.contains(.button))
        check(button)
        #expect(button.accessibilityActivate())
    }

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

    private static func today(streak: Int) -> FakeServer.Answer {
        .json(
            .ok,
            #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-08","name":"Tue","#
                + #""bubbles":[],"friends":[],"done":0,"total":0}],"stars":{"total":12400,"week":0},"#
                + #""streak":{"days":\#(streak),"state":"going","monthRing":false,"wentUp":null,"lost":null},"#
                + #""toSettle":null}"#)
    }
}
