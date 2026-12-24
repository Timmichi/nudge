import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Words typed in a note (spec 015, "One running list"): never lost, whatever happens to the signal or the app, never
/// saved as a second note, and the crisis screen shows for them once.
@MainActor struct NoteKeptTests {
    private let clock = ManualClock()
    private let defaults = UserDefaults(suiteName: "note-kept-\(UUID().uuidString)")!

    /// The app as it opens: a new one reads what the last one kept.
    private func store(_ server: FakeServer, account: String = "ana") -> NoteListStore {
        let config = appConfig(apiBaseURL: "https://api.example.com")
        return NoteListStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), account: account,
            defaults: defaults, clock: clock)
    }

    /// The page's note as the server has it, in one line of these words.
    private static func note(_ page: NotePageStore, _ words: String) -> String {
        #"{"id":"\#(page.id)","day":"\#(page.day)","version":"v1","lines":[{"id":"\#(page.lines[0].id)","text":"\#(words)","#
            + #""writtenOn":"\#(page.day)","tags":[],"unsure":[],"me":null,"dates":[],"known":null}]}"#
    }

    private static func saved(_ page: NotePageStore, _ words: String, crisis: Bool = false) -> FakeServer.Answer {
        .json(.ok, #"{"crisis":\#(crisis),"# + note(page, words).dropFirst())
    }

    private static let changed = FakeServer.Answer.json(.conflict, #"{"error":"changed"}"#)

    /// The notes PUT, in order: the id the app made, and whether it says it started from the first version.
    private func written(_ server: FakeServer) -> [(id: String, over: Bool)] {
        zip(server.requests, server.bodies).filter { $0.0.method == .put }.map { request, body in
            (String(request.path?.split(separator: "/").last ?? ""), body.contains(#""version" : "v1""#))
        }
    }

    // Break: words not saved yet gone when iOS closes the app, the note saved twice after it, or another account on
    // this phone sending them as its own.
    @Test func theWordsAreStillThereAfterTheAppCloses() async {
        let server = FakeServer([.offline])
        let page = store(server).newPage()
        page.type("Nova got the job")
        await page.flush()
        await store(server, account: "ben").sendUnsent()
        #expect(server.requests.count == 1)
        // That save did get through: only its answer was lost.
        let there = Self.note(page, "Nova got the job")
        let list = FakeServer.Answer.json(.ok, #"{"notes":[\#(there)],"more":false}"#)
        let saved = Self.saved(page, "Nova got the job")
        server.answers = [Self.changed, .json(.ok, there), saved, saved, list]
        let later = store(server)
        await later.sendUnsent()
        await later.load()
        #expect(Set(written(server).map(\.id)) == [page.id])
        #expect(later.unsaved.isEmpty)
        #expect(defaults.data(forKey: "notes-ana") == nil)
    }

    // Break: a note that still can't be saved after the app opens again missing from the list, with nothing to say so.
    @Test func wordsThatStillCantBeSavedShowInTheList() async {
        let server = FakeServer([])
        let page = store(server).newPage()
        page.type("Nova got the job")
        let later = store(server)
        server.answers = [.offline, .json(.ok, #"{"notes":[],"more":false}"#)]
        await later.sendUnsent()
        await later.load()
        #expect(later.unsaved.map(\.id) == [page.id])
        guard case .loaded(let list) = later.state else { return #expect(Bool(false)) }
        #expect(list.notes.map { $0.lines.map(\.text) } == [["Nova got the job"]])
        #expect(later.page(list.notes[0]).text == "Nova got the job")
    }

    // Break: signing out leaving someone's words on the phone, or a page still closing putting them back.
    @Test func signingOutLeavesNoWords() {
        let notes = store(FakeServer([]))
        let page = notes.newPage()
        page.type("Nova got the job")
        #expect(defaults.data(forKey: "notes-ana") != nil)
        notes.forget()
        page.type("Nova got the job today")
        #expect(defaults.data(forKey: "notes-ana") == nil)
    }

    // Break: a save that got through while its answer was lost, so after the app opens again nothing says its words
    // need the crisis screen.
    @Test func aLostAnswersCrisisScreenShowsWhenTheAppOpensAgain() async {
        let server = FakeServer([.offline])
        let page = store(server).newPage()
        page.type("I want to die")
        await page.flush()
        server.answers = [
            Self.changed, .json(.ok, Self.note(page, "I want to die")),
            Self.saved(page, "I want to die", crisis: true),
        ]
        let later = store(server)
        await later.sendUnsent()
        #expect(later.crisisShown)
    }

    // Break: the crisis screen, closed once for a line, showing again for it after the app opens again.
    @Test func theCrisisScreenShowsOnceForALine() async {
        let server = FakeServer([])
        let page = store(server).newPage()
        page.type("I want to die")
        server.then(Self.saved(page, "I want to die", crisis: true))
        await page.flush()
        #expect(page.crisisShown)
        page.type("I want to die today")
        let later = store(server)
        server.then(Self.saved(page, "I want to die today", crisis: true))
        await later.sendUnsent()
        #expect(later.unsaved.isEmpty)
        #expect(!later.crisisShown)
    }

    // Break: a word changed while a save was on its way making a second note nearly the same, or lost.
    @Test func aChangeWhileItSavesGoesToTheSameNote() async throws {
        let server = FakeServer([])
        let page = store(server).newPage()
        page.type("Nova got the jub")
        let slow = FakeServer.Held(Self.saved(page, "Nova got the jub"))
        server.then(.held(slow))
        let saving = Task { await page.flush() }
        await slow.sent()
        page.type("Nova got the job")
        server.then(Self.saved(page, "Nova got the job"))
        let next = Task { await page.flush() }
        try await Task.sleep(for: .milliseconds(50))
        #expect(page.unsent)
        slow.release()
        await saving.value
        await next.value
        #expect(page.text == "Nova got the job")
        #expect(!page.unsent)
        let puts = written(server)
        try #require(puts.count == 2)
        #expect(puts[0].id == puts[1].id)
        #expect(puts[1].over)
        #expect(server.bodies.last?.contains("Nova got the job") == true)
    }
}
