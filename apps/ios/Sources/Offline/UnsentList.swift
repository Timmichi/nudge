import Foundation
import Observation

/// What the server hasn't answered yet, kept on the phone so it goes out later, even after the app is closed: the
/// check-in's answers (specs/008-stars-streak, "The morning check-in") and Today's changes (specs/020-offline, "Saving").
@MainActor @Observable final class UnsentList<Item: Codable & Identifiable> {
    /// In the order they're sent.
    private(set) var all: [Item] = []
    /// Answered since, and maybe not on a screen that was read before that. Only in memory.
    private(set) var answered: [Item] = []
    @ObservationIgnored private let key: String
    /// nil once they're forgotten, or for a list that's only in memory.
    @ObservationIgnored private var defaults: UserDefaults?

    init(key: String, defaults: UserDefaults? = .standard) {
        self.key = key
        self.defaults = defaults
        if let data = defaults?.data(forKey: key), let kept = try? JSONDecoder().decode([Item].self, from: data) {
            all = kept
        }
    }

    subscript(id: Item.ID) -> Item? { all.first { $0.id == id } }

    /// Last, or ahead of the first one that goes after it.
    func add(_ items: [Item], before later: (Item) -> Bool = { _ in false }) {
        all.insert(contentsOf: items, at: all.firstIndex(where: later) ?? all.endIndex)
        write()
    }

    func change(_ id: Item.ID, _ change: (inout Item) -> Void) {
        guard let at = all.firstIndex(where: { $0.id == id }) else { return }
        change(&all[at])
        write()
    }

    func remove(_ id: Item.ID) { keep { $0.id != id } }

    /// The server has it: a screen read before now still needs it.
    func answer(_ id: Item.ID) {
        if let item = self[id] { answered.append(item) }
        remove(id)
    }

    func dropAnswered(_ ids: [Item.ID]) { answered.removeAll { ids.contains($0.id) } }

    func keep(where stays: (Item) -> Bool) {
        all = all.filter(stays)
        write()
    }

    /// Signing out: nothing stays on the phone, and a send still on its way writes nothing back.
    func forget() {
        all = []
        answered = []
        defaults?.removeObject(forKey: key)
        defaults = nil
    }

    private func write() {
        guard let defaults, let data = try? JSONEncoder().encode(all) else { return }
        defaults.set(data, forKey: key)
    }
}
