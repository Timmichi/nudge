import Foundation
import Testing

@testable import Nudge

/// A line's menus (spec 015, "What you can do" 2 and 3; plan.md "Routes", PATCH /v1/notes/lines/:id): what each tap
/// sends.
@MainActor struct NoteLineChangeTests {
    private static func line(dates places: [Int] = [], unsure: [NotePage.Line.Unsure] = []) -> NotePage.Line {
        NotePage.Line(
            id: "a", text: "Noah has an interview next week, then moves sometime next month", writtenOn: "2026-12-21",
            tags: [.init(friendId: "noah", state: "auto")], unsure: unsure, me: nil,
            dates: places.map { .init(place: $0, on: "2026-12-28", until: nil, span: "week", sure: false) })
    }

    // Break: sending the chip's place as shown (0 or 1) plus one, so with the first date removed That's right on the
    // one chip left changes place 1, which is gone (the server answers 400). The API counts places 1 and 2.
    @Test func dateChipsSendTheirPlaceInTheLine() {
        #expect(Self.line(dates: [2]).ask(.confirmDate(0)) == .send(.init(date: .init(place: 2, to: .confirm))))
        #expect(Self.line(dates: [1, 2]).ask(.noDate(1)) == .send(.init(date: .init(place: 2, to: .remove))))
        #expect(Self.line(dates: [1, 2]).ask(.pickDate(0)) == .pickDay(place: 1))
        #expect(Self.line(dates: [2]).ask(.noDate(1)) == nil)
    }

    // Break: a tag's menu sending the wrong field: "Not about Noah" as a "Who?" answer, Me's removal as a tag, or a
    // "Sam?" pick answering with the wrong friend. Spec item 2 and plan "Routes" (`who`, `me`, `tags`).
    @Test func tagMenusSendWhatTheySay() {
        let sam = NotePage.Line.Unsure(said: "Sam", friendIds: ["samOrtiz", "samKim"])
        let line = Self.line(unsure: [sam])
        #expect(line.ask(.remove("noah")) == .send(.init(tags: .init(remove: ["noah"]))))
        #expect(line.ask(.remove("me")) == .send(.init(me: "removed")))
        #expect(line.ask(.remove("unsure:Sam")) == .send(.init(who: .init(said: "Sam", answer: "not_a_friend"))))
        #expect(line.ask(.pick("unsure:Sam", 1)) == .send(.init(who: .init(said: "Sam", answer: "samKim"))))
        #expect(line.ask(.change("noah")) == .pickWho(replacing: "noah"))
        #expect(line.ask(.add) == .pickWho(replacing: nil))
    }

    // Break: Change who it's about adding the new friend but keeping the old, Someone else… on a "Who?" tagging the
    // friend without answering it (it would stay dotted), or the add spot's Me sent as a friend.
    @Test func thePickInTheFriendTray() {
        let line = Self.line(unsure: [.init(said: "she", friendIds: ["priya", "maya"])])
        #expect(line.picked("priya", replacing: "noah") == .init(tags: .init(add: ["priya"], remove: ["noah"])))
        #expect(line.picked("june", replacing: "unsure:she") == .init(who: .init(said: "she", answer: "june")))
        #expect(line.picked("me", replacing: nil) == .init(me: "you"))
        #expect(line.picked("noah", replacing: "noah") == nil)
    }

    // Break: the change never reaching the server, the date sent in a shape the server refuses (the generated client
    // can't send null, so No date is "remove"), or the page's tags left as they were after the answer.
    @Test func aChangeIsSentAndTheAnswerShows() async throws {
        let page =
            #"{"day":"2026-12-21","title":"Monday, Dec 21","version":"v1","lines":[{"id":"a","text":"Noah"#
            + #" moves on the 9th","writtenOn":"2026-12-21","tags":TAGS,"unsure":[],"me":null,"dates":[],"known":null}]}"#
        let server = FakeServer([
            .json(.ok, page.replacingOccurrences(of: "TAGS", with: "[]")),
            .json(.ok, page.replacingOccurrences(of: "TAGS", with: #"[{"friendId":"noah","state":"you"}]"#)),
        ])
        let store = NotePageStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }), day: "2026-12-21", clock: ManualClock())
        await store.load()
        await store.change("a", .init(date: .init(place: 2, to: .remove)))
        #expect(server.requests[1].method == .patch)
        #expect(server.requests[1].path == "/v1/notes/lines/a")
        let date =
            try JSONSerialization.jsonObject(with: Data(server.bodies[1].utf8)) as? [String: [String: AnyHashable]]
        #expect(date == ["date": ["place": 2, "to": "remove"]])
        #expect(store.page?.lines.first?.tags.map(\.friendId) == ["noah"])
        // Another day goes as { on }, through the generated client's body.
        let moved = try NoteLineChange(date: .init(place: 1, to: .on("2027-01-09"))).body
        let sent =
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(moved)) as? [String: [String: AnyHashable]]
        #expect(sent?["date"]?["to"] == AnyHashable(["on": "2027-01-09"]))
    }
}
