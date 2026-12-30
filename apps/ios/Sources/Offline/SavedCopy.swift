import Foundation
import HTTPTypes
import NudgeUI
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

    /// Today, Coming up, Friends, Notes, and what a friend's page and a note's page read; a saved note answers as reading
    /// it does. What repeats with a friend is on Coming up's.
    private static let kept: Set<String> = [
        Operations.getToday.id, Operations.getComingUp.id, Operations.listFriends.id, Operations.listNotesByNote.id,
        Operations.getOneNote.id, Operations.saveOneNote.id, Operations.getFriendNotes.id,
        Operations.getFriendHistory.id,
    ]
    private static let log = Logger(subsystem: "so.trynudge.app", category: "saved-copy")

    private struct State {
        /// Whose answers are saved; nil while signed out.
        var account: UUID?
        /// Calls are numbered as they start, so an older answer that comes late never replaces a newer one, and one
        /// asked for before a delete never brings back what was deleted.
        var started = 0
        var lastDelete = 0
        var saved: [String: Int] = [:]
    }

    private let folder: URL
    /// Held while a file is written, so none lands after `forget()`.
    private let state = Mutex(State())

    init(folder: URL = .applicationSupportDirectory.appending(path: "SavedCopy")) { self.folder = folder }

    /// Signed in: answers are saved for this account, and only its own are given back.
    func open(for user: UUID) { state.withLock { $0.account = user } }

    /// When the copy a tab opens with was saved; nil with none.
    func saved(_ tab: TabBar.Tab) -> Date? {
        guard let account = state.withLock({ $0.account }) else { return nil }
        let path =
            switch tab {
            case .today: "/v1/today"
            case .comingUp: "/v1/coming-up"
            case .friends: "/v1/friends"
            case .notes: "/v1/notes/list"
            }
        let file = file(path, for: account).path(percentEncoded: false)
        return try? FileManager.default.attributesOfItem(atPath: file)[.modificationDate] as? Date
    }

    /// Signed out, the account deleted, or the sign-in ended by itself: every copy goes.
    func forget() {
        state.withLock {
            $0.account = nil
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
        let (asker, number) = state.withLock {
            $0.started += 1
            return ($0.account, $0.started)
        }
        if Self.reading {
            guard request.method == .get, let asker, let path = request.path,
                let data = try? Data(contentsOf: file(path, for: asker))
            else { throw URLError(.notConnectedToInternet) }
            return (HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]), HTTPBody(data))
        }
        let (response, answer) = try await next(request, body, baseURL)
        guard let asker, let path = request.path else { return (response, answer) }
        if request.method == .delete, response.status.kind == .successful { forget(deleted: path, for: asker) }
        if operationID == Operations.changeNoteLine.id, response.status.kind == .successful,
            let line = path.split(separator: "/").last
        {
            forget(factsFrom: String(line), for: asker)
        }
        // Older pages of a list aren't kept: only what a page opens with.
        guard Self.kept.contains(operationID), !path.contains("before="), !path.contains("after=") else {
            return (response, answer)
        }
        // Deleted on another phone.
        if response.status == .notFound { forget(path, for: asker) }
        guard response.status == .ok, let answer else { return (response, answer) }
        let data = try await Data(collecting: answer, upTo: .max)
        save(data, path: path, number: number, for: asker)
        return (response, HTTPBody(data))
    }

    private func save(_ data: Data, path: String, number: Int, for asker: UUID) {
        state.withLock {
            guard $0.account == asker, number > $0.lastDelete, number > $0.saved[path] ?? 0 else { return }
            do {
                let file = file(path, for: asker)
                try FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                var backups = URLResourceValues()
                backups.isExcludedFromBackup = true
                var folder = folder
                try folder.setResourceValues(backups)
                try data.write(to: file, options: [.atomic, .completeFileProtection])
                $0.saved[path] = number
            } catch {
                Self.log.error("Couldn't save a copy: \((error as NSError).code, privacy: .public)")
            }
        }
    }

    private func forget(_ path: String, for asker: UUID) {
        state.withLock { _ in try? FileManager.default.removeItem(at: file(path, for: asker)) }
    }

    /// A friend, note or anything else you deleted: every copy that has it goes, lists too, until they're read again.
    /// Something of a friend's ("/friends/…/patterns/…") takes only that friend's own pages.
    private func forget(deleted path: String, for asker: UUID) {
        let parts = path.split(separator: "/").map(String.init)
        guard let id = parts.last(where: { UUID(uuidString: $0) != nil }) else { return }
        forget(for: asker) { $0.lastPathComponent.contains(id) || id == parts.last && Self.has(id, in: $0) }
    }

    /// A line of a note changed ("Nudge won't use this", say): what Nudge knows from it goes, until it's read again.
    private func forget(factsFrom line: String, for asker: UUID) {
        forget(for: asker) {
            $0.lastPathComponent.contains("friends") && $0.lastPathComponent.hasSuffix("notes")
                && Self.has(line, in: $0)
        }
    }

    private func forget(for asker: UUID, where gone: (URL) -> Bool) {
        state.withLock {
            $0.lastDelete = $0.started
            let files = try? FileManager.default.contentsOfDirectory(
                at: folder.appending(path: asker.uuidString), includingPropertiesForKeys: nil)
            for file in files ?? [] where gone(file) { try? FileManager.default.removeItem(at: file) }
        }
    }

    private static func has(_ id: String, in file: URL) -> Bool {
        (try? Data(contentsOf: file))?.range(of: Data(id.utf8)) != nil
    }

    /// Ids keep their dashes, so a deleted one is found in the names.
    private static let plain = CharacterSet.alphanumerics.union(["-"])

    /// "/v1/notes/list?friendId=…" as one file name.
    private func file(_ path: String, for user: UUID) -> URL {
        folder.appending(path: user.uuidString)
            .appending(component: path.addingPercentEncoding(withAllowedCharacters: Self.plain) ?? "")
    }
}
