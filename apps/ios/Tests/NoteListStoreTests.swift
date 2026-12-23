import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Notes as one running list (spec 015): newest first.
@MainActor struct NoteListStoreTests {
    private func store(_ server: FakeServer) -> NoteListStore {
        let config = appConfig(apiBaseURL: "https://api.example.com")
        return NoteListStore(api: APIClient.make(config: config, transport: server, accessToken: { realToken }))
    }

    /// A note of one line, "Words of <id>".
    private static func note(_ id: String, day: String = "2026-12-21") -> String {
        #"{"id":"\#(id)","day":"\#(day)","version":"v1","lines":[{"id":"line-\#(id)","text":"Words of \#(id)","#
            + #""writtenOn":"\#(day)","tags":[],"unsure":[],"me":null,"dates":[],"known":null}]}"#
    }

    private static func list(_ notes: [String], more: Bool = false) -> FakeServer.Answer {
        .json(.ok, #"{"notes":[\#(notes.joined(separator: ","))],"more":\#(more)}"#)
    }

    private func ids(_ store: NoteListStore) -> [String]? {
        guard case .loaded(let list) = store.state else { return nil }
        return list.notes.map(\.id)
    }

    private func sent(_ server: FakeServer) -> [String] { server.requests.map { "\($0.method) \($0.path ?? "")" } }

    // Break: older notes scrolled to dropped each time the tab shows, so the list jumps back to its first page.
    @Test func readingAgainKeepsTheOlderNotesHere() async {
        let server = FakeServer([
            Self.list([Self.note("b"), Self.note("a")], more: true), Self.list([Self.note("old")]),
            Self.list([Self.note("new"), Self.note("b"), Self.note("a")], more: true),
        ])
        let notes = store(server)
        await notes.load()
        await notes.loadMore()
        #expect(sent(server).last == "GET /v1/notes/list?before=a")
        await notes.load()
        #expect(ids(notes) == ["new", "b", "a", "old"])
    }

    // Break: a failed read of older notes leaving the spinner at the end for good; or, once the last note was deleted
    // on another phone, Try again asking for what's after it for good.
    @Test func theEndOfTheListCanAlwaysBeReadAgain() async {
        let server = FakeServer([Self.list([Self.note("b"), Self.note("a")], more: true), .offline])
        let notes = store(server)
        await notes.load()
        await notes.loadMore()
        #expect(notes.moreFailed)
        server.then(.json(.notFound, #"{"error":"not_found"}"#))
        server.then(.offline)
        await notes.loadMore()
        #expect(notes.moreFailed)
        server.then(.json(.notFound, #"{"error":"not_found"}"#))
        server.then(Self.list([Self.note("b")], more: false))
        await notes.loadMore()
        #expect(!notes.moreFailed)
        #expect(ids(notes) == ["b"])
    }
}
