import Foundation

/// The check-in's answers not sent yet, kept on the phone so they go out later, even after the app is closed
/// (specs/008-stars-streak, "The morning check-in").
@MainActor final class UnsentAnswers {
    /// In the order they're sent.
    private(set) var all: [CheckInSend] = []
    private let key: String
    /// nil once they're forgotten.
    private var defaults: UserDefaults?

    init(account: String, defaults: UserDefaults = .standard) {
        key = "check-in-\(account)"
        self.defaults = defaults
        if let data = defaults.data(forKey: key), let kept = try? JSONDecoder().decode([CheckInSend].self, from: data) {
            all = kept
        }
    }

    func add(_ sends: [CheckInSend]) {
        all += sends
        write()
    }

    func remove(_ send: CheckInSend) {
        all.removeAll { $0.actionId == send.actionId }
        write()
    }

    /// Drops the answers to rows that aren't among these.
    func keep(rows: Set<String>) {
        all.removeAll { !rows.contains($0.rowId) }
        write()
    }

    /// Signing out: nothing stays on the phone, and a send still on its way writes nothing back.
    func forget() {
        all = []
        defaults?.removeObject(forKey: key)
        defaults = nil
    }

    private func write() {
        guard let defaults, let data = try? JSONEncoder().encode(all) else { return }
        defaults.set(data, forKey: key)
    }
}
