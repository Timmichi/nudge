import NudgeUI
import Testing

@testable import Nudge

/// Who and when, under each line of an open note (spec 015, "One running list").
@MainActor struct NoteChipsTests {
    // Break: every line's dates gathered in one place again, so a long note doesn't show which line a date is from.
    @Test func eachLineHasItsOwn() {
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: FakeServer([]),
            accessToken: { realToken })
        func line(_ id: String, on days: [String]) -> NotePage.Line {
            NotePage.Line(
                id: id, text: id, writtenOn: "2026-12-21", tags: [], unsure: [], me: "you",
                dates: days.enumerated().map { .init(place: $0 + 1, on: $1, until: nil, span: "day", sure: true) })
        }
        let rows = NoteChips(friends: FriendsStore(api: api), photos: ContactPhotos()).rows([
            line("a", on: ["2026-12-25"]), line("b", on: []), line("c", on: ["2027-01-04"]),
        ])
        #expect(rows.map(\.id) == ["a", "b", "c"])
        #expect(rows.map { $0.dates.map(\.shown) } == [["Fri, Dec 25"], [], ["Mon, Jan 4"]])
        #expect(rows.allSatisfy { $0.tags.map(\.id) == ["me"] })
    }
}
