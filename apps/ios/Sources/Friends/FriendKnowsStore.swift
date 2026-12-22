import Foundation
import NudgeUI
import Observation
import os

/// What Nudge knows about a friend, on their page (spec 015, "What Nudge knows"; GET /v1/friends/:id/notes, the first
/// page): their lasting facts, each from one of your lines, and the patterns code counts from the last 90 days. × takes
/// one away for good: a fact leaves What Nudge knows (its line stays on its page), and a pattern is never shown or sent
/// again.
@MainActor @Observable final class FriendKnowsStore {
    enum State: Equatable {
        case loading
        /// `lines`: the lines tagged to them on the first page, and whether there are more.
        case loaded(facts: [Fact], patterns: [Pattern], lines: Int, more: Bool)
        case failed
    }

    struct Fact: Equatable {
        /// The line it came from.
        let lineId: String
        /// That line's page, YYYY-MM-DD.
        let day: String
        let text: String
    }

    struct Pattern: Equatable {
        /// "mostly:text"
        let key: String
        let text: String
    }

    let friendId: String
    private(set) var state = State.loading
    /// Facts and patterns taken away while the server is asked, by `KnownItem` id, so they go at once.
    private(set) var removing: Set<String> = []
    /// A removal that didn't get through, said under the card.
    private(set) var problem: String?
    private let api: Client
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    init(api: Client, friendId: String) {
        self.api = api
        self.friendId = friendId
    }

    func load() async {
        do {
            let body = try await api.getFriendNotes(path: .init(id: friendId)).ok.body.json
            state = .loaded(
                facts: body.knows.facts.map { Fact(lineId: $0.lineId, day: $0.day, text: $0.text) },
                patterns: body.knows.patterns.map { Pattern(key: $0.key, text: $0.text) },
                lines: body.lines.count, more: body.more)
        } catch {
            guard !Task.isCancelled else { return }
            Self.log.error("GET /v1/friends/:id/notes failed: \(String(describing: type(of: error)), privacy: .public)")
            if case .loaded = state { return }
            state = .failed
        }
    }

    /// Facts, then patterns, as the card lists them, less any being taken away.
    var items: [KnownItem] {
        guard case .loaded(let facts, let patterns, _, _) = state else { return [] }
        let all =
            facts.map { KnownItem(id: Self.factId($0.lineId), .fact, $0.text, source: Self.source($0.day)) }
            + patterns.map {
                KnownItem(id: Self.patternId($0.key), .pattern, $0.text, source: "From your last 90 days")
            }
        return all.filter { !removing.contains($0.id) }
    }

    /// The fact's line and its day, for ↗.
    func fact(_ id: String) -> Fact? {
        guard case .loaded(let facts, _, _, _) = state else { return nil }
        return facts.first { Self.factId($0.lineId) == id }
    }

    /// × on a fact or a pattern: gone from the card at once, and back with a line saying so if the server says no.
    func remove(_ id: String) async {
        guard !removing.contains(id) else { return }
        removing.insert(id)
        problem = nil
        do {
            if let line = id.dropPrefix(Self.factPrefix) {
                let change = try NoteLineChange(known: "removed").body
                _ = try await api.changeNoteLine(path: .init(id: line), body: .json(change)).ok
            } else if let key = id.dropPrefix(Self.patternPrefix) {
                guard case .noContent = try await api.hideFriendPattern(path: .init(id: friendId, key: key)) else {
                    throw Refused()
                }
            }
            // Gone from the card here too, so a read after it that fails can't show it again.
            if case .loaded(let facts, let patterns, let lines, let more) = state {
                state = .loaded(
                    facts: facts.filter { Self.factId($0.lineId) != id },
                    patterns: patterns.filter { Self.patternId($0.key) != id }, lines: lines, more: more)
            }
            await load()
        } catch {
            Self.log.error(
                "Removing from What Nudge knows failed: \(String(describing: type(of: error)), privacy: .public)")
            problem = "Couldn't remove that. Try again."
        }
        removing.remove(id)
    }

    private struct Refused: Error {}

    private static let factPrefix = "fact:"
    private static let patternPrefix = "pattern:"
    private static func factId(_ line: String) -> String { factPrefix + line }
    private static func patternId(_ key: String) -> String { patternPrefix + key }

    /// "From your note, Tue Nov 24".
    static func source(_ day: String) -> String {
        "From your note, \(NotePage.Line.LineDate.format(day, "EEE MMM d"))"
    }
}

extension String {
    /// The rest after `prefix`, or nil when it doesn't start with it.
    fileprivate func dropPrefix(_ prefix: String) -> String? {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : nil
    }
}
