import Foundation
import Testing

@testable import Nudge

/// Search on Notes (spec 015, "One running list"): the lines with every word typed, newest day first, in whole days.
@MainActor struct NoteSearchTests {
    private func api(_ server: FakeServer) -> Client {
        APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: server, accessToken: { realToken })
    }

    /// GET /v1/notes/search's answer: each line an (id, day, text), on the note "note-<id>".
    private static func found(_ lines: [(String, String, String)], more: Bool = false) -> FakeServer.Answer {
        let lines = lines.map { id, day, text in
            #"{"id":"\#(id)","text":"\#(text)","writtenOn":"\#(day)","tags":[],"unsure":[],"me":null,"known":null,"#
                + #""dates":[],"noteId":"note-\#(id)","day":"\#(day)","aboutAll":true}"#
        }
        return .json(.ok, #"{"lines":[\#(lines.joined(separator: ","))],"more":\#(more)}"#)
    }

    private func shown(_ search: NoteSearch) -> [String]? {
        guard case .loaded(let found) = search.state else { return nil }
        return found.lines.map(\.line.text)
    }

    // Break: the next lines asked for from the wrong day, so a day shows twice or lines are skipped.
    @Test func olderLinesFollow() async {
        let server = FakeServer([
            Self.found([("a", "2026-12-21", "Knee surgery Tuesday"), ("b", "2026-12-19", "Knee is sore")], more: true),
            Self.found([("c", "2026-11-30", "Knee brace")]),
        ])
        let search = NoteSearch(api: api(server))
        await search.search("knee")
        await search.loadMore()
        #expect(server.requests.last?.path == "/v1/notes/search?q=knee&before=2026-12-19")
        #expect(shown(search) == ["Knee surgery Tuesday", "Knee is sore", "Knee brace"])
    }

    // Break: the answer for "kn", landing after the one for "knee", showing lines without "knee" under it.
    @Test func aLateAnswerNeverReplacesTheNewerOne() async {
        let late = FakeServer.Held(Self.found([("x", "2026-12-20", "Kneading bread")]))
        let server = FakeServer([.held(late), Self.found([("a", "2026-12-21", "Knee surgery")])])
        let search = NoteSearch(api: api(server))
        let first = Task { await search.search("kn") }
        await late.sent()
        await search.search("knee")
        late.release()
        await first.value
        #expect(shown(search) == ["Knee surgery"])
    }

    // Break: a failed search leaving the last words' lines up as if they had the new ones; or, back from a note with a bad
    // signal, the lines you were looking at gone.
    @Test func aFailureOnlyShowsForNewWords() async {
        let server = FakeServer([Self.found([("a", "2026-12-21", "Knee surgery")]), .offline, .offline])
        let search = NoteSearch(api: api(server))
        await search.search("knee")
        await search.search("knee")
        #expect(shown(search) == ["Knee surgery"])
        await search.search("bread")
        #expect(search.state == .failed)
    }

    // Break: back from a found note, the results cut to their first page, so the line you were at is gone; or a line
    // further back that you just deleted still there.
    @Test func searchingTheSameWordsAgainReadsAsFarBack() async {
        let first = Self.found([("a", "2026-12-21", "Knee surgery")], more: true)
        let server = FakeServer([
            first, Self.found([("b", "2026-11-30", "Knee brace"), ("c", "2026-11-02", "Knee hurts")]),
            Self.found([("n", "2026-12-22", "Knee is better"), ("a", "2026-12-21", "Knee surgery")], more: true),
            Self.found([("c", "2026-11-02", "Knee hurts")]),
        ])
        let search = NoteSearch(api: api(server))
        await search.search("knee")
        await search.loadMore()
        await search.search("knee")
        #expect(shown(search) == ["Knee is better", "Knee surgery", "Knee hurts"])
    }

    // Break: older lines that fail to load while the same words are searched again leaving a spinner that never ends.
    @Test func olderLinesThatFailOfferTryAgain() async {
        let late = FakeServer.Held(.offline)
        let server = FakeServer([
            Self.found([("a", "2026-12-21", "Knee surgery")], more: true), .held(late), .offline,
        ])
        let search = NoteSearch(api: api(server))
        await search.search("knee")
        let older = Task { await search.loadMore() }
        await late.sent()
        await search.search("knee")
        late.release()
        await older.value
        #expect(search.moreFailed)
    }

    // Break: a found line on a note further back than the list has read opening nothing.
    @Test func aNoteFurtherBackIsRead() async {
        let server = FakeServer([
            .json(.ok, #"{"id":"old","day":"2025-03-02","version":"v1","lines":[]}"#), .offline,
        ])
        let notes = NoteListStore(api: api(server), account: UUID().uuidString, friends: { [] }, clock: ManualClock())
        #expect(await notes.note("old")?.day == "2025-03-02")
        #expect(await notes.note("other") == nil)
        #expect(notes.message?.kind == .couldntOpen)
    }
}
