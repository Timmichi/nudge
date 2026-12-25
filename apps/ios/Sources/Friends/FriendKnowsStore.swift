import Foundation
import NudgeUI
import Observation
import os

/// What Nudge knows about a friend, on their page (spec 015, "What Nudge knows"; GET /v1/friends/:id/notes): their facts,
/// each from one of your lines, then the patterns code counts from the last 90 days. × on a fact marks its line "Nudge
/// won't use this", with Undo; × on a pattern hides it for good.
@MainActor @Observable final class FriendKnowsStore {
    struct Fact: Equatable {
        let lineId, day, text: String
        /// You added it yourself.
        let byYou: Bool
    }

    struct Pattern: Equatable {
        /// "mostly:text"
        let key: String
        let text: String
    }

    struct Known: Equatable {
        let facts: [Fact]
        let patterns: [Pattern]
    }

    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")
    private let api: Client
    private let friendId: String
    /// Nil until it has loaded.
    private var known: Known?
    private var hidden: Set<String> = []
    private var failure: String?
    /// × on a fact, and its Undo.
    let wontUse: WontUse

    init(api: Client, friendId: String, clock: any Clock<Duration> = ContinuousClock()) {
        self.api = api
        self.friendId = friendId
        wontUse = WontUse(api: api, clock: clock)
    }

    var hasLoaded: Bool { known != nil }
    var problem: String? { failure ?? wontUse.problem }

    /// Facts, then patterns, without the ones taken off.
    var items: [KnownItem] {
        guard let known else { return [] }
        return known.facts.filter { !wontUse.lines.contains($0.lineId) }.map {
            KnownItem(id: $0.lineId, .fact, $0.text, source: Self.source($0))
        }
            + known.patterns.filter { !hidden.contains($0.key) }.map {
                KnownItem(id: $0.key, .pattern, $0.text, source: "From your last 90 days")
            }
    }

    func load() async {
        failure = nil
        do {
            let knows = try await api.getFriendNotes(path: .init(id: friendId)).ok.body.json.knows
            known = Known(
                facts: knows.facts.map { .init(lineId: $0.lineId, day: $0.day, text: $0.text, byYou: $0.by == .you) },
                patterns: knows.patterns.map { .init(key: $0.key, text: $0.text) })
        } catch {
            guard !Task.isCancelled else { return }
            Self.log.error("GET /v1/friends/:id/notes failed: \(String(describing: type(of: error)), privacy: .public)")
            failure = "Couldn't reach Nudge. Check your connection, then try again."
        }
    }

    func remove(_ id: String) async {
        failure = nil
        wontUse.problem = nil
        if let fact = known?.facts.first(where: { $0.lineId == id }) {
            await wontUse.mark(.init(lineId: id, byYou: fact.byYou))
        } else {
            await hide(id)
        }
    }

    private func hide(_ key: String) async {
        guard hidden.insert(key).inserted else { return }
        do {
            _ = try await api.hideFriendPattern(path: .init(id: friendId, key: key)).noContent
        } catch {
            Self.log.error(
                "DELETE /v1/friends/:id/patterns/:key failed: \(String(describing: type(of: error)), privacy: .public)")
            hidden.remove(key)
            failure = "Couldn't remove that. Check your connection, then try again."
        }
    }

    /// "From your note, Tue Nov 24", or "Added by you · from your note, Tue Nov 24".
    private static func source(_ fact: Fact) -> String {
        let day = NotePage.Line.LineDate.format(fact.day, "EEE MMM d")
        return fact.byYou ? "Added by you · from your note, \(day)" : "From your note, \(day)"
    }
}
