import Foundation
import HTTPTypes
import OpenAPIRuntime
import Synchronization
import os

/// What the server last answered for each page, kept on this phone so Nudge opens with no connection
/// (specs/020-offline, "Opening"). It saves the answers as they pass; a page reads them back with the same call, inside
/// `$reading.withValue(true)`. It holds friends' names and notes: never log them.
final class SavedCopy: ClientMiddleware {
    /// Calls made in here are answered from the phone, never the server. With nothing saved they fail as with no
    /// connection.
    @TaskLocal static var reading = false

    /// Today, Coming up, Friends, Notes, and what a friend's page and a note's page read.
    private static let kept: Set<String> = [
        Operations.getToday.id, Operations.getComingUp.id, Operations.listFriends.id, Operations.listNotesByNote.id,
        Operations.getOneNote.id, Operations.getFriendNotes.id, Operations.getFriendHistory.id,
    ]
    private static let log = Logger(subsystem: "so.trynudge.app", category: "saved-copy")

    private let folder: URL
    /// Whose answers are saved; nil while signed out. Held while a file is written, so none lands after `forget()`.
    private let account = Mutex<UUID?>(nil)

    init(folder: URL = .applicationSupportDirectory.appending(path: "SavedCopy")) { self.folder = folder }

    /// Signed in: answers are saved for this account, and only its own are given back.
    func open(for user: UUID) { account.withLock { $0 = user } }

    /// Signed out, the account deleted, or the sign-in ended by itself: every copy goes.
    func forget() {
        account.withLock {
            $0 = nil
            do {
                try FileManager.default.removeItem(at: folder)
            } catch CocoaError.fileNoSuchFile {
                // Nothing was saved.
            } catch {
                Self.log.error("Couldn't remove the saved copies: \((error as NSError).code, privacy: .public)")
            }
        }
    }

    func intercept(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        // Before the call: an answer that comes after someone else signed in isn't theirs.
        let asker = account.withLock { $0 }
        if Self.reading {
            guard request.method == .get, let asker, let path = request.path,
                let data = try? Data(contentsOf: file(path, for: asker))
            else { throw URLError(.notConnectedToInternet) }
            return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(data))
        }
        let (response, answer) = try await next(request, body, baseURL)
        guard let asker, let path = request.path else { return (response, answer) }
        if request.method == .delete, response.status.kind == .successful,
            let id = path.split(separator: "/").last.map(String.init), UUID(uuidString: id) != nil
        {
            forget(id, for: asker)
        }
        // Older pages of a list aren't kept: only what a page opens with.
        guard Self.kept.contains(operationID), response.status == .ok, let answer,
            !path.contains("before="), !path.contains("after=")
        else { return (response, answer) }
        let data = try await Data(collecting: answer, upTo: .max)
        save(data, path: path, for: asker)
        return (response, HTTPBody(data))
    }

    private func save(_ data: Data, path: String, for asker: UUID) {
        account.withLock {
            guard $0 == asker else { return }
            do {
                let file = file(path, for: asker)
                try FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                var backups = URLResourceValues()
                backups.isExcludedFromBackup = true
                var folder = folder
                try folder.setResourceValues(backups)
                try data.write(to: file, options: [.atomic, .completeFileProtection])
            } catch {
                Self.log.error("Couldn't save a copy: \((error as NSError).code, privacy: .public)")
            }
        }
    }

    /// A friend or note you deleted: the copies of its own pages go.
    private func forget(_ id: String, for asker: UUID) {
        account.withLock { _ in
            let files = try? FileManager.default.contentsOfDirectory(
                at: folder.appending(path: asker.uuidString), includingPropertiesForKeys: nil)
            for file in files ?? [] where file.lastPathComponent.contains(id) {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    /// Ids keep their dashes, so a deleted one is found in the names.
    private static let plain = CharacterSet.alphanumerics.union(["-"])

    /// "/v1/notes/list?friendId=…" as one file name.
    private func file(_ path: String, for user: UUID) -> URL {
        folder.appending(path: user.uuidString)
            .appending(component: path.addingPercentEncoding(withAllowedCharacters: Self.plain) ?? "")
    }
}
