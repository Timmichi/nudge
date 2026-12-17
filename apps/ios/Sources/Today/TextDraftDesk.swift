import Foundation
import Observation

/// Show up now · Text's draft for one friend (specs/007-hold-drop, "Show up now" and E): Nudge's first draft, then up
/// to 3 changes (Warmer, Shorter, More casual, or your own words), each rewriting the words in the bubble, your edits
/// included. Undo goes back one step, and goes away once you edit the words by hand, so it never throws your typing
/// away. A change that fails keeps your words. Nothing is ever sent for you.
@MainActor @Observable final class TextDraftDesk {
    /// A change, as asked: one of the three quick changes, or your own words.
    enum Change: Equatable, Sendable {
        case warmer, shorter, casual
        case words(String)

        /// What the server is sent: the chip's name, or your words.
        var asked: String {
            switch self {
            case .warmer: "warmer"
            case .shorter: "shorter"
            case .casual: "casual"
            case .words(let words): words
            }
        }

        /// While it's written: "Making it warmer…".
        var writing: String {
            switch self {
            case .warmer: "Making it warmer…"
            case .shorter: "Making it shorter…"
            case .casual: "Making it more casual…"
            case .words: "Changing it…"
            }
        }

        /// Once it's done, beside Undo: "Made it warmer".
        var done: String {
            switch self {
            case .warmer: "Made it warmer"
            case .shorter: "Made it shorter"
            case .casual: "Made it more casual"
            case .words: "Changed it"
            }
        }
    }

    /// What's under the words.
    enum Status: Equatable {
        case idle
        case writing(String)
        /// A change just landed: its words, and the request Undo gives back.
        case changed(String, actionId: String)
    }

    /// The words in the bubble: Nudge's, as you've edited them.
    var text = ""
    /// Your own change as typed under the chips, kept here so it outlives Show up giving way to the consent sheet.
    var ownChange = ""
    /// Changes left, once the server has said.
    private(set) var left: Int?
    private(set) var status = Status.idle
    /// Why the last tap didn't go through, in plain words.
    private(set) var problem: String?
    /// The words as Nudge last gave them: different words are your edit.
    private var given = ""
    /// Nudge's AI isn't allowed yet (409 no_consent, spec 010 decision 8): the consent sheet shows, and the draft or
    /// change it stopped waits for Allow. Not now leaves the bubble to type in.
    private(set) var waitingOnConsent: Change??
    /// Allow is on its way.
    private(set) var allowing = false

    private let api: Client
    private let id: String
    private let friendId: String
    private let clock: any Clock<Duration>
    private let pause: Duration

    init(api: Client, bubble id: String, friend friendId: String, clock: any Clock<Duration>, retryPause: Duration) {
        self.api = api
        self.id = id
        self.friendId = friendId
        self.clock = clock
        self.pause = retryPause
    }

    var isWriting: Bool {
        if case .writing = status { return true }
        return false
    }

    /// "3 changes left", "1 change left", "No changes left"; nothing until the server has said.
    var leftWords: String? {
        guard let left else { return nil }
        return left == 0 ? "No changes left" : left == 1 ? "1 change left" : "\(left) changes left"
    }

    /// Show up now opening: the bubble's saved draft when it's for this friend, with its changes left and Undo (read back,
    /// so closing the app loses nothing and uses no draft); else Nudge's first draft.
    func open() async {
        problem = nil
        status = .writing("Writing a draft…")
        let found = await Saving.send("Saved draft", pause: pause, clock: clock) { [api, id] in
            await Self.saved(api, id: id)
        }
        guard case .saved(let saved) = found else {
            // Not read: a first draft now would replace the saved one and use a draft. Opening it again tries again.
            problem = "Couldn't get your draft. Close this and open it again, or write your own."
            status = .idle
            return
        }
        guard let words = saved.text, saved.friendId?.lowercased() == friendId.lowercased() else {
            return await start()
        }
        given = words
        text = words
        left = saved.draftsLeft
        // Which change it was isn't kept: Undo says "Changed it".
        status = saved.undo.map { .changed(Change.words("").done, actionId: $0) } ?? .idle
    }

    /// Nudge's first draft. With none (Nudge down, or today's 40 used), the bubble stays empty to type in.
    func start() async {
        status = .writing("Writing a draft…")
        switch await send(change: nil) {
        case .saved(let drafted): show(drafted)
        case .refused("no_consent"): waitingOnConsent = .some(nil)
        default: break
        }
        status = .idle
    }

    /// Rewrites the words in the bubble as asked. Waits for words, and for any change on its way.
    func change(_ change: Change) async {
        let current = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !current.isEmpty, !isWriting, left != 0 else { return }
        // The API's limits (spec E), counted as it counts them: said here, since a resend can't make them fit.
        if current.utf16.count > 500 {
            problem = "Nudge can change a text of up to 500 characters. Shorten it, or keep editing it yourself."
            return
        }
        if change.asked.utf16.count > 140 {
            problem = "Say what to change in 140 characters or fewer."
            return
        }
        problem = nil
        status = .writing(change.writing)
        let actionId = UUID().uuidString
        switch await send(change: (change.asked, current), actionId: actionId) {
        case .saved(let drafted):
            show(drafted)
            status = .changed(change.done, actionId: actionId)
            if case .words = change { ownChange = "" }
        case .refused("no_drafts_left"):
            left = 0
            status = .idle
        case .refused("daily_limit"):
            problem = "Nudge can change it again after 3 AM. You can still edit it yourself."
            status = .idle
        case .refused("no_consent"):
            waitingOnConsent = change
            status = .idle
        default:
            problem = "Couldn't change it · Try again"
            status = .idle
        }
    }

