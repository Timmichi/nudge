import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Leaving a note's own page (spec 015, "One running list").
@MainActor struct NoteLeftTests {
    private let clock = ManualClock()

    private func store(_ server: FakeServer) -> NoteListStore {
        let config = appConfig(apiBaseURL: "https://api.example.com")
        return NoteListStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }),
            clock: clock)
    }

    private static func json(_ id: String, _ text: String) -> String {
        #"{"id":"\#(id)","day":"2026-12-21","version":"v1","lines":[{"id":"line-\#(id)","text":"\#(text)","#
            + #""writtenOn":"2026-12-21","tags":[],"unsure":[],"me":null,"dates":[],"known":null}]"#
    }

    private static func saved(_ id: String, _ text: String) -> FakeServer.Answer {
        .json(.ok, json(id, text) + #","crisis":false}"#)
    }

    private static let list = FakeServer.Answer.json(
        .ok,
        #"{"notes":[\#(["a", "b", "c"].map { json($0, "Words of \($0)") + "}" }.joined(separator: ","))],"more":false}"#
    )

    private func notes(_ store: NoteListStore) -> [Note] {
        guard case .loaded(let list) = store.state else { return [] }
        return list.notes
    }

    /// The list read, and its middle note opened.
    private func opened(_ server: FakeServer) async -> (NoteListStore, NotePageStore) {
        let store = store(server)
        await store.load()
        return (store, store.page(notes(store)[1]))
    }

    // Break: the list showing the old words until the save and the next read are back.
    @Test func theListShowsTheNewWordsAtOnce() async {
        let saving = FakeServer.Held(Self.saved("b", "Priya got the job"))
        let server = FakeServer([Self.list, .held(saving)])
        let (store, page) = await opened(server)
        page.type("Priya got the job", into: "line-b")
        let leaving = Task { await store.left(page) }
        await saving.sent()
        #expect(notes(store).map { $0.lines[0].text } == ["Words of a", "Priya got the job", "Words of c"])
        saving.release()
        await leaving.value
        #expect(store.unsaved.isEmpty)
    }

    // Break: a save that fails on the way out going with the screen, so the words are lost and nothing says so; or a
    // second such note replacing the first.
    @Test func notesLeftUnsavedAreKept() async {
        let server = FakeServer([Self.list, .offline, .offline, .offline, .offline])
        let (store, b) = await opened(server)
        let a = store.page(notes(store)[0])
        for page in [a, b] {
            page.type("Noah is back", into: page.lines[0].id)
            await store.left(page)
        }
        #expect(Set(store.unsaved.map(\.id)) == ["a", "b"])
        #expect(store.page(notes(store)[1]) === b)
        // Opened again and saved: the list lets it go.
        server.answers = [Self.saved("b", "Noah is back"), .offline]
        await b.save()
        await store.left(b)
        #expect(store.unsaved.map(\.id) == ["a"])
    }
}
