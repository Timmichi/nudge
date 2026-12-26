import Foundation

/// Words typed in notes and not on the server yet, kept on this phone so no signal and iOS closing the app never lose
/// them. Each account has its own, so another account on this phone never sees them.
@MainActor final class KeptNotes {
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

    /// By the note's id.
    private(set) var all: [String: Kept] = [:]
    private let key: String
    /// nil once they're forgotten.
    private var defaults: UserDefaults?

    init(account: String, defaults: UserDefaults = .standard) {
        key = "notes-\(account)"
        self.defaults = defaults
        if let data = defaults.data(forKey: key), let kept = try? JSONDecoder().decode([String: Kept].self, from: data)
        {
            all = kept
        }
    }

    /// Keeps a note's words, or lets go of them once they're saved (nil).
    func keep(_ kept: Kept?, id: String) {
        guard kept != nil || all[id] != nil else { return }
        all[id] = kept
        guard !all.isEmpty else { return remove() }
        if let data = try? JSONEncoder().encode(all) { defaults?.set(data, forKey: key) }
    }

    /// Signed out, or the account deleted: what a page still has is never sent.
    var isForgotten: Bool { defaults == nil }

    /// Signing out: nothing typed stays on this phone, and a page still closing keeps nothing after it.
    func forget() {
        all = [:]
        remove()
        defaults = nil
    }

    private func remove() { defaults?.removeObject(forKey: key) }
}