    /// The words from before the last change, and that change given back.
    func undo() async {
        guard case .changed(_, let actionId) = status else { return }
        let before = status
        problem = nil
        // Everything waits while it's on its way, as for a change: a tap or your typing now would be overwritten.
        status = .writing("Undoing…")
        let answer = await Saving.send("Draft undo", pause: pause, clock: clock) { [api, id] in
            await Self.undo(api, id: id, actionId: actionId)
        }
        switch answer {
        case .saved(let drafted):
            show(drafted)
            status = .idle
        case .refused("nothing_to_undo"): status = .idle
        default:
            problem = "Couldn't undo · Try again"
            status = before
        }
    }

    /// Allow on the consent sheet: saved, then the draft or change it stopped is asked again.
    func allow() async {
        guard let waiting = waitingOnConsent, !allowing else { return }
        allowing = true
        let answer = await Saving.send("Consent", pause: pause, clock: clock) { [api] in
            await ChatCalls.consent(api, allow: true)
        }
        allowing = false
        waitingOnConsent = nil
        guard case .saved = answer else {
            // A change is tried again from its chip; a first draft by opening Show up again.
            problem =
                waiting == nil
                ? "Couldn't reach Nudge. Close this and open it again, or write your own."
                : "Couldn't reach Nudge · Try again"
            return
        }
        if let change = waiting { await self.change(change) } else { await start() }
    }

    /// Not now: Nudge's AI stays off, and the bubble stays yours to type in, with no error.
    func notNow() async {
        guard waitingOnConsent != nil else { return }
        waitingOnConsent = nil
        _ = await ChatCalls.consent(api, allow: false)
    }

    /// The words changed: by hand, Undo goes (it would throw your typing away).
    func edited() {
        if case .changed = status, text != given { status = .idle }
    }

    private func show(_ drafted: Drafted) {
        given = drafted.text
        text = drafted.text
        left = drafted.draftsLeft
    }

    private func send(change: (asked: String, current: String)?, actionId: String = UUID().uuidString) async
        -> Saving.Answer<Drafted>
    {
        await Saving.send("Draft", pause: pause, clock: clock) { [api, id, friendId] in
            await Self.draft(api, id: id, actionId: actionId, friendId: friendId, change: change)
        }
    }

    /// A draft and the changes left after it.
    struct Drafted: Sendable, Equatable {
        let text: String
        let draftsLeft: Int
    }

    /// POST /bubbles/:id/draft: a first draft, or with `change` a rewrite of `current`. A resend with the same
    /// `actionId` answers the same words.
    nonisolated static func draft(
        _ api: Client, id: String, actionId: String, friendId: String, change: (asked: String, current: String)?
    ) async -> Saving.Answer<Drafted> {
        let body = Operations.draftText.Input.Body.jsonPayload(
            actionId: actionId, friendId: friendId, change: change?.asked, current: change?.current)
        do {
            switch try await api.draftText(path: .init(id: id), body: .json(body)) {
            case .ok(let ok):
                let drafted = try ok.body.json
                return .saved(Drafted(text: drafted.text, draftsLeft: drafted.draftsLeft))
            case .badRequest: return .refused("bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// The bubble's saved draft, whom it's for, the drafts left, and the change Undo can give back (`actionId`, or nil).
    struct Saved: Sendable, Equatable {
        let text: String?
        let friendId: String?
        let draftsLeft: Int
        let undo: String?
    }

    /// GET /bubbles/:id/draft: the saved draft, read back. No AI call, nothing used.
    nonisolated static func saved(_ api: Client, id: String) async -> Saving.Answer<Saved> {
        do {
            switch try await api.savedDraft(path: .init(id: id)) {
            case .ok(let ok):
                let found = try ok.body.json
                return .saved(
                    Saved(text: found.text, friendId: found.friendId, draftsLeft: found.draftsLeft, undo: found.undo))
            case .conflict: return .refused("not_open")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// POST /bubbles/:id/draft/undo: the words from before the change `actionId`.
    nonisolated static func undo(_ api: Client, id: String, actionId: String) async -> Saving.Answer<Drafted> {
        do {
            switch try await api.undoDraftChange(path: .init(id: id), body: .json(.init(actionId: actionId))) {
            case .ok(let ok):
                let drafted = try ok.body.json
                return .saved(Drafted(text: drafted.text, draftsLeft: drafted.draftsLeft))
            case .badRequest: return .refused("bad_request")
            case .conflict(let no): return .refused((try? no.body.json.error.rawValue) ?? "conflict")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }

    /// Messages with the words filled in (`sms:`), to their number when there is one; you send it yourself.
    nonisolated static func messagesLink(to number: String?, body: String) -> URL? {
        // The number as a call would dial it; the words with everything but letters and digits escaped, so & or + in
        // them can't end the body early.
        let to = number.flatMap { ContactNumbers.callLink($0)?.path } ?? ""
        let words = body.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return URL(string: "sms:\(to)&body=\(words)")
    }
}
