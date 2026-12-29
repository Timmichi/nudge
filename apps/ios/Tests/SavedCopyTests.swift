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

    // Break: a deleted note's words staying on the phone in the copy of its page.
    @Test func deletingANoteRemovesItsCopy() async throws {
        let copy = SavedCopy.temporary(folder)
        copy.open(for: me)
        let id = UUID().uuidString.lowercased()
        let page = #"{"id":"\#(id)","day":"2026-12-28","version":"1","lines":[],"readAt":null}"#
        let api = online(copy, FakeServer([.json(.ok, page), .json(.noContent, "")]))
        _ = try await api.getOneNote(path: .init(id: id)).ok
        _ = try await SavedCopy.$reading.withValue(true) { try await api.getOneNote(path: .init(id: id)).ok }
        _ = try await api.deleteOneNote(path: .init(id: id))
        await #expect(throws: (any Error).self) {
            try await SavedCopy.$reading.withValue(true) { try await api.getOneNote(path: .init(id: id)).ok }
        }
    }

    // Break: the copy going into iCloud backups.
    @Test func staysOutOfBackups() async throws {
        let copy = SavedCopy.temporary(folder)
        copy.open(for: me)
        _ = try await online(copy, StubTransport(json: Self.notes("all"))).listNotesByNote().ok
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }
}
