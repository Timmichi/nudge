import Foundation
import Observation

/// Words typed in notes and notes deleted that the server doesn't have yet, kept on this phone so no signal and iOS
/// closing the app never lose them. Each account has its own, so another account on this phone never sees them.
@MainActor @Observable final class KeptNotes {
    /// One note with words not saved yet.
    struct Kept: Codable {
        /// The note as the server last answered it: what the next save starts from.
        let note: Note
        let lines: [NotePageStore.Typed]
        /// Lines sent in a save whose answer never came, so nothing said yet whether they need the crisis screen.
        let unheard: Set<String>
        /// Lines the crisis screen showed for.
        let crisisLines: Set<String>
        /// The day each line not saved yet was typed, by its id: it's saved under that day, however late it's sent.
        let writtenOn: [String: String]?
    }

    /// A note deleted here that the server hasn't answered for.
    struct Deleted: Codable {
        /// The note as the server last answered it, for Undo.
        let note: Note
        /// The server can't have it: Undo needs nothing sent.
        var neverLeft: Bool
        /// Undo was tapped, but the server may have the delete: the note is restored there.
        var undone: Bool?
    }

    /// By the note's id.
    private(set) var all: [String: Kept] = [:]
    /// By the note's id, until the server answers.
    private(set) var deleted: [String: Deleted] = [:]
    /// The deletes, and restores, out now, so none is sent twice at once.
    @ObservationIgnored var deletesOut: Set<String> = []
    @ObservationIgnored private let key: String
    private var deletedKey: String { "\(key)-deleted" }
    /// nil once they're forgotten.
    @ObservationIgnored private var defaults: UserDefaults?

    init(account: String, defaults: UserDefaults = .standard) {
        key = "notes-\(account)"
        self.defaults = defaults
        if let data = defaults.data(forKey: key), let kept = try? JSONDecoder().decode([String: Kept].self, from: data)
        {
            all = kept
        }
        if let data = defaults.data(forKey: deletedKey),
            let kept = try? JSONDecoder().decode([String: Deleted].self, from: data)
        {
            deleted = kept
        }
    }

    /// Keeps a note's words, or lets go of them once they're saved (nil).
    func keep(_ kept: Kept?, id: String) {
        guard kept != nil || all[id] != nil else { return }
        all[id] = kept
        save(all, key)
    }

    /// Keeps a delete until the server answers, or lets go of it (nil): it got through, was refused, or taken back.
    func keepDeleted(_ note: Deleted?, id: String) {
        guard !isForgotten else { return }
        deleted[id] = note
        save(deleted, deletedKey)
    }

    /// Whether it's deleted here, and not undone since.
    func isGone(_ id: String) -> Bool { deleted[id].map { $0.undone != true } ?? false }

    private func save<Value: Encodable>(_ kept: [String: Value], _ key: String) {
        if kept.isEmpty {
            defaults?.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(kept) {
            defaults?.set(data, forKey: key)
        }
    }

    /// Signed out, or the account deleted: what a page still has is never sent.
    var isForgotten: Bool { defaults == nil }

    /// Signing out: nothing typed stays on this phone, and a page still closing keeps nothing after it.
    func forget() {
        all = [:]
        deleted = [:]
        for key in [key, deletedKey] { defaults?.removeObject(forKey: key) }
        defaults = nil
    }
}
