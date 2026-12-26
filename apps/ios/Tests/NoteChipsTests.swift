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

    // Break: a "Who?" with no friend to guess opening a menu with nobody in it, or showing in the Notes list; or one with
    // guesses losing its menu while the friends list loads. Spec 015, "\"Who?\" with no guess".
    @Test func whoWithNoGuess() {
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: FakeServer([]),
            accessToken: { realToken })
        func line(_ friendIds: [String]) -> NotePage.Line {
            NotePage.Line(
                id: "a", text: "He got the job! Starts on Monday.", writtenOn: "2026-12-20", tags: [],
                unsure: [.init(said: "He", friendIds: friendIds)], me: nil, dates: [])
        }
        let chips = NoteChips(friends: FriendsStore(api: api), photos: ContactPhotos())
        func opensTheTray(_ friendIds: [String]) -> [Bool] {
            chips.rows([line(friendIds)])[0].tags.map { if case .whoNoGuess("He") = $0.kind { true } else { false } }
        }
        #expect(opensTheTray([]) == [true])
        #expect(opensTheTray(["not-loaded-yet"]) == [false])
        #expect(chips.rows([line([])])[0].offersSplit)
        #expect(chips.tags([line([])]).isEmpty)
    }

    // Break: names swapping places as the note saves, because the friends list and the server each have their own order.
    // Or one the words don't name (picked by hand) going before those they do.
    @Test func namesAreInTheOrderTheWordsSayThem() async {
        let names = ["June", "Priya", "Noah", "Sam K.", "Sam L."]
        let list = names.map {
            #"{"id":"\#($0)","firstName":"\#($0.prefix { $0 != " " })","shortName":"\#($0)","rhythmDays":14,"#
                + #""birthday":null,"pips":3,"lastCaughtUpOn":null,"onBreak":null,"status":"","nudgesADay":1,"#
                + #""birthdayNudges":true}"#
        }
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"),
            transport: StubTransport(
                json: #"{"groups":[{"group":"everyone_else","friends":[\#(list.joined(separator: ","))]}]}"#),
            accessToken: { realToken })
        let friends = FriendsStore(api: api)
        await friends.load()
        #expect(friends.all.map(\.id) == names)
        func shown(_ text: String, tagged: [String]) -> [String] {
            let line = NotePage.Line(
                id: "a", text: text, writtenOn: "2026-12-21", tags: tagged.map { .init(friendId: $0, state: "auto") },
                unsure: [], me: nil, dates: [])
            return NoteChips(friends: friends, photos: ContactPhotos()).tags([line]).map(\.id)
        }
        let text = "Priya and June are moving in"
        let typed = NoteNames.found(in: text, friends: friends.all).friendIds
        #expect(shown(text, tagged: typed) == ["Priya", "June"])
        #expect(shown(text, tagged: ["Noah", "June", "Priya"]) == ["Priya", "June", "Noah"])
        #expect(shown("Sam L. and Sam K. came", tagged: ["Sam K.", "Sam L."]) == ["Sam L.", "Sam K."])
    }
}
