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
        let page =
            #"{"day":"2026-12-21","title":"Monday, Dec 21","version":"v1","lines":[{"id":"a","text":"P","#
            + #""writtenOn":"2026-12-21","tags":[],"unsure":[],"me":null,"dates":[],"known":null}]}"#
        let clock = ManualClock()
        let server = FakeServer([.json(.ok, page.replacingOccurrences(of: #""P""#, with: "\"\(Self.paragraph)\""))])
        let store = NotePageStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }), day: "2026-12-21", clock: clock)
        await store.load()
        server.answers += [.json(.ok, page), .json(.ok, page)]
        await store.splitLine("a")
        let split = try #require(try lines(server.bodies[1]))
        #expect(split.map { $0["text"] } == NotePageStore.sentences(Self.paragraph))
        #expect(split.first?["id"] == "a")
        #expect(store.split?.pieces.count == 4)
        await store.undoSplit()
        #expect(try lines(server.bodies[2]) == [["id": "a", "text": Self.paragraph]])
        #expect(store.split == nil)
    }

    private func lines(_ body: String) throws -> [[String: String]]? {
        (try JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])?["lines"] as? [[String: String]]
    }
}
