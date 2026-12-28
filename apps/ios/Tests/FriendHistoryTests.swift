import Foundation
import NudgeUI
import SwiftUI
import Testing

@testable import Nudge

/// "With Leo" on a friend's page (specs/003-friends, "Friend history"). What each row says comes from the spec.
@MainActor struct FriendHistoryTests {
    private func store(_ server: FakeServer) -> FriendHistoryStore {
        FriendHistoryStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }), friendId: "f1")
    }

    nonisolated static func page(_ items: String..., next: String? = nil) -> FakeServer.Answer {
        page(items, next: next)
    }

    private nonisolated static func page(_ items: [String], next: String? = nil) -> FakeServer.Answer {
        .json(
            .ok, #"{"items":[\#(items.joined(separator: ","))],"next":\#(next.map { "\"\($0)\"" } ?? "null")}"#)
    }

    /// Something done on Dec 16, for 20.
    private nonisolated static func called(_ id: String) -> String {
        #"{"id":"\#(id)","kind":"did","day":"2026-12-16","countsAs":"call","stars":20}"#
    }

    private nonisolated static func promise(_ kind: String, _ title: String, _ day: String, stars: Int? = nil) -> String
    {
        #"{"id":"\#(kind)","kind":"\#(kind)","day":"\#(day)","title":"\#(title)","countsAs":"meet_up""#
            + (stars.map { #","stars":\#($0)}"# } ?? "}")
    }

    /// Every kind of row, as the board and the spec word them.
    private nonisolated static let everything = page(
        #"{"id":"due-2026-12-30","kind":"late","day":"2026-12-30"}"#, called("b1"),
        #"{"id":"b2","kind":"did","day":"2026-12-16","countsAs":"text"}"#,
        promise("kept", "lunch", "2026-12-12", stars: 50), promise("kept_late", "coffee", "2026-12-11", stars: 40),
        promise("missed", "help Leo move", "2026-12-09"), promise("let_go", "call Leo", "2026-12-03"),
        promise("they_cancelled", "dinner", "2026-12-02"), promise("called_off", "a walk", "2026-12-01"),
        // From a newer server: this app has no words for it.
        #"{"id":"b9","kind":"rhythm_changed","day":"2026-11-30"}"#)

    // Break: a row in other words than the spec's, a "0" where a bigger thing took the day's stars, or a kind this app
    // doesn't know showing as an empty row.
    @Test func eachRowSaysWhatHappened() async throws {
        let history = store(FakeServer([Self.everything]))
        await history.load()
        try await VoiceOver.onScreen(FriendHistory(name: "Leo", history: history)) { view in
            let showMore = try await VoiceOver.find("Show more", in: view)
            #expect(showMore.accessibilityActivate())
            _ = try await VoiceOver.find("Called off: a walk, Tue, Dec 1", in: view)
            #expect(
                VoiceOver.read(in: view) == [
                    "WITH LEO", "Late catch-up, Due Wed, Dec 30", "Called, Wed, Dec 16, 20 stars",
                    "Texted, Wed, Dec 16", "Kept your word: lunch, Sat, Dec 12, 50 stars",
                    "Kept late: coffee, Fri, Dec 11, 40 stars", "Missed: help Leo move, Wed, Dec 9",
                    "Let go: call Leo, Thu, Dec 3", "Leo cancelled: dinner, Wed, Dec 2",
                    "Called off: a walk, Tue, Dec 1",
                ])
        }
    }

    // Break: the whole list shown at once, or "Show more" gone before the oldest shows, or left after it.
    @Test func showsTheLatestFiveThenTheRest() async throws {
        let server = FakeServer([
            Self.page((1...6).map { Self.called("b\($0)") }, next: "2026-12-16.1.b6"), Self.page(Self.called("b7")),
        ])
        let history = store(server)
        await history.load()
        try await VoiceOver.onScreen(FriendHistory(name: "Leo", history: history)) { view in
            let toAllLoaded = try await showMore(after: 5, in: view)
            #expect(toAllLoaded.accessibilityActivate())
            let toNextPage = try await showMore(after: 6, in: view)
            #expect(toNextPage.accessibilityActivate())
            #expect(await eventually { calls(in: view) == 7 })
            #expect(!VoiceOver.read(in: view).contains("Show more"))
        }
        #expect(server.requests.last?.path == "/v1/friends/f1/history?after=2026-12-16.1.b6")
    }

    // Break: a heading over nothing, or an error, for a friend with no history yet, or with today's server, which has no
    // such list (404).
    @Test(arguments: [
        FriendHistoryTests.page(), .json(.notFound, #"{"message":"Route not found","error":"Not Found"}"#), .offline,
    ])
    func withNothingToListThereIsNoSection(_ answer: FakeServer.Answer) async throws {
        let history = store(FakeServer([answer]))
        await history.load()
        try await VoiceOver.onScreen(
            VStack {
                Text("Rhythm")
                FriendHistory(name: "Leo", history: history)
            }
        ) { view in
            _ = try await VoiceOver.find("Rhythm", in: view)
            #expect(VoiceOver.read(in: view) == ["Rhythm"])
        }
    }

    // Break: going offline emptying the list, older ones that didn't come saying nothing, or that error still there the
    // next time the page opens.
    @Test func aFailedReadKeepsTheList() async {
        let history = store(
            FakeServer([Self.page(Self.called("b1"), next: "2026-12-16.1.b1"), .offline, .offline, .offline]))
        await history.load()
        await history.load()
        #expect(history.items.map(\.id) == ["b1"])
        #expect(history.problem == nil)
        await history.more()
        #expect(history.items.map(\.id) == ["b1"])
        #expect(history.problem == "Couldn't reach Nudge. Check your connection, then try again.")
        await history.load()
        #expect(history.problem == nil)
    }

    // Break: coming back to Nudge folding the list you had opened back to its first page.
    @Test func readAgainItGoesAsFarBackAsItShows() async {
        let (first, second) = (Self.page(Self.called("b1"), next: "2026-12-16.1.b1"), Self.page(Self.called("b2")))
        let history = store(FakeServer([first, second, first, second]))
        await history.load()
        await history.more()
        await history.load()
        #expect(history.items.map(\.id) == ["b1", "b2"])
        #expect(history.next == nil)
    }

    // Break: "13 of 16" reading everything there ever was, or asking again and again without a connection.
    @Test func readsBackOnlyAsFarAsAsked() async {
        let late = #"{"id":"b2","kind":"late","day":"2026-09-30"}"#
        let pages = [Self.page(Self.called("b1"), next: "2026-12-16.1.b1"), Self.page(late, next: "2026-09-30.1.b2")]
        let server = FakeServer(pages)
        let history = store(server)
        await history.load()
        await history.readBack(to: "2026-10-01")
        #expect(history.items.map(\.id) == ["b1", "b2"])
        #expect(server.requests.count == 2)

        let offline = store(FakeServer([pages[0], .offline]))
        await offline.load()
        await offline.readBack(to: "2026-10-01")
        #expect(offline.items.map(\.id) == ["b1"])
        #expect(offline.problem == "Couldn't reach Nudge. Check your connection, then try again.")
    }

    // Break: "13 of 16" tapped while "Show more" is still loading, leaving the late and missed ones behind it.
    @Test func readsBackPastAShowMoreThatIsStillRunning() async {
        let pages = [
            Self.page(Self.called("b1"), next: "2026-12-16.1.b1"),
            Self.page(Self.called("b2"), next: "2026-12-16.1.b2"),
        ]
        let late = Self.page(#"{"id":"b3","kind":"late","day":"2026-09-30"}"#)
        let held = FakeServer.Held(pages[1])
        let history = store(FakeServer([pages[0], .held(held), late]))
        await history.load()
        let showing = Task { await history.more() }
        await held.sent()
        let back = Task { await history.readBack(to: "2026-10-01") }
        try? await Task.sleep(for: .milliseconds(50))
        held.release()
        await showing.value
        await back.value
        #expect(history.items.map(\.id) == ["b1", "b2", "b3"])

        // The one it waited for doesn't come: it stops there and doesn't ask again.
        let lost = FakeServer.Held(.offline)
        let server = FakeServer([pages[0], .held(lost), late])
        let failing = store(server)
        await failing.load()
        let trying = Task { await failing.more() }
        await lost.sent()
        let waiting = Task { await failing.readBack(to: "2026-10-01") }
        try? await Task.sleep(for: .milliseconds(50))
        lost.release()
        await trying.value
        await waiting.value
        #expect(failing.items.map(\.id) == ["b1"])
        #expect(failing.problem == "Couldn't reach Nudge. Check your connection, then try again.")
        #expect(server.requests.count == 2)
    }

    /// "Show more", once this many rows show.
    private func showMore(after count: Int, in view: UIView) async throws -> NSObject {
        #expect(await eventually { calls(in: view) == count })
        return try await VoiceOver.find("Show more", in: view)
    }

    private func calls(in view: UIView) -> Int { VoiceOver.read(in: view).filter { $0.hasPrefix("Called") }.count }
}
