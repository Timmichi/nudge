import Foundation
import Testing

@testable import Nudge

/// Search on Notes and a friend's lines (spec 015, "What you can do" 4 and 5; decision 20): lines newest day first, 50
/// at a time in whole days.
@MainActor struct NoteLinesStoreTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private func api(_ server: FakeServer) -> Client {
        APIClient.make(config: config, transport: server, accessToken: { realToken })
    }

    /// GET /v1/notes/search's answer: each line an (id, day, text).
    private static func found(_ lines: [(String, String, String)], more: Bool) -> FakeServer.Answer {
        let lines = lines.map { id, day, text in
            #"{"id":"\#(id)","text":"\#(text)","writtenOn":"\#(day)","tags":[],"unsure":[],"me":null,"known":null,"#
                + #""dates":[],"day":"\#(day)"}"#
        }
        return .json(.ok, #"{"lines":[\#(lines.joined(separator: ","))],"more":\#(more)}"#)
    }

    private func shown(_ store: NoteLinesStore) -> [[String]] {
        guard case .loaded(let days, _) = store.state else { return [] }
        return days.map { [$0.day] + $0.lines.map(\.text) }
    }

    // Break: each line shown as its own day, so a day with two lines gets two cards with Open; or the next 50 lines
    // asked for from the wrong day, so a day shows twice or lines are skipped.
    @Test func linesComeByDayAndOlderOnesFollow() async throws {
        let server = FakeServer([
            Self.found(
                [
                    ("a", "2026-12-21", "Knee surgery Tuesday"), ("b", "2026-12-21", "Lena visits"),
                    ("c", "2026-12-19", "Knee is sore"),
                ], more: true),
            Self.found([("d", "2026-11-30", "Knee brace")], more: false),
        ])
        let store = NoteLinesStore("GET /v1/notes/search", read: NoteLinesStore.search(api(server), words: "knee"))
        await store.load()
        #expect(
            shown(store) == [["2026-12-21", "Knee surgery Tuesday", "Lena visits"], ["2026-12-19", "Knee is sore"]])
        await store.loadMore()
        #expect(server.requests.last?.path == "/v1/notes/search?q=knee&before=2026-12-19")
        #expect(shown(store).map(\.first) == ["2026-12-21", "2026-12-19", "2026-11-30"])
    }

    // Break: the answer for "kn", which lands after the one for "knee", showing lines without "knee" under "knee".
    @Test func anOlderSearchThatAnswersLateNeverReplacesTheNewerOne() async throws {
        let late = FakeServer.Held(Self.found([("x", "2026-12-20", "Kneading bread")], more: false))
        let server = FakeServer([.held(late), Self.found([("a", "2026-12-21", "Knee surgery")], more: false)])
        let store = NoteLinesStore("GET /v1/notes/search", read: NoteLinesStore.search(api(server), words: "kn"))
        let first = Task { await store.load() }
        await late.sent()
        await store.show(NoteLinesStore.search(api(server), words: "knee"))
        late.release()
        await first.value
        #expect(shown(store) == [["2026-12-21", "Knee surgery"]])
    }

    // Break: a new search emptying the list while it waits, so the results jump with every letter typed.
    @Test func theLastAnswerStaysWhileTheNextIsOut() async throws {
        let next = FakeServer.Held(Self.found([("a", "2026-12-21", "Knee surgery")], more: false))
        let server = FakeServer([Self.found([("a", "2026-12-21", "Knee surgery")], more: false), .held(next)])
        let store = NoteLinesStore("GET /v1/notes/search", read: NoteLinesStore.search(api(server), words: "kne"))
        await store.load()
        let typing = Task { await store.show(NoteLinesStore.search(api(server), words: "knee")) }
        await next.sent()
        #expect(shown(store) == [["2026-12-21", "Knee surgery"]])
        next.release()
        await typing.value
    }
}
