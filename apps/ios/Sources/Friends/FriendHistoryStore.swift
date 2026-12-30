import Foundation
import NudgeUI
import Observation
import os

/// One line of the "With Leo" list (specs/003-friends, "Friend history"). The server says what happened and when; the
/// app only picks the words around it.
struct FriendHistoryItem: Identifiable, Equatable {
    enum What: Equatable {
        case did(CountsAs)
        /// Kept by its day, or after it.
        case kept(String)
        case keptLate(String)
        /// A due day that passed.
        case late
        /// A promise whose day passed with no answer.
        case missed(String)
        case letGo(String)
        case theyCancelled(String)
        case calledOff(String)
    }

    let id: String
    let what: What
    /// "2026-12-16".
    let day: String
    /// What it added with this friend; nil when it added none.
    var stars: Int? = nil

    /// "Kept your word: lunch", "Leo cancelled: dinner".
    /// - Parameter name: the friend's, as the page's sentences say it.
    func title(_ name: String) -> String {
        switch what {
        case .did(let kind): kind.did
        case .kept(let promise): "Kept your word: \(promise)"
        case .keptLate(let promise): "Kept late: \(promise)"
        case .late: "Late catch-up"
        case .missed(let promise): "Missed: \(promise)"
        case .letGo(let promise): "Let go: \(promise)"
        case .theyCancelled(let promise): "\(name) cancelled: \(promise)"
        case .calledOff(let promise): "Called off: \(promise)"
        }
    }

    /// "Wed, Dec 16", or "Due Wed, Dec 30".
    var dayLine: String { what == .late ? "Due \(FriendItem.day(day))" : FriendItem.day(day) }
}

extension FriendHistoryItem {
    /// nil for something a newer server lists and this app can't say.
    init?(_ item: Operations.getFriendHistory.Output.Ok.Body.jsonPayload.itemsPayloadPayload) {
        let what: What? =
            switch (item.kind, item.title) {
            case ("did", _): item.countsAs.flatMap { CountsAs(rawValue: $0.rawValue) }.map(What.did)
            case ("late", _): .late
            case ("kept", let title?): .kept(title)
            case ("kept_late", let title?): .keptLate(title)
            case ("missed", let title?): .missed(title)
            case ("let_go", let title?): .letGo(title)
            case ("they_cancelled", let title?): .theyCancelled(title)
            case ("called_off", let title?): .calledOff(title)
            default: nil
            }
        guard let what else { return nil }
        self.init(id: item.id, what: what, day: item.day, stars: item.stars)
    }
}

/// What happened with a friend, newest first, a page at a time (GET /v1/friends/:id/history).
@MainActor @Observable final class FriendHistoryStore {
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")
    private let api: Client
    private let friendId: String
    /// Empty until it's read, and when it can't be: a server that doesn't have it yet shows no list.
    private(set) var items: [FriendHistoryItem] = []
    /// Where the page after the last one starts; nil when there are no older ones.
    private(set) var next: String?
    /// Older ones asked for that didn't come.
    private(set) var problem: String?
    private(set) var readsMore = false
    /// Those waiting for the read that's running.
    private var waiting: [CheckedContinuation<Void, Never>] = []
    /// The first read came back, with something or not.
    private(set) var isAnswered = false

    init(api: Client, friendId: String) {
        self.api = api
        self.friendId = friendId
    }

    /// Reads it again, as far back as it shows. A failed read keeps what shows.
    func load() async {
        // It was about the last "Show more", maybe on a visit before this one.
        problem = nil
        do {
            var read = try await page(after: nil)
            while read.items.count < items.count, let after = read.next {
                let older = try await page(after: after)
                read = (read.items + older.items, older.next)
            }
            guard !Task.isCancelled else { return }
            (items, next) = read
        } catch {
            log(error)
            await openSaved()
        }
        if !Task.isCancelled { isAnswered = true }
    }

    /// Shows the rows this phone last read, until the server's first answer (specs/020-offline, "Opening").
    func openSaved() async {
        guard !isAnswered,
            let copy = try? await SavedCopy.$reading.withValue(true, operation: { try await page(after: nil) }),
            !isAnswered
        else { return }
        (items, next, isAnswered) = (copy.items, copy.next, true)
    }

    /// The next page of older ones. With one already on its way, it waits for that one.
    func more() async {
        guard let after = next else { return }
        if readsMore { return await withCheckedContinuation { waiting.append($0) } }
        readsMore = true
        defer {
            readsMore = false
            for one in waiting { one.resume() }
            waiting = []
        }
        problem = nil
        do {
            let older = try await page(after: after)
            // Read again meanwhile, and it ends somewhere else now.
            guard next == after else { return }
            items += older.items
            next = older.next
        } catch {
            log(error)
            if !Task.isCancelled { problem = "Couldn't reach Nudge. Check your connection, then try again." }
        }
    }

    /// Older pages, until it shows everything since this day.
    func readBack(to day: String) async {
        while let last = items.last, last.day >= day, let after = next {
            await more()
            // It couldn't be read, or the page was left: what shows stays, with "Show more" under it.
            guard next != after, !Task.isCancelled else { return }
        }
    }

    private func page(after: String?) async throws -> (items: [FriendHistoryItem], next: String?) {
        let page = try await api.getFriendHistory(path: .init(id: friendId), query: .init(after: after)).ok.body.json
        return (page.items.compactMap(FriendHistoryItem.init), page.next)
    }

    private func log(_ error: any Error) {
        guard !Task.isCancelled else { return }
        Self.log.error("GET /v1/friends/:id/history failed: \(String(describing: type(of: error)), privacy: .public)")
    }
}
