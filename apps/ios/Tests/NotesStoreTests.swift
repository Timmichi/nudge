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

/// What a day means on the Notes screens.
@MainActor struct NotesDayTests {
    // Break: the list taking the phone's calendar date, so at 1 AM it shows an empty "Today" for a day the server
    // hasn't started (spec: a Nudge day starts at 3 AM).
    @Test func todayStartsAt3AM() throws {
        let night = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 1)))
        let morning = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 3)))
        #expect(NotesStore.today(night) == "2026-12-21")
        #expect(NotesStore.today(morning) == "2026-12-22")
    }

    // Break: "he" read as a name because Henry and Hector start with it ("Which he?"), or a word with no friends to
    // show read as a name. Spec 015: "Sam?" when two friends share the name, "Who?" for any other word.
    @Test func whoIsForAnyWordThatIsntAName() {
        #expect(NotePageView.isName("Sam", of: ["Sam Kim", "Sam Ortiz"]))
        #expect(!NotePageView.isName("he", of: ["Henry Park", "Hector Ruiz"]))
        #expect(!NotePageView.isName("She", of: ["Shelly Tran", "Sheila Moss"]))
        #expect(!NotePageView.isName("she", of: []))
    }
}
