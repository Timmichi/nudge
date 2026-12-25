import Foundation
import NudgeUI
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
        #expect(
            line.ask(.pick("unsure:Sam", 1), offered: ["Sam": ["samOrtiz", "samKim"]])
                == .send(.init(who: .init(said: "Sam", answer: "samKim"))))
        // While the friends list loads, the menu shows only the friends it has: its first choice is Sam Kim.
        #expect(
            line.ask(.pick("unsure:Sam", 0), offered: ["Sam": ["samKim"]])
                == .send(.init(who: .init(said: "Sam", answer: "samKim"))))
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

    // Break: "Not about Noah" on a whole note leaving him on its other lines, so his chip stays; a date shown once but
    // written twice changed in one place only; or a friend added to every line though some name someone else.
    @Test func aNotesChipsChangeEveryLineTheyreAbout() {
        func line(_ id: String, _ friend: String?, _ days: [String]) -> NotePage.Line {
            NotePage.Line(
                id: id, text: id, writtenOn: "2026-12-21",
                tags: friend.map { [.init(friendId: $0, state: "auto")] } ?? [],
                unsure: [], me: nil,
                dates: days.enumerated().map { .init(place: $0 + 1, on: $1, until: nil, span: "day", sure: true) })
        }
        func asked(_ action: NoteLineAction, _ lines: [NotePage.Line]) -> [String] {
            // The two chips as the page shows them: Dec 28 (on two lines), then Jan 2.
            let dates = [lines[0].dates[0].shown, lines[2].dates[0].shown]
            return NotePage.Line.ask(action, of: lines, dates: dates).map { "\($0.line) \($0.ask)" }
        }
        let lines = [
            line("a", "noah", ["2026-12-28"]), line("b", nil, []), line("c", "noah", ["2027-01-02", "2026-12-28"]),
        ]
        let gone = NotePage.Line.Ask.send(.init(tags: .init(remove: ["noah"])))
        #expect(asked(.remove("noah"), lines) == ["a \(gone)", "c \(gone)"])
        #expect(
            asked(.pickDate(0), lines)
                == ["a \(NotePage.Line.Ask.pickDay(place: 1))", "c \(NotePage.Line.Ask.pickDay(place: 2))"])
        #expect(NotePage.Line.toTag(lines) == ["b"])
        // Every line names someone: the first takes the new friend.
        #expect(NotePage.Line.toTag([lines[0], lines[2]]) == ["a"])
    }

    // Break: a chip for a day the line says twice changing only one of them, so it comes straight back; or a save that
    // numbered the dates anew making No date take the other one off.
    @Test func aDatesChipIsEveryDateThatReadsTheSame() {
        func line(_ days: [String]) -> NotePage.Line {
            NotePage.Line(
                id: "a", text: "", writtenOn: "2026-12-21", tags: [], unsure: [], me: nil,
                dates: days.enumerated().map { .init(place: $0 + 1, on: $1, until: nil, span: "day", sure: true) })
        }
        let shown = ["Fri, Dec 25", "Wed, Dec 30"]
        let gone = { NotePage.Line.Ask.send(.init(date: .init(place: $0, to: .remove))) }
        #expect(
            line(["2026-12-25", "2026-12-25"]).asks(.noDate(0), offered: [:], shown: shown) == [gone(1), gone(2)])
        #expect(line(["2026-12-30", "2026-12-25"]).asks(.noDate(0), offered: [:], shown: shown) == [gone(2)])
    }

    // Break: the change never reaching the server, the date sent in a shape the server refuses (the generated client
    // can't send null, so No date is "remove"), or the page's tags left as they were after the answer.
    @Test func aChangeIsSentAndTheAnswerShows() async throws {
        let page =
            #"{"id":"n","title":null,"day":"2026-12-21","version":"v1","lines":[{"id":"a","text":"Noah"#
            + #" moves on the 9th","writtenOn":"2026-12-21","tags":TAGS,"unsure":[],"me":null,"dates":[],"known":null}]}"#
        let server = FakeServer([
            .json(.ok, page.replacingOccurrences(of: "TAGS", with: "[]")),
            .json(.ok, page.replacingOccurrences(of: "TAGS", with: #"[{"friendId":"noah","state":"you"}]"#)),
        ])
        let store = NotePageStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }), note: Note(id: "n", day: "2026-12-21", version: "v1", lines: []),
            clock: ManualClock())
        await store.load()
        await store.change([.init(line: "a", change: .init(date: .init(place: 2, to: .remove)))])
        #expect(server.requests[1].method == .patch)
        #expect(server.requests[1].path == "/v1/notes/lines/a")
        let date =
            try JSONSerialization.jsonObject(with: Data(server.bodies[1].utf8)) as? [String: [String: AnyHashable]]
        #expect(date == ["date": ["place": 2, "to": "remove"]])
        #expect(store.page.lines.first?.tags.map(\.friendId) == ["noah"])
        // Another day goes as { on }, through the generated client's body.
        let moved = try NoteLineChange(date: .init(place: 1, to: .on("2027-01-09"))).body
        let sent =
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(moved)) as? [String: [String: AnyHashable]]
        #expect(sent?["date"]?["to"] == AnyHashable(["on": "2027-01-09"]))
    }

    private static func page(tags: String = "[]") -> String {
        #"{"id":"n","title":null,"day":"2026-12-21","version":"v1","lines":[{"id":"a","text":"Noah"#
            + #" moves on the 9th","writtenOn":"2026-12-21","tags":\#(tags),"unsure":[],"me":null,"dates":[],"#
            + #""known":null}]}"#
    }

    private static func store(_ server: FakeServer) -> NotePageStore {
        NotePageStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }), note: Note(id: "n", day: "2026-12-21", version: "v1", lines: []),
            clock: ManualClock())
    }

    private static let noah = NotePageStore.LineChange(line: "a", change: .init(tags: .init(add: ["noah"])))

    // Break: a change from a menu clearing the toast of a typing save that failed (the words would look saved), or a
    // failed change hiding "This note is in Recently deleted" and its Restore. Spec item 9.
    @Test func aChangeLeavesOtherProblemsShowing() async throws {
        let server = FakeServer([.json(.ok, Self.page())])
        let notes = Self.store(server)
        await notes.load()
        notes.type("Noah moves on the 9th, to Denver")
        await notes.flush()
        server.answers += [.offline, .json(.ok, Self.page())]
        await notes.change([Self.noah])
        #expect(notes.problem == .couldntSave)

        server.answers += [.json(.conflict, #"{"error":"in_recently_deleted"}"#)]
        await notes.flush()
        server.answers += [.json(.conflict, #"{"error":"in_recently_deleted"}"#), .offline]
        await notes.change([Self.noah])
        #expect(notes.problem == .inRecentlyDeleted)
    }

    // Break: Try again sending a change that failed before a later typing save failed, instead of the page.
    @Test func tryAgainSendsWhatFailedLast() async throws {
        let server = FakeServer([.json(.ok, Self.page()), .offline])
        let notes = Self.store(server)
        await notes.load()
        await notes.change([Self.noah])
        notes.type("Noah moves on the 9th, to Denver")
        await notes.flush()
        #expect(notes.problem == .couldntSave)
        server.then(.json(.ok, Self.page()))
        await notes.tryAgain()
        #expect(server.requests.last?.method == .put)
        #expect(server.requests.filter { $0.method == .patch }.count == 1)
    }

    // Break: a typing save that works clearing "Couldn't save your change · Try again", so the change that didn't get
    // through is lost without a word.
    @Test func aTypingSaveKeepsAFailedChangeShowing() async throws {
        let server = FakeServer([.json(.ok, Self.page()), .offline])
        let notes = Self.store(server)
        await notes.load()
        await notes.change([Self.noah])
        #expect(notes.problem == .couldntChange([Self.noah]))
        notes.type("Noah moves on the 9th, to Denver")
        // A save's answer also says whether the lines had crisis words.
        server.then(.json(.ok, Self.page().replacingOccurrences(of: "}]}", with: #"}],"crisis":false}"#)))
        await notes.flush()
        #expect(server.requests.last?.method == .put)
        #expect(notes.page.version == "v1")
        #expect(notes.problem == .couldntChange([Self.noah]))
    }

    // Break: a read of the page sent before a change landing after the change's answer, so the tag just added goes
    // away until the next read.
    @Test func aSlowReadNeverLandsOverAChange() async throws {
        let slow = FakeServer.Held(.json(.ok, Self.page()))
        let server = FakeServer([
            .json(.ok, Self.page()), .held(slow), .json(.ok, Self.page(tags: #"[{"friendId":"noah","state":"you"}]"#)),
        ])
        let notes = Self.store(server)
        await notes.load()
        let reading = Task { await notes.load() }
        await slow.sent()
        await notes.change([Self.noah])
        slow.release()
        await reading.value
        #expect(notes.page.lines.first?.tags.map(\.friendId) == ["noah"])
    }

    // Break: Try again tapped twice sending the change twice, so the second (a "Who?" already answered) fails after the
    // first worked and the toast comes back.
    @Test func tryAgainTappedTwiceSendsOnce() async throws {
        let server = FakeServer([.json(.ok, Self.page()), .offline])
        let notes = Self.store(server)
        await notes.load()
        await notes.change([Self.noah])
        let slow = FakeServer.Held(.json(.ok, Self.page()))
        server.answers += [.held(slow), .json(.ok, Self.page())]
        let first = Task { await notes.tryAgain() }
        await slow.sent()
        let second = Task { await notes.tryAgain() }
        for _ in 0..<20 { try? await Task.sleep(for: .milliseconds(1)) }
        slow.release()
        await first.value
        await second.value
        #expect(server.requests.filter { $0.method == .patch }.count == 2)
    }

    // Break: leaving the page right after a menu tap letting the page go before the change answers, so a change that
    // fails says nothing on the Notes list.
    @Test func leavingWaitsForAChange() async throws {
        let slow = FakeServer.Held(.offline)
        let server = FakeServer([.json(.ok, Self.page()), .held(slow), .json(.ok, #"{"notes":[],"more":false}"#)])
        let notes = Self.store(server)
        let list = NoteListStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }), account: "ana", friends: { [] })
        await notes.load()
        let tap = Task { await notes.change([Self.noah]) }
        await slow.sent()
        let leaving = Task { await list.left(notes) }
        for _ in 0..<20 { try? await Task.sleep(for: .milliseconds(1)) }
        slow.release()
        await tap.value
        await leaving.value
        #expect(list.unsaved.map(\.day) == ["2026-12-21"])
    }

    // Break: two quick taps sent at once, so the first answer, landing last, shows the tags from before the second.
    @Test func quickChangesShowTheLastAnswer() async throws {
        let first = FakeServer.Held(.json(.ok, Self.page(tags: #"[{"friendId":"noah","state":"you"}]"#)))
        let server = FakeServer([
            .json(.ok, Self.page()), .held(first),
            .json(.ok, Self.page(tags: #"[{"friendId":"noah","state":"you"},{"friendId":"sam","state":"you"}]"#)),
        ])
        let notes = Self.store(server)
        await notes.load()
        let one = Task { await notes.change([Self.noah]) }
        await first.sent()
        let two = Task { await notes.change([.init(line: "a", change: .init(tags: .init(add: ["sam"])))]) }
        // Long enough for the second tap to be sent, if it doesn't wait.
        for _ in 0..<100 where server.requests.count < 3 { try? await Task.sleep(for: .milliseconds(1)) }
        first.release()
        await one.value
        await two.value
        #expect(notes.page.lines.first?.tags.map(\.friendId) == ["noah", "sam"])
    }
}
