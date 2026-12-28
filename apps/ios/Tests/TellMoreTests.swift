import NudgeUI
import SwiftUI
import Testing

@testable import Nudge

/// "Tell Nudge something about Noah" on his page, over the tabs with the app's own box (spec 015, "What Nudge knows").
@MainActor struct TellMoreTests {
    private struct Screen: View {
        let friends: FriendsStore
        let notes: NotePages
        let today: TodayStore
        @State private var open = true

        var body: some View {
            NavigationStack {
                Color.clear
                    .appFrame(
                        chrome: notes.chrome, speaking: nil, remindersLeft: nil, friends: friends.all, onPromise: {},
                        onSend: { _ in }, onSoon: { _ in }
                    ) {
                        Drawer(name: "You", initials: nil, streak: 0, stars: 0, onSettings: {})
                    }
                    .navigationDestination(isPresented: $open) {
                        FriendPage(
                            id: "f1", store: friends, photos: ContactPhotos(), repeating: [], flame: FlameNow(),
                            today: today)
                    }
            }
            .environment(\.notePages, notes)
        }
    }

    // Break: the box opened once his page has gone, so the Friends list shows alone first, as if the app went back by
    // mistake; or its keyboard brought up before that, which leaves the box behind it. Or his name, typed there for you,
    // opening the list that opens on @, or sent as a friend you picked; or what you type next going in front of it.
    @Test func theBoxOpensAtTheTapAndItsKeyboardOnceThePageHasGone() async throws {
        let friend =
            #"{"id":"f1","firstName":"Noah","shortName":"Noah","rhythmDays":14,"birthday":null,"pips":3,"#
            + #""lastCaughtUpOn":null,"onBreak":null,"status":"Rhythm due Dec 20","nudgesADay":1,"birthdayNudges":true}"#
        let server = FakeServer([
            .json(.ok, #"{"groups":[{"group":"everyone_else","friends":[\#(friend)]}]}"#),
            .json(.ok, #"{"lines":[],"more":false,"knows":{"facts":[],"patterns":[],"replaced":[]}}"#),
        ])
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: server, accessToken: { realToken })
        let friends = FriendsStore(api: api)
        await friends.load()
        let chrome = ChromeState()
        let list = NoteListStore(api: api, account: UUID().uuidString, friends: { [] }, clock: ManualClock())
        let notes = NotePages(list: list, speaking: nil, chrome: chrome, keyboard: EarlyKeyboard())

        try await VoiceOver.onScreen(Screen(friends: friends, notes: notes, today: TodayStore(api: api))) { view in
            let tell = try await VoiceOver.find("Tell Nudge something about Noah", in: view)
            let root = try #require(view.window?.rootViewController)
            let pages = try #require(Self.pages(under: root))
            #expect(await eventually { pages.transitionCoordinator == nil })

            #expect(tell.accessibilityActivate())
            #expect(chrome.boxOpen, "The box should open at the tap")
            #expect(chrome.draft == "Noah ")

            var early = false
            let typing = await eventually {
                guard let field = Self.field(in: view) else { return false }
                // A keyboard of its own: GitHub's Macs lose iOS's.
                if field.inputView == nil { field.inputView = UIView() }
                guard field.isFirstResponder else { return false }
                early = pages.viewControllers.count > 1 || pages.transitionCoordinator != nil
                return true
            }
            #expect(typing, "The keyboard should come up")
            #expect(!early, "The keyboard should wait until the page has gone")

            let most = ChatCalls.friendsPicked
            #expect(chrome.words.listed(at: chrome.cursor, among: friends.all, atMost: most) == nil, "No list")
            #expect(chrome.words.friendIds.isEmpty, "Nobody is picked")
            try #require(Self.field(in: view)).insertText("runs")
            #expect(await eventually { chrome.draft == "Noah runs" }, "The box has \(chrome.draft)")
        }
    }

    private static func pages(under controller: UIViewController) -> UINavigationController? {
        controller as? UINavigationController ?? controller.children.lazy.compactMap { pages(under: $0) }.first
    }

    private static func field(in view: UIView) -> UITextView? {
        view as? UITextView ?? view.subviews.lazy.compactMap { field(in: $0) }.first
    }
}
