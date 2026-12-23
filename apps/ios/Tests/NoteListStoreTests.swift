import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Notes as one running list (spec 015): everyone's or one friend's, newest first, written from the box at the top.
@MainActor struct NoteListStoreTests {
    private let clock = ManualClock()

    private func store(_ server: FakeServer) -> NoteListStore {
        let config = appConfig(apiBaseURL: "https://api.example.com")
        return NoteListStore(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), clock: clock)
    }

    /// A note of one line, "Words of <id>", with its friends tagged.
    private static func note(_ id: String, day: String = "2026-12-21", about friends: [String] = []) -> String {
        let tags = friends.map { #"{"friendId":"\#($0)","state":"auto"}"# }.joined(separator: ",")
        return #"{"id":"\#(id)","day":"\#(day)","version":"v1","lines":[{"id":"line-\#(id)","text":"Words of \#(id)","#
            + #""writtenOn":"\#(day)","tags":[\#(tags)],"unsure":[],"me":null,"dates":[],"known":null}]}"#
    }

    private static func list(_ notes: [String], more: Bool = false) -> FakeServer.Answer {
        .json(.ok, #"{"notes":[\#(notes.joined(separator: ","))],"more":\#(more)}"#)
    }

    private static func saved(_ note: String, crisis: Bool = false) -> FakeServer.Answer {
        .json(.ok, #"{"crisis":\#(crisis),"# + note.dropFirst())
    }

    private func ids(_ store: NoteListStore) -> [String]? {
        guard case .loaded(let list) = store.state else { return nil }
        return list.notes.map(\.id)
    }

    private func sent(_ server: FakeServer) -> [String] { server.requests.map { "\($0.method) \($0.path ?? "")" } }

    /// The note ids PUT, in order: the app makes them.
    private func written(_ server: FakeServer) -> [String] {
        sent(server).filter { $0.hasPrefix("PUT ") }.map { String($0.split(separator: "/").last ?? "") }
    }

    // Break: a face's notes waiting on the server with a spinner though the list already has some, or the answer adding
    // to everyone's notes instead of replacing them.
    @Test func aFaceShowsWhatsHereAtOnceThenAllOfTheirNotes() async {
        let nova = FakeServer.Held(Self.list([Self.note("b", about: ["nova"]), Self.note("old", about: ["nova"])]))
        let server = FakeServer([
            Self.list([Self.note("a"), Self.note("b", about: ["nova"])], more: true), .held(nova),
        ])
        let notes = store(server)
        await notes.load()
        let picking = Task { await notes.pick("nova") }
        await nova.sent()
        #expect(ids(notes) == ["b"])
        nova.release()
        await picking.value
        #expect(ids(notes) == ["b", "old"])
        #expect(sent(server).last == "GET /v1/notes/list?friendId=nova")
        // Back to everyone, which failing to read again leaves as it was.
        await notes.pick(nil)
        #expect(ids(notes) == ["a", "b"])
    }

    // Break: older notes scrolled to dropped each time the tab shows, so the list jumps back to its first page.
    @Test func readingAgainKeepsTheOlderNotesHere() async {
        let server = FakeServer([
            Self.list([Self.note("b"), Self.note("a")], more: true), Self.list([Self.note("old")]),
            Self.list([Self.note("new"), Self.note("b"), Self.note("a")], more: true),
        ])
        let notes = store(server)
        await notes.load()
        await notes.loadMore()
        #expect(sent(server).last == "GET /v1/notes/list?before=a")
        await notes.load()
        #expect(ids(notes) == ["new", "b", "a", "old"])
    }

    // Break: a failed read of older notes leaving the spinner at the end for good; or, once the last note was deleted
    // on another phone, Try again asking for what's after it for good.
    @Test func theEndOfTheListCanAlwaysBeReadAgain() async {
        let server = FakeServer([Self.list([Self.note("b"), Self.note("a")], more: true), .offline])
        let notes = store(server)
        await notes.load()
        await notes.loadMore()
        #expect(notes.moreFailed)
        server.then(.json(.notFound, #"{"error":"not_found"}"#))
        server.then(.offline)
        await notes.loadMore()
        #expect(notes.moreFailed)
        server.then(.json(.notFound, #"{"error":"not_found"}"#))
        server.then(Self.list([Self.note("b")], more: false))
        await notes.loadMore()
        #expect(!notes.moreFailed)
        #expect(ids(notes) == ["b"])
    }

    // Break: a note just written missing until the next read, or taken away again by a read sent before it was saved.
    @Test func aNewNoteGoesOnTopAndStays() async {
        let before = FakeServer.Held(Self.list([Self.note("a")]))
        let server = FakeServer([Self.list([Self.note("a")]), .held(before)])
        let notes = store(server)
        await notes.load()
        let reading = Task { await notes.load() }
        await before.sent()
        server.then(Self.saved(Self.note("mine")))
        #expect(await notes.write("Words of mine"))
        before.release()
        await reading.value
        #expect(ids(notes) == ["mine", "a"])
    }

    // Break: Save tapped again after its answer was lost writing the note twice, or failing for good because the note
    // is there already.
    @Test func savingAgainNeverWritesTheNoteTwice() async throws {
        let server = FakeServer([Self.list([]), .offline])
        let notes = store(server)
        await notes.load()
        #expect(await notes.write("Nova got the job") == false)
        #expect(notes.message?.kind == .couldntSave)
        server.then(.json(.conflict, #"{"error":"changed"}"#))
        server.then(.json(.ok, Self.note("mine")))
        server.then(Self.saved(Self.note("mine")))
        #expect(await notes.write("Nova got the job"))
        #expect(notes.message == nil)
        #expect(Set(written(server)).count == 1)
        #expect(server.bodies.last?.contains(#""version" : "v1""#) == true)
        // The next note is a new one.
        server.then(Self.saved(Self.note("next")))
        #expect(await notes.write("Another"))
        #expect(Set(written(server)).count == 2)
    }

    // Break: a save whose answer was lost, then the box cleared and other words saved over that first note.
    @Test func wordsClearedAfterAFailedSaveStartANewNote() async {
        let server = FakeServer([Self.list([]), .offline])
        let notes = store(server)
        await notes.load()
        notes.text = "Nova got the job"
        await notes.save()
        notes.text = ""
        notes.text = "Leo is moving"
        server.then(Self.saved(Self.note("next")))
        await notes.save()
        #expect(notes.saves == 1)
        #expect(Set(written(server)).count == 2)
    }

    // Break: "Got the job!" written with Nova's face picked saved about nobody, so it leaves Nova's list at once.
    @Test func aNoteWrittenUnderAFaceIsAboutThem() async {
        let server = FakeServer([
            Self.list([]), Self.list([]), Self.saved(Self.note("mine")),
            .json(.ok, Self.note("mine", about: ["nova"])),
        ])
        let notes = store(server)
        await notes.load()
        await notes.pick("nova")
        #expect(await notes.write("Got the job!"))
        #expect(sent(server).last == "PATCH /v1/notes/lines/line-mine")
        #expect(server.bodies.last?.contains("nova") == true)
        #expect(ids(notes) == ["mine"])
        await notes.pick(nil)
        #expect(ids(notes) == ["mine"])
    }

    // Break: blank lines sent, which the server refuses, or paragraphs run into one line.
    @Test func eachParagraphIsALine() async {
        let server = FakeServer([Self.list([]), Self.saved(Self.note("mine"), crisis: true)])
        let notes = store(server)
        await notes.load()
        #expect(await notes.write("One\n\n  \nTwo\n"))
        #expect(server.bodies.last?.contains("One") == true)
        #expect(server.bodies.last?.components(separatedBy: #""text""#).count == 3)
        #expect(notes.crisisShown)
        #expect(await notes.write(" \n ") == false)
    }

    // Break: Nudge's own tags on a new note not showing until the app is opened again.
    @Test func aNewNoteIsReadAgainOnceNudgeHasReadIt() async {
        let server = FakeServer([
            Self.list([]), Self.saved(Self.note("mine")), Self.list([Self.note("mine", about: ["nova"])]),
        ])
        let notes = store(server)
        await notes.load()
        #expect(await notes.write("She got the job"))
        await clock.waitForSleepers()
        clock.advance(by: .seconds(5))
        #expect(
            await eventually {
                if case .loaded(let list) = notes.state { list.notes[0].isAbout("nova") } else { false }
            })
    }

    // Break: a note saved before the list was first read dropping that read, so the tab spins for good.
    @Test func aNoteWrittenBeforeTheListIsReadStillReadsIt() async {
        let first = FakeServer.Held(Self.list([Self.note("a")]))
        let server = FakeServer([.held(first)])
        let notes = store(server)
        let reading = Task { await notes.load() }
        await first.sent()
        server.answers += [Self.saved(Self.note("mine")), Self.list([Self.note("mine"), Self.note("a")])]
        #expect(await notes.write("Words of mine"))
        first.release()
        await reading.value
        #expect(ids(notes) == ["mine", "a"])
    }

    // Break: words typed for the next note while the last was on its way lost with it, or words that couldn't be saved
    // gone from the box.
    @Test func theBoxKeepsWhatIsntSaved() async {
        let slow = FakeServer.Held(Self.saved(Self.note("mine")))
        let server = FakeServer([Self.list([]), .offline])
        let notes = store(server)
        await notes.load()
        notes.text = "Nova got the job"
        await notes.save()
        #expect(notes.text == "Nova got the job")
        server.then(.held(slow))
        let saving = Task { await notes.save() }
        await slow.sent()
        notes.text += "\nLeo"
        slow.release()
        await saving.value
        #expect(notes.text.trimmingCharacters(in: .newlines) == "Leo")
        #expect(notes.saves == 1)
    }
}
