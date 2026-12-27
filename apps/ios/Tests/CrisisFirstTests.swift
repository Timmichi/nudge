import NudgeUI
import SwiftUI
import Testing

@testable import Nudge

/// The crisis screen is on screen at once, whatever Today is showing (specs/010-nudge-agent, "Crisis screen"). iOS opens
/// one full screen at a time, so each of Today's has to close for it, and none may open over it.
@Suite(.serialized) @MainActor struct CrisisFirstTests {
    enum FullScreen: CaseIterable { case colourDay, goingOut, allClear }

    /// What HomeView tells Today.
    @MainActor @Observable final class Home {
        var crisis = false
        var clears = 0
    }

    private struct Today: View {
        let home: Home
        let store: TodayStore
        let flameScreens: FlameScreens
        let allClear: Bool

        var body: some View {
            Group {
                if allClear, let board = store.board {
                    TodayView(
                        board: board, photos: ContactPhotos(), stars: 0, onMenu: {}, pill: nil, clears: home.clears,
                        covered: store.covered)
                } else {
                    TodayScreen(
                        store: store, photos: ContactPhotos(), refresh: 0, flameScreens: flameScreens,
                        friendName: { _ in "Leo" })
                }
            }
            .environment(\.crisisShown, home.crisis)
            // The test's own window has no scene to say the app is open.
            .environment(\.scenePhase, .active)
            .onChange(of: home.crisis, initial: true) { store.covered = home.crisis }
        }
    }

    // Break: the crisis screen waiting under one of Today's until that's tapped or ends, or that one coming back after.
    @Test(arguments: FullScreen.allCases) func itClosesForTheCrisisScreen(screen: FullScreen) async throws {
        try await onToday(screen, crisis: false) { home, open in
            #expect(await soon { open() })
            // The film has started, so it's today's.
            if screen == .allClear { #expect(await soon { AllClearMemory().played(on: Self.day) }) }
            home.crisis = true
            // At once: All clear ends by itself seconds later.
            #expect(await soon(within: 10) { !open() })
            home.crisis = false
            try await Task.sleep(for: .seconds(2))
            #expect(!open())
        }
    }

    // Break: one of Today's opening over the crisis screen, or lost for the day because it waited.
    @Test(arguments: FullScreen.allCases) func itWaitsForTheCrisisScreen(screen: FullScreen) async throws {
        try await onToday(screen, crisis: true) { home, open in
            for _ in 0..<20 {
                try await Task.sleep(for: .milliseconds(100))
                #expect(!open())
            }
            home.crisis = false
            #expect(await soon { open() })
        }
    }

    private static let day = "2027-03-03"

    /// Today with `screen` due, and whether a full screen is open over it.
    private func onToday(
        _ screen: FullScreen, crisis: Bool, _ check: (Home, @MainActor () -> Bool) async throws -> Void
    ) async throws {
        let up = screen == .colourDay ? #"{"from":29,"to":30,"milestone":30}"# : "null"
        let late = screen == .goingOut ? #"{"friendId":"leo","daysLate":3,"reason":"due_day"}"# : ""
        let transport = StubTransport(
            json: #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"\#(Self.day)","name":"Wed","bubbles":[],"#
                + #""friends":[],"done":0,"total":0}],"streak":{"days":30,"flame":"\#(late.isEmpty ? "going" : "paused")","#
                + #""outOn":null,"gotTo":null,"save":{"open":\#(!late.isEmpty),"savedToday":false,"nextOn":null},"#
                + #""late":[\#(late)],"state":"at_risk","monthRing":false,"wentUp":\#(up),"lost":null}}"#)
        let store = TodayStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: transport,
                accessToken: { realToken }))
        await store.load()
        _ = try #require(store.board)
        let defaults = try #require(UserDefaults(suiteName: "crisis-first-\(UUID().uuidString)"))
        let home = Home()
        home.crisis = crisis
        UserDefaults.standard.removeObject(forKey: "allClearPlayedOn")
        defer { UserDefaults.standard.removeObject(forKey: "allClearPlayedOn") }
        let today = Today(
            home: home, store: store, flameScreens: FlameScreens(account: "ana", defaults: defaults),
            allClear: screen == .allClear)
        try await VoiceOver.onScreen(today) { view in
            try await Task.sleep(for: .milliseconds(100))
            home.clears += 1
            try await check(home) { view.window?.rootViewController?.presentedViewController != nil }
        }
    }

    /// `within` is in tenths of a second.
    private func soon(within: Int = 80, _ condition: @MainActor () -> Bool) async -> Bool {
        for _ in 0..<within where !condition() { try? await Task.sleep(for: .milliseconds(100)) }
        return condition()
    }
}
