import Foundation
import Testing

@testable import Nudge

/// The Notes list (spec 015, "What you can do" 1): your days with a note, newest first, 30 days a page.
@MainActor struct NotesStoreTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private func store(_ server: FakeServer) -> NotesStore {
        NotesStore(api: APIClient.make(config: config, transport: server, accessToken: { realToken }))
    }

    /// GET /v1/notes's answer for these days.
    private static func list(_ days: [String], more: Bool) -> String {
        let days = days.map { #"{"day":"\#($0)","title":"","firstWords":"Coffee with Noah","faces":[]}"# }
        return #"{"days":[\#(days.joined(separator: ","))],"more":\#(more)}"#
    }

    private func shown(_ notes: NotesStore) -> [String] {
        guard case .loaded(let days, _) = notes.state else { return [] }
        return days.map(\.day)
    }

    // Break: a failed read of older days leaving the spinner at the end of the list for good, with nothing to tap.
    @Test func aFailedReadOfOlderDaysOffersTryAgain() async {
        let server = FakeServer([.json(.ok, Self.list(["2026-12-21", "2026-12-20"], more: true)), .offline])
        let notes = store(server)
        await notes.load()
        await notes.loadMore()
        #expect(notes.moreFailed)
        #expect(shown(notes) == ["2026-12-21", "2026-12-20"])
        // Try again.
        server.then(.json(.ok, Self.list(["2026-11-30"], more: false)))
        await notes.loadMore()
        #expect(!notes.moreFailed)
        #expect(shown(notes) == ["2026-12-21", "2026-12-20", "2026-11-30"])
    }

    // Break: the read of older days thrown away because the tab was shown again meanwhile, when that read gives the
    // same list: the end of the list is the same, so nothing asks for older days again and the spinner stays.
    @Test func olderDaysStillShowAfterTheSameListIsReadAgain() async {
        let older = FakeServer.Held(.json(.ok, Self.list(["2026-11-30"], more: false)))
        let server = FakeServer([.json(.ok, Self.list(["2026-12-21", "2026-12-20"], more: true)), .held(older)])
        let notes = store(server)
        await notes.load()
        let more = Task { await notes.loadMore() }
        await older.sent()
        // The tab shows again and reads the same list.
        server.then(.json(.ok, Self.list(["2026-12-21", "2026-12-20"], more: true)))
        await notes.load()
        older.release()
        await more.value
        #expect(shown(notes) == ["2026-12-21", "2026-12-20", "2026-11-30"])
    }
}
