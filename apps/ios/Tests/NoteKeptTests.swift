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
            friends: { [] }, defaults: defaults, clock: clock)
    }

    /// The page's note as the server has it, in one line of these words.
    private static func note(_ page: NotePageStore, _ words: String) -> String {
        #"{"id":"\#(page.id)","day":"\#(page.day)","version":"v1","lines":[{"id":"\#(page.lines[0].id)","text":"\#(words)","#
            + #""writtenOn":"\#(page.day)","tags":[],"unsure":[],"me":null,"dates":[],"known":null}]}"#
    }

    private static func saved(_ page: NotePageStore, _ words: String, crisis: Bool = false) -> FakeServer.Answer {
        .json(.ok, #"{"crisis":\#(crisis),"# + note(page, words).dropFirst())
    }

    /// An empty list, as it reads before the words here are sent.
    private static let none = FakeServer.Answer.json(.ok, #"{"notes":[],"more":false}"#)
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
        server.answers = [list, Self.changed, .json(.ok, there), saved, saved, list]
        let later = store(server)
        await later.sendUnsent()
        await later.load()
        #expect(written(server).count > 1, "Sent again by the app that opened")
        #expect(Set(written(server).map(\.id)) == [page.id])
        #expect(later.unsaved.isEmpty)
        #expect(defaults.data(forKey: "notes-ana") == nil)
    }

    // Break: a note typed with no signal dated the day it was sent, so its "tomorrow" is a day late; or a line added on a
    // later day, before the first is sent, dated a day or more early.
    @Test func wordsSentLaterKeepTheDayTheyWereTyped() async throws {
        let server = FakeServer([])
        let page = store(server).newPage()
        page.type("Nova has an interview tomorrow")
        let kept = try #require(KeptNotes(account: "ana", defaults: defaults).all[page.id])
        #expect(kept.writtenOn == [page.lines[0].id: NudgeDay.of(.now)])
        KeptNotes(account: "ana", defaults: defaults).keep(
            .init(
                note: kept.note, lines: kept.lines, unheard: kept.unheard, crisisLines: kept.crisisLines,
                writtenOn: [page.lines[0].id: "2026-12-20"]), id: page.id)
        let again = store(server).page(kept.note)
        again.type("Nova has an interview tomorrow\nSam comes tomorrow")
        let saved = Self.saved(page, "Nova has an interview tomorrow")
        server.answers = [saved, saved]
        await again.flush()
        let (first, then) = (try #require(server.bodies.first), try #require(server.bodies.last))
        #expect(written(server).count == 2)
        #expect(first.contains(#""writtenOn" : "2026-12-20""#) && !first.contains("Sam"))
        // Typed today, which the server knows.
        #expect(then.contains("Nova") && then.contains("Sam") && !then.contains("writtenOn"))
        #expect(!again.unsent)
    }

    // Break: a note left with no signal gone the next time the list is read, or once the app opens again, with nothing to
    // say so; or never sent.
    @Test(arguments: [false, true]) func wordsThatStillCantBeSavedShowInTheList(closed: Bool) async {
        let server = FakeServer([.offline, Self.none])
        let first = store(server)
        let page = first.newPage()
        page.type("Nova got the job")
        await first.left(page)
        let later = closed ? store(server) : first
        server.answers = closed ? [Self.none, .offline, Self.none] : [.offline, Self.none]
        await later.sendUnsent()
        await later.load()
        #expect(later.unsaved.map(\.id) == [page.id])
        guard case .loaded(let list) = later.state else { return #expect(Bool(false)) }
        #expect(list.notes.map { $0.lines.map(\.text) } == [["Nova got the job"]])
        let again = later.page(list.notes[0])
        #expect(again.text == "Nova got the job")
        server.answers = [.offline, Self.none, Self.saved(page, "Nova got the job")]
        await later.left(again)
        await later.sendUnsent()
        #expect(later.unsaved.isEmpty)
    }

    // Break: the list waiting for words still being sent when the app opens, so on a slow signal Notes only spins.
    @Test func theListShowsWhileKeptWordsAreSent() async {
        let server = FakeServer([])
        let page = store(server).newPage()
        page.type("Nova got the job")
        let slow = FakeServer.Held(Self.saved(page, "Nova got the job"))
        server.answers = [Self.none, .held(slow)]
        let later = store(server)
        let sending = Task { await later.sendUnsent() }
        await slow.sent()
        if case .loaded(let list) = later.state {
            #expect(list.notes.map(\.id) == [page.id])
        } else {
            #expect(Bool(false))
        }
        slow.release()
        await sending.value
        #expect(later.unsaved.isEmpty)
    }

    // Break: signing out throwing away a note that could still be saved.
    @Test func signingOutSavesTheWordsFirst() async {
        let server = FakeServer([.offline, Self.none])
        let notes = store(server)
        let page = notes.newPage()
        page.type("Nova got the job")
        await notes.left(page)
        server.answers = [Self.saved(page, "Nova got the job")]
        #expect(await notes.sendBeforeSignOut() == nil)
        #expect(written(server).count == 2)
        #expect(notes.unsaved.isEmpty)
        #expect(defaults.data(forKey: "notes-ana") == nil)
    }

    // Break: signing out with no signal losing notes without asking, or before you answer.
    @Test func signingOutAsksWhenNotesCantBeSaved() async {
        let server = FakeServer([.offline, Self.none])
        let notes = store(server)
        for words in ["Nova got the job", "Noah has a cold"] {
            let page = notes.newPage()
            page.type(words)
            server.answers = [.offline, Self.none]
            await notes.left(page)
        }
        server.answers = [.offline, .offline]
        #expect(await notes.sendBeforeSignOut() == .unsaved(2))
        #expect(defaults.data(forKey: "notes-ana") != nil)
        #expect(SignOut.question(1) == "1 note isn't saved yet. Sign out anyway?")
        #expect(SignOut.question(2) == "2 notes aren't saved yet. Sign out anyway?")
    }

    // Break: signing out on a signal that never answers waiting a minute before it asks.
    @Test func signingOutAsksWithinFiveSeconds() async {
        let server = FakeServer([.offline, Self.none])
        let notes = store(server)
        let page = notes.newPage()
        page.type("Nova got the job")
        await notes.left(page)
        let slow = FakeServer.Held(.offline)
        server.answers = [.held(slow)]
        var first: SignOut.First?
        let asking = Task { first = await notes.sendBeforeSignOut() }
        await slow.sent()
        await clock.waitForSleepers(dueWithin: .seconds(5))
        #expect(first == nil)
        clock.advance(by: .seconds(5))
        #expect(await eventually { first == .unsaved(1) })
        slow.release()
        await asking.value
    }

    // Break: words still on their way as you sign out anyway sent again, now as the next person's.
    @Test func wordsLeftBehindAtSignOutAreNotSentAgain() async {
        let server = FakeServer([.offline, Self.none])
        let notes = store(server)
        for words in ["Nova got the job", "Noah has a cold"] {
            let page = notes.newPage()
            page.type(words)
            server.answers = [.offline, Self.none]
            await notes.left(page)
        }
        // The first waits for its answer, the second for its turn.
        let slow = FakeServer.Held(.offline)
        server.answers = [.held(slow)]
        let asking = Task { await notes.sendBeforeSignOut() }
        await slow.sent()
        await clock.waitForSleepers(dueWithin: .seconds(5))
        clock.advance(by: .seconds(5))
        #expect(await asking.value == .unsaved(2))
        let sent = written(server).count
        notes.forget()
        slow.release()
        try? await Task.sleep(for: .milliseconds(300))
        #expect(written(server).count == sent)
    }

    // Break: words sent as you sign out needing the crisis screen, and it showing under Settings, or not at all.
    @Test func signingOutShowsTheCrisisScreenFirst() async {
        let server = FakeServer([.offline, Self.none])
        let notes = store(server)
        let page = notes.newPage()
        page.type("I want to die")
        await notes.left(page)
        server.answers = [Self.saved(page, "I want to die", crisis: true)]
        #expect(await notes.sendBeforeSignOut() == .crisis)
        #expect(!notes.crisisShown)
        #expect(await notes.sendBeforeSignOut() == nil)
    }

    // Break: a note left with no signal sent after its account was deleted.
    @Test func forgottenWordsAreNeverSent() async {
        let server = FakeServer([.offline, Self.none])
        let notes = store(server)
        let page = notes.newPage()
        page.type("Nova got the job")
        await notes.left(page)
        notes.forget()
        await notes.sendUnsent()
        #expect(written(server).count == 1)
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
            Self.none, Self.changed, .json(.ok, Self.note(page, "I want to die")),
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
        server.answers = [Self.none, Self.saved(page, "I want to die today", crisis: true)]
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
        #expect(!page.isSaved)
        slow.release()
        await saving.value
        await next.value
        #expect(page.text == "Nova got the job")
        #expect(page.isSaved)
        let puts = written(server)
        try #require(puts.count == 2)
        #expect(puts[0].id == puts[1].id)
        #expect(puts[1].over)
        #expect(server.bodies.last?.contains("Nova got the job") == true)
    }
}
