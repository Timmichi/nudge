import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Split into lines (spec 015, item 8; board "Split into lines"): code cuts the line at its sentence ends, saves the
/// new lines at once, and Undo for 6 s puts the line back as it was.
@MainActor struct NoteSplitTests {
    private static let paragraph =
        "Had coffee with Noah today. He's finally moving on Saturday and she said she'd come help! Her sister is in "
        + "town sometime next month?  Maybe."

    // Break: cutting at every full stop ("2.5 km", "Noah.com"), keeping the space at the start of a piece, or losing
    // the last words when they have no full stop.
    @Test func cutsAtSentenceEnds() {
        #expect(
            NotePageStore.sentences(Self.paragraph) == [
                "Had coffee with Noah today.", "He's finally moving on Saturday and she said she'd come help!",
                "Her sister is in town sometime next month?", "Maybe.",
            ])
        #expect(NotePageStore.sentences("Ran 2.5 km with Noah.com folks") == ["Ran 2.5 km with Noah.com folks"])
    }

    // Break: the pieces not saved (Nudge would read the paragraph as one line), the first piece losing the line's id
    // (its tags and dates would go), or Undo leaving the pieces behind.
    @Test func splitSavesAtOnceAndUndoPutsItBack() async throws {
        // The app makes the pieces' ids, so the split's answer here has only the first piece.
        let server = FakeServer([Self.answer(), Self.answer("Had coffee with Noah today."), Self.answer()])
        let store = await Self.split(server)
        let split = try #require(try lines(server.bodies[1]))
        #expect(split.map { $0["text"] } == NotePageStore.sentences(Self.paragraph))
        #expect(split.first?["id"] == "a")
        #expect(store.split?.pieces.count == 4)
        await store.undoSplit()
        #expect(try lines(server.bodies[2]) == [["id": "a", "text": Self.paragraph]])
        #expect(store.split == nil)
    }

    private static let page =
        #"{"id":"n","day":"2026-12-21","version":"v1","lines":[{"id":"a","text":"P","#
        + #""writtenOn":"2026-12-21","tags":[],"unsure":[],"me":null,"dates":[],"known":null}],"crisis":CRISIS}"#

    /// A page with the paragraph on line "a", loaded, then split.
    private static func store(_ server: FakeServer) -> NotePageStore {
        NotePageStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }), note: Note(id: "n", day: "2026-12-21", version: "v1", lines: []),
            clock: ManualClock())
    }

    private static func split(_ server: FakeServer) async -> NotePageStore {
        let store = NotePageStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }), note: Note(id: "n", day: "2026-12-21", version: "v1", lines: []),
            clock: ManualClock())
        await store.load()
        await store.splitLine("a")
        return store
    }

    private static func answer(_ text: String = paragraph, crisis: Bool = false, id: String = "a") -> FakeServer.Answer
    {
        .json(
            .ok,
            page.replacingOccurrences(of: #""P""#, with: "\"\(text)\"").replacingOccurrences(
                of: "CRISIS", with: "\(crisis)"
            ).replacingOccurrences(of: #""id":"a""#, with: #""id":"\#(id)""#))
    }

    // Break: a split whose save failed showing "Split into 4 lines · Undo" over "Couldn't save · Try again", so the
    // pieces look saved.
    @Test func aFailedSplitSaysSo() async {
        let store = await Self.split(FakeServer([Self.answer(), .offline]))
        #expect(store.problem == .couldntSave)
        #expect(store.split == nil)
    }

    // Break: a menu change that didn't get through earlier making a split that saved look failed, so its Undo goes.
    @Test func aFailedChangeLeavesTheSplitsUndo() async {
        let server = FakeServer([Self.answer(), .offline, Self.answer("Had coffee with Noah today.")])
        let store = Self.store(server)
        await store.load()
        await store.change([.init(line: "a", change: .init(tags: .init(add: ["noah"])))])
        await store.splitLine("a")
        #expect(server.requests.last?.method == .put)
        #expect(store.split?.pieces.count == 4)
    }

    // Break: Undo after typing into a piece putting the line back as it was, so the new words are gone.
    @Test func typingIntoAPieceEndsUndo() async {
        let saving = FakeServer.Held(Self.answer())
        let server = FakeServer([Self.answer(), .held(saving)])
        let store = NotePageStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }), note: Note(id: "n", day: "2026-12-21", version: "v1", lines: []),
            clock: ManualClock())
        await store.load()
        let splitting = Task { await store.splitLine("a") }
        await saving.sent()
        let piece = store.lines[1].id
        store.type(store.lines[1].text + " Saturday at 10.", into: piece)
        #expect(store.split == nil)
        saving.release()
        await splitting.value
        await store.undoSplit()
        #expect(store.lines.contains { $0.id == piece })
    }

    // Break: splitting a line whose words about self-harm showed the crisis screen when typed showing it again,
    // because the server reads the pieces as new lines.
    @Test func splittingDoesntShowTheCrisisScreenAgain() async throws {
        let server = FakeServer([.json(.ok, #"{"id":"n","day":"2026-12-21","version":null,"lines":[]}"#)])
        let store = Self.store(server)
        await store.load()
        let id = try #require(store.lines.first).id
        store.type(Self.paragraph, into: id)
        server.then(Self.answer(crisis: true, id: id))
        await store.flush()
        #expect(store.crisisShown)
        store.crisisShown = false
        server.then(Self.answer("Had coffee with Noah today.", crisis: true, id: id))
        await store.splitLine(id)
        #expect(store.split != nil)
        #expect(!store.crisisShown)
    }

    // Break: Undo after a tag or date change on a piece deleting that piece with its change.
    @Test func aMenuChangeOnAPieceEndsUndo() async throws {
        let server = FakeServer([Self.answer(), Self.answer("Had coffee with Noah today.")])
        let store = await Self.split(server)
        let piece = try #require(store.split?.pieces[1])
        server.then(Self.answer("Had coffee with Noah today."))
        await store.change([.init(line: piece, change: .init(tags: .init(add: ["noah"])))])
        #expect(store.split == nil)
    }

    private func lines(_ body: String) throws -> [[String: String]]? {
        (try JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])?["lines"] as? [[String: String]]
    }
}
