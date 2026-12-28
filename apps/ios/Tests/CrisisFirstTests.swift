import NudgeUI
import OpenAPIRuntime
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
            // All clear's still picture: its film is skipped when it takes a second to load, as it did on CI.
            .environment(\._accessibilityReduceMotion, allClear)
            .onChange(of: home.crisis, initial: true) { store.covered = home.crisis }
        }
    }

    // Break: the crisis screen waiting under one of Today's until that's tapped or ends, or that one coming back after.
    @Test(arguments: FullScreen.allCases) func itClosesForTheCrisisScreen(screen: FullScreen) async throws {
        try await onToday(screen, crisis: false) { home, open in
            #expect(await soon { open() })
            // It has started, so it's today's.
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

    // Break: one of the flame's still open from before, back over it when Today is built again ("Try again").
    @Test func oneFromBeforeStaysClosed() async throws {
        try await onToday(.goingOut, crisis: true, leftOpen: true) { _, open in
            for _ in 0..<20 {
                try await Task.sleep(for: .milliseconds(100))
                #expect(!open())
            }
        }
    }

    // Break: a tapped notification closing the chat, and the crisis screen over it.
    @Test func aTappedNotificationLeavesItUp() async throws {
        let push = PushNotifications()
        try await atHome(push: push, answer: .json(.ok, #"{"outcome":"crisis"}"#)) { window, _ in
            #expect(await soon { Self.open(in: window) })
            push.opened = .today
            #expect(await soon { push.opened == nil })
            try await Task.sleep(for: .seconds(2))
            #expect(Self.open(in: window))
        }
    }

    // Break: Add a friend back over the chat as soon as the crisis screen closes.
    @Test func addAFriendWaitsForTheChatToo() async throws {
        let answer = FakeServer.Held(.json(.ok, #"{"outcome":"crisis"}"#))
        try await atHome(answer: .held(answer)) { window, _ in
            #expect(try await VoiceOver.find("Add a friend", in: window).accessibilityActivate())
            #expect(await soon { Self.open(in: window) })
            answer.release()
            #expect(try await VoiceOver.find("Close", in: window).accessibilityActivate())
            #expect(await soon { !Self.open(in: window) })
            try await Task.sleep(for: .seconds(2))
            #expect(!Self.open(in: window), "Not over the chat")
            #expect(try await VoiceOver.find("Done", in: window).accessibilityActivate())
            #expect(await soon { Self.open(in: window) })
        }
    }

    // Break: Add a friend, which waited behind the chat, over the promise you asked for there.
    @Test func whatYouOpenFromTheChatComesInstead() async throws {
        let answer = FakeServer.Held(.json(.ok, #"{"outcome":"crisis"}"#))
        try await atHome(answer: .held(answer)) { window, _ in
            #expect(try await VoiceOver.find("Add a friend", in: window).accessibilityActivate())
            #expect(await soon { Self.open(in: window) })
            answer.release()
            #expect(try await VoiceOver.find("Close", in: window).accessibilityActivate())
            #expect(await soon { !Self.open(in: window) })
            #expect(try await VoiceOver.find("New promise", in: window).accessibilityActivate())
            _ = try await VoiceOver.find("Promise it", in: window)
            #expect(try await VoiceOver.find("Cancel", in: window).accessibilityActivate())
            #expect(await soon { !Self.open(in: window) })
            try await Task.sleep(for: .seconds(2))
            #expect(!Self.open(in: window))
        }
    }

    // Break: no sheet opening any more, once a notification closed the chat while Today was away.
    @Test func sheetsOpenAgainAfterTryAgain() async throws {
        let push = PushNotifications()
        try await atHome(push: push, answer: .json(.ok, #"{"outcome":"crisis"}"#)) { window, server in
            #expect(try await VoiceOver.find("Close", in: window).accessibilityActivate())
            #expect(await soon { !Self.open(in: window) })
            server.then(.json(.unauthorized, #"{"error":"unauthorized"}"#), for: "/v1/me")
            NotificationCenter.default.post(name: .NSSystemTimeZoneDidChange, object: nil)
            _ = try await VoiceOver.find("Try again", in: window)
            push.opened = .today
            #expect(await soon { push.opened == nil })
            #expect(try await VoiceOver.find("Try again", in: window).accessibilityActivate())
            #expect(try await VoiceOver.find("Add a friend", in: window).accessibilityActivate())
            #expect(await soon { Self.open(in: window) })
        }
    }

    // Break: a sheet you're in closed, and its words lost, by a chat that opens to ask if Nudge's AI is OK.
    @Test func theChatNeverClosesASheetToAsk() async throws {
        let answer = FakeServer.Held(.json(.ok, #"{"outcome":"no_consent"}"#))
        try await atHome(answer: .offline) { window, server in
            #expect(await soon { server.requests.contains { $0.path == Self.messages } })
            server.then(.held(answer), for: Self.messages)
            #expect(try await VoiceOver.find("Tell Nudge anything", in: window).accessibilityActivate())
            let again = try await VoiceOver.find("Nudge: Couldn't reach Nudge · Try again", in: window)
            #expect(again.accessibilityActivate())
            await answer.sent()
            // Closes the chat for the sheet.
            #expect(try await VoiceOver.find("New promise", in: window).accessibilityActivate())
            #expect(await soon { Self.open(in: window) })
            answer.release()
            _ = try await VoiceOver.find("Allow", in: window)
            // A closing sheet takes about a second.
            try await Task.sleep(for: .seconds(3))
            #expect(Self.open(in: window))
        }
    }

    // Break: the new promise you had open gone for good, or still in the way, once the crisis screen closes.
    @Test func aSheetComesBackAfterTheCrisisScreen() async throws {
        let answer = FakeServer.Held(.json(.ok, #"{"outcome":"crisis"}"#))
        try await atHome(answer: .offline) { window, server in
            #expect(await soon { server.requests.contains { $0.path == Self.messages } })
            server.then(.held(answer), for: Self.messages)
            #expect(try await VoiceOver.find("Tell Nudge anything", in: window).accessibilityActivate())
            let again = try await VoiceOver.find("Nudge: Couldn't reach Nudge · Try again", in: window)
            #expect(again.accessibilityActivate())
            await answer.sent()
            #expect(try await VoiceOver.find("New promise", in: window).accessibilityActivate())
            _ = try await VoiceOver.find("Promise it", in: window)
            answer.release()
            #expect(try await VoiceOver.find("Close", in: window).accessibilityActivate())
            #expect(try await VoiceOver.find("Done", in: window).accessibilityActivate())
            _ = try await VoiceOver.find("Promise it", in: window)
        }
    }

    private static let day = "2027-03-03"
    private static let messages = "/v1/agent/messages"

    private static func open(in window: UIWindow) -> Bool { window.rootViewController?.presentedViewController != nil }

    /// The whole home screen of someone with no friends yet, whose last words had no answer when the app closed.
    /// `answer` is what they get now.
    private func atHome(
        push: PushNotifications = PushNotifications(), answer: FakeServer.Answer,
        _ check: (UIWindow, FakeServer) async throws -> Void
    ) async throws {
        let account = "crisis-first"
        defer { UserDefaults.standard.removeObject(forKey: "chat-\(account)") }
        let before = ChatStore(api: api(FakeServer([])), account: account)
        await before.send("I don't want to be here anymore")
        #expect(before.canTryAgain)
        // One answer to everything else Home asks for.
        let rest = FakeServer.Answer.json(
            .ok,
            #"{"id":"u1","timeZone":"Europe/Paris","agentConsent":true,"notifications":{"reviewOn":true,"#
                + #""reviewAt":"20:00","stillOpenOn":true,"stillOpenAt":"18:00","checkInWarningOn":true},"#
                + #""hasFriends":false,"rerollsPaused":false,"days":[{"date":"\#(Self.day)","name":"Wed","bubbles":[],"#
                + #""friends":[],"done":0,"total":0}],"streak":null}"#)
        let server = FakeServer(Array(repeating: rest, count: 200))
        server.then(answer, for: Self.messages)
        let home = HomeView(api: api(server), account: account, isTestUser: false, signOut: {})
        try await VoiceOver.onScreen(home.environment(push)) { view in
            let window = try #require(view.window)
            try await check(window, server)
            // A sheet left open keeps its keyboard, and the next test's page then stops short of its last line.
            window.rootViewController?.dismiss(animated: false)
            #expect(await soon { !Self.open(in: window) })
            window.rootViewController = nil
        }
    }

    private func api(_ transport: any ClientTransport) -> Client {
        APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: transport,
            accessToken: { realToken })
    }

    /// Today with `screen` due, and whether a full screen is open over it.
    private func onToday(
        _ screen: FullScreen, crisis: Bool, leftOpen: Bool = false,
        _ check: (Home, @MainActor () -> Bool) async throws -> Void
    ) async throws {
        let up = screen == .colourDay ? #"{"from":29,"to":30,"milestone":30}"# : "null"
        let late = screen == .goingOut ? #"{"friendId":"leo","daysLate":3,"reason":"due_day"}"# : ""
        let store = TodayStore(
            api: api(
                StubTransport(
                    json:
                        #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"\#(Self.day)","name":"Wed","bubbles":[],"#
                        + #""friends":[],"done":0,"total":0}],"streak":{"days":30,"flame":"\#(late.isEmpty ? "going" : "paused")","#
                        + #""outOn":null,"gotTo":null,"save":{"open":\#(!late.isEmpty),"savedToday":false,"nextOn":null},"#
                        + #""late":[\#(late)],"state":"at_risk","monthRing":false,"wentUp":\#(up),"lost":null}}"#)))
        await store.load()
        _ = try #require(store.board)
        let defaults = try #require(UserDefaults(suiteName: "crisis-first-\(UUID().uuidString)"))
        let home = Home()
        home.crisis = crisis
        UserDefaults.standard.removeObject(forKey: "allClearPlayedOn")
        defer { UserDefaults.standard.removeObject(forKey: "allClearPlayedOn") }
        let flameScreens = FlameScreens(account: "ana", defaults: defaults)
        if leftOpen { flameScreens.show(try #require(flameScreens.due(store.board) { _ in "Leo" })) }
        let today = Today(home: home, store: store, flameScreens: flameScreens, allClear: screen == .allClear)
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
