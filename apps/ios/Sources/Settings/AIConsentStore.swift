import Foundation
import Observation
import os

/// Settings › Privacy's "Let Nudge use AI" switch (spec 010, "Fixed words", Consent sheet; Tim, 2026-12-21). It shows
/// Allow as GET /v1/me has it. Off saves Not now at once, with no confirm, so the server forgets the Allow and the chat
/// asks again on your next message. On shows the same "Let Nudge use AI?" sheet as the chat, and only its Allow turns
/// the switch on, so nobody allows words they haven't seen.
@MainActor @Observable final class AIConsentStore {
    /// Allow, as the server has it; nil until it's read (the switch waits for it).
    private(set) var allowed: Bool?
    /// Your Allow is on the words that name Voyage AI (`searchConsent`, spec 015, "Searching notes").
    private var coversVoyage = false
    /// The consent sheet is up, after you turned the switch on.
    var sheetShown = false
    /// Allow is on its way to the server: the sheet's button spins.
    private(set) var allowing = false
    /// Off or Allow is on its way to the server: the switch waits, so two saves never cross (from /code-review).
    var saving: Bool { allowing || turningOff }
    private var turningOff = false
    /// The last change didn't save; the switch went back to what is saved.
    private(set) var saveFailed = false
    /// The last GET /v1/me failed: the group says so, with Try again. The switch waits, and nothing says your words
    /// stay put, since an Allow in the chat may have changed that (from /code-review).
    private(set) var loadFailed = false
    /// Under the switch's name: who your words go to. An Allow on older words sends nothing to Voyage AI, so it isn't
    /// named (spec 010, decision 8).
    var subtitle: String {
        let anthropic = "Your words, notes and plans go to Anthropic (Claude)"
        if allowed == true, !coversVoyage { return anthropic }
        return anthropic + ". Your notes about friends and your note searches also go to Voyage AI."
    }
    /// Under the group: what the switch as it is means; nil until Allow is read.
    var note: String? {
        guard let allowed else { return nil }
        return allowed
            ? "You can turn it off at any time and still make everything by hand."
            : "Nothing goes to Anthropic or Voyage AI. Nudge asks again the next time you send it a message."
    }
    private let api: Client
    private static let log = Logger(subsystem: "so.trynudge.app", category: "api")

    init(api: Client) { self.api = api }

    /// Reads Allow, unless a save is on its way: the read could answer from before it and flip the switch back.
    func load() async {
        guard !saving else { return }
        do {
            let me = try await api.getMe().ok.body.json
            guard !saving else { return }
            allowed = me.agentConsent
            coversVoyage = me.searchConsent == true
            loadFailed = false
        } catch {
            guard !Task.isCancelled else { return }
            Self.log.error("GET /v1/me failed: \(String(describing: type(of: error)), privacy: .public)")
            guard !saving else { return }
            allowed = nil
            loadFailed = true
        }
    }

    /// The switch. Off shows at once and saves Not now; one that doesn't save goes back on. On asks with the sheet.
    func turn(on: Bool) async {
        guard !saving, let before = allowed else { return }
        saveFailed = false
        guard !on else {
            sheetShown = true
            return
        }
        allowed = false
        turningOff = true
        defer { turningOff = false }
        guard case .saved = await ChatCalls.consent(api, allow: false) else {
            allowed = before
            saveFailed = true
            return
        }
    }

    /// Allow on the sheet: the switch turns on once the server has it.
    func allow() async {
        guard !saving else { return }
        allowing = true
        saveFailed = false
        let answer = await ChatCalls.consent(api, allow: true)
        allowing = false
        sheetShown = false
        guard case .saved = answer else {
            saveFailed = true
            return
        }
        allowed = true
        coversVoyage = true
        loadFailed = false
    }

    /// Not now on the sheet: nothing is sent, and the switch stays off.
    func notNow() { sheetShown = false }
}
