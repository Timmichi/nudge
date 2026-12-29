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
        var facts: [Fact]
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
    /// Read, or it couldn't be.
    var isAnswered: Bool { hasLoaded || failure != nil }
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

    /// Shows what this phone last read, when nothing is showing (specs/020-offline, "Opening"). The server's answer
    /// replaces it.
    func openSaved() async {
        guard known == nil, let copy = try? await SavedCopy.$reading.withValue(true, operation: { try await read() }),
            known == nil
        else { return }
        known = copy
    }

    private func read() async throws -> Known {
        let knows = try await api.getFriendNotes(path: .init(id: friendId)).ok.body.json.knows
        return Known(
            facts: knows.facts.map { Fact(lineId: $0.lineId, day: $0.day, text: $0.text, byYou: $0.by == .you) },
            patterns: knows.patterns.map { Pattern(key: $0.key, text: $0.text) })
    }

    func load() async {
        // What a × or a tap on a fact couldn't do stays until the next one.
        if known == nil { failure = nil }
        let before = wontUse.lines.union(wontUse.undoing)
        do {
            var read = try await read()
            // The server leaves out the ones just marked. Undo still needs them, each back in its place, also one tapped
            // while this was read.
            let marked = before.union(wontUse.lines).union(wontUse.undoing)
            for (at, old) in (known?.facts ?? []).enumerated()
            where marked.contains(old.lineId) && !read.facts.contains(where: { $0.lineId == old.lineId }) {
                read.facts.insert(old, at: min(at, read.facts.count))
            }
            known = read
        } catch {
            guard !Task.isCancelled else { return }
            Self.log.error("GET /v1/friends/:id/notes failed: \(String(describing: type(of: error)), privacy: .public)")
            // A card already showing stays as it is.
            await openSaved()
            if known == nil { failure = "Couldn't reach Nudge. Check your connection, then try again." }
        }
    }

    func remove(_ id: String) async {
        clearProblem()
        if let fact = known?.facts.first(where: { $0.lineId == id }) {
            await wontUse.mark(.init(lineId: id, byYou: fact.byYou))
        } else {
            await hide(id)
        }
    }

    private func clearProblem() {
        failure = nil
        wontUse.problem = nil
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

    /// The note a fact's line is in. A fact comes with its line only, so it's looked for in the friend's notes.
    func note(of lineId: String) async -> Note? {
        clearProblem()
        do {
            if let note = try await find(lineId) { return note }
            // Deleted or changed since the card was read.
            await load()
        } catch {
            // Another fact was tapped, or the page left.
            guard !Task.isCancelled else { return nil }
            Self.log.error("GET /v1/notes/list failed: \(String(describing: type(of: error)), privacy: .public)")
            if let copy = try? await SavedCopy.$reading.withValue(true, operation: { try await find(lineId) }) {
                return copy
            }
            failure = "Couldn't reach Nudge. Check your connection, then try again."
        }
        return nil
    }

    private func find(_ lineId: String) async throws -> Note? {
        var before: String?
        repeat {
            let page = try await api.listNotesByNote(query: .init(friendId: friendId, before: before)).ok.body.json
            let notes = try page.notes.map { try Note($0) }
            if let note = notes.first(where: { $0.lines.contains { $0.id == lineId } }) { return note }
            before = page.more ? notes.last?.id : nil
        } while before != nil
        return nil
    }

    /// "From your note, Tue Nov 24", or "Added by you, Tue Nov 24".
    private static func source(_ fact: Fact) -> String {
        let day = NotePage.Line.LineDate.format(fact.day, "EEE MMM d")
        return fact.byYou ? "Added by you, \(day)" : "From your note, \(day)"
    }
}
