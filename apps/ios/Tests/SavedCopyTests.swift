import Foundation
import OpenAPIRuntime
import Testing

@testable import Nudge

extension SavedCopy {
    /// One of its own for a test, away from the app's.
    static func temporary(_ folder: URL = .temporaryDirectory.appending(path: UUID().uuidString)) -> SavedCopy {
        SavedCopy(folder: folder)
    }
}

/// The copy of each page kept on the phone (specs/020-offline, "Opening").
struct SavedCopyTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private let me = UUID()

    private func online(_ copy: SavedCopy, _ transport: any ClientTransport) -> Client {
        APIClient.make(config: config, transport: transport, copy: copy, accessToken: { realToken })
    }

    /// The ids of the saved notes, all or one friend's. The server would answer "server", so a read that reached it shows.
    private func savedNotes(_ copy: SavedCopy, about friend: String? = nil) async throws -> [String] {
        let api = online(copy, StubTransport(json: Self.notes("server")))
        return try await SavedCopy.$reading.withValue(true) {
            try await api.listNotesByNote(query: .init(friendId: friend)).ok.body.json.notes.map(\.id)
        }
    }

    private static func notes(_ id: String, more: Bool = false) -> String {
        #"{"notes":[{"id":"\#(id)","day":"2026-12-28","version":"1","lines":[]}],"more":\#(more)}"#
    }

    // Break: a copy that's gone after Nudge closes, another account opening on it, or one friend's page showing another's.
    @Test func givesBackEachPagesLastAnswerToItsOwnAccountAfterARestart() async throws {
        let copy = SavedCopy.temporary(folder)
        copy.open(for: me)
        _ = try await online(copy, StubTransport(json: Self.notes("old"))).listNotesByNote().ok
        _ = try await online(copy, StubTransport(json: Self.notes("all"))).listNotesByNote().ok
        _ = try await online(copy, StubTransport(json: Self.notes("leos")))
            .listNotesByNote(query: .init(friendId: "leo")).ok

        let restarted = SavedCopy.temporary(folder)
        restarted.open(for: me)
        #expect(try await savedNotes(restarted) == ["all"])
        #expect(try await savedNotes(restarted, about: "leo") == ["leos"])
        await #expect(throws: (any Error).self) { try await savedNotes(restarted, about: "sam") }

        restarted.open(for: UUID())
        await #expect(throws: (any Error).self) { try await savedNotes(restarted) }
    }

    // Break: a server error or a lost connection wiping out the last good copy.
    @Test func aFailedReadLeavesTheCopy() async throws {
        let copy = SavedCopy.temporary(folder)
        copy.open(for: me)
        _ = try await online(copy, StubTransport(json: Self.notes("good"))).listNotesByNote().ok
        _ = try? await online(copy, StubTransport(status: .internalServerError, json: "{}")).listNotesByNote()
        _ = try? await online(copy, FakeServer([.offline])).listNotesByNote()
        #expect(try await savedNotes(copy) == ["good"])
    }

    // Break: an answer still on its way at sign-out putting names back on the phone, for the next account to read.
    @Test func anAnswerThatComesAfterSigningOutIsNotSaved() async throws {
        let copy = SavedCopy.temporary(folder)
        copy.open(for: me)
        let held = FakeServer.Held(.json(.ok, Self.notes("late")))
        let client = online(copy, FakeServer([.held(held)]))
        let reading = Task { try await client.listNotesByNote().ok }
        await held.sent()
        copy.forget()
        copy.open(for: UUID())
        held.release()
        _ = try await reading.value
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    private static func page(_ id: String, version: String = "1") -> String {
        #"{"id":"\#(id)","day":"2026-12-28","version":"\#(version)","lines":[],"readAt":null,"crisis":false}"#
    }

    private func savedVersion(_ copy: SavedCopy, of id: String) async throws -> String? {
        try await SavedCopy.$reading.withValue(true) {
            try await online(copy, FakeServer([])).getOneNote(path: .init(id: id)).ok.body.json.version
        }
    }

    // Break: a deleted note's words staying on the phone, in the copy of its page or of a list it was on.
    @Test func deletingANoteRemovesEveryCopyThatHasIt() async throws {
        let copy = SavedCopy.temporary(folder)
        copy.open(for: me)
        let id = UUID().uuidString.lowercased()
        let api = online(
            copy,
            FakeServer([
                .json(.ok, Self.page(id)), .json(.ok, Self.notes(id)), .json(.ok, Self.notes("another")),
                .json(.noContent, ""),
            ]))
        _ = try await api.getOneNote(path: .init(id: id)).ok
        _ = try await api.listNotesByNote(query: .init(friendId: "leo")).ok
        _ = try await api.listNotesByNote().ok
        #expect(try await savedVersion(copy, of: id) == "1")
        _ = try await api.deleteOneNote(path: .init(id: id))
        await #expect(throws: (any Error).self) { try await savedVersion(copy, of: id) }
        await #expect(throws: (any Error).self) { try await savedNotes(copy, about: "leo") }
        #expect(try await savedNotes(copy) == ["another"])
    }

    // Break: a note deleted on another phone opening here offline, after the server said it's gone.
    @Test func aNoteTheServerNoLongerHasLosesItsCopy() async throws {
        let copy = SavedCopy.temporary(folder)
        copy.open(for: me)
        let api = online(copy, FakeServer([.json(.ok, Self.page("n1")), .json(.notFound, "{}")]))
        _ = try await api.getOneNote(path: .init(id: "n1")).ok
        _ = try? await api.getOneNote(path: .init(id: "n1"))
        await #expect(throws: (any Error).self) { try await savedVersion(copy, of: "n1") }
    }

    // Break: a note you just wrote opening offline without your last words.
    @Test func savingANoteUpdatesItsCopy() async throws {
        let copy = SavedCopy.temporary(folder)
        copy.open(for: me)
        let api = online(
            copy, FakeServer([.json(.ok, Self.page("n1")), .json(.ok, Self.page("n1", version: "2"))]))
        _ = try await api.getOneNote(path: .init(id: "n1")).ok
        _ = try await api.saveOneNote(path: .init(id: "n1"), body: .json(.init(version: "1", lines: []))).ok
        #expect(try await savedVersion(copy, of: "n1") == "2")
    }

    // Break: a slow first answer landing after a newer one and showing, offline, a bubble you've already done.
    @Test func anOlderAnswerThatComesLateDoesntReplaceANewerOne() async throws {
        let copy = SavedCopy.temporary(folder)
        copy.open(for: me)
        let slow = FakeServer.Held(.json(.ok, Self.notes("older")))
        let api = online(copy, FakeServer([.held(slow), .json(.ok, Self.notes("newer"))]))
        let first = Task { try await api.listNotesByNote().ok }
        await slow.sent()
        _ = try await api.listNotesByNote().ok
        slow.release()
        _ = try await first.value
        #expect(try await savedNotes(copy) == ["newer"])
    }

    // Break: the copy going into iCloud backups.
    @Test func staysOutOfBackups() async throws {
        let copy = SavedCopy.temporary(folder)
        copy.open(for: me)
        _ = try await online(copy, StubTransport(json: Self.notes("all"))).listNotesByNote().ok
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }
}
