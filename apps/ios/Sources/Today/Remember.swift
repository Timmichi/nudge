import Foundation
import NudgeUI
import OpenAPIRuntime
import SwiftUI

/// "Anything to remember about Noah?" (specs/007-hold-drop, "What you can do" 4; frame `Sheet/welcome-back · anything
/// to remember`): after "We talked" in welcome back, or "We met up" on Show up now, one optional line, saved on today's
/// note tagged to every friend it covered. Never after Think of them, Play, Give or Help.
struct RememberAsk {
    let bubbleId: String
    let kind: CountsAs
    let friends: [TodayBoard.Friend]

    /// Asked after a done from Show up now on a Text, Call or Meet up, for the friends it covered (nil: all on it).
    static func after(_ showUp: ShowUp, friendIds: [String]?) -> RememberAsk? {
        guard [.text, .call, .meetUp].contains(showUp.kind) else { return nil }
        let friends = showUp.item.friends.filter { friendIds?.contains($0.id) ?? true }
        guard !friends.isEmpty else { return nil }
        return RememberAsk(bubbleId: showUp.item.id, kind: showUp.kind, friends: friends)
    }

    /// "Noah", "Sam and Priya", "Sam, Priya and Leo", as the spec words it.
    var names: String {
        let all = friends.map { plainName($0.shortName) }
        guard let last = all.last else { return "" }
        return all.count == 1 ? last : all.dropLast().joined(separator: ", ") + " and " + last
    }

    /// What was just done, over the question.
    var did: String {
        switch kind {
        case .text: "You texted \(names)"
        case .meetUp: "You met up with \(names)"
        default: "You talked with \(names)"
        }
    }

    var question: String { "Anything to remember about \(names)?" }

    /// The frame's example, about the first friend, never "he" or "she".
    var placeholder: String { "\(friends.first.map { plainName($0.shortName) } ?? "They") has an interview coming up…" }

    /// The server keeps a line of at most 500 characters (a JavaScript string's length, UTF-16 units).
    static let limit = 500

    /// `line` cut to the limit.
    static func fitted(_ line: String) -> String {
        var cut = line
        while cut.utf16.count > limit { cut.removeLast() }
        return cut
    }

    /// `text` as lines the server keeps, cut between words: "We caught up" takes more than one line holds.
    static func lines(_ text: String) -> [String] {
        var rest = Substring(text)
        var lines: [String] = []
        while !rest.isEmpty {
            var line = Substring(fitted(String(rest)))
            if line.count < rest.count, let space = line.lastIndex(where: \.isWhitespace) { line = line[...space] }
            guard !line.isEmpty else { break }
            lines.append(String(line))
            rest = rest.dropFirst(line.count)
        }
        return lines
    }
}

/// Saving the line (POST /v1/notes/today/lines).
enum NoteCalls {
    static func addLine(_ api: Client, actionId: String, friendIds: [String], text: String) async
        -> Saving.Answer<Saving.Saved>
    {
        do {
            switch try await api.addNoteLine(
                body: .json(.init(actionId: actionId, friendIds: friendIds, text: text)))
            {
            case .ok, .created: return .saved(Saving.Saved())
            case .badRequest(let no): return .refused((try? no.body.json.error.rawValue) ?? "bad_request")
            case .conflict: return .refused("in_recently_deleted")
            case .notFound: return .refused("not_found")
            case .unauthorized: return .refused("unauthorized")
            case .undocumented(let status, _): return Saving.undocumented(status)
            }
        } catch { return Saving.thrown(error) }
    }
}

extension TodayStore {
    /// Saves the line for `ask`'s friends, tried again quietly when it can't get through. Nothing typed (or only
    /// spaces) saves nothing: Done is then the same as Skip. `actionId` is the sheet's, so a resend never saves twice.
    /// Answers whether the sheet can close, or the line to show when it can't.
    func remember(_ ask: RememberAsk, line: String, actionId: UUID) async -> RememberResult {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .done }
        let answer = await Saving.send("Remember", pause: retryPause, clock: clock) { [api] in
            await NoteCalls.addLine(
                api, actionId: actionId.uuidString.lowercased(), friendIds: ask.friends.map(\.id), text: text)
        }
        switch answer {
        case .saved: return .done
        case .refused("in_recently_deleted"): return .problem(ChatWords.todaysPageDeleted)
        case .refused, .failed: return .problem("Couldn't save that. Try again.")
        }
    }
}

/// How saving the Remember line ended.
enum RememberResult: Equatable {
    case done
    case problem(String)
}

/// The sheet, over Today.
struct RememberHost: View {
    let ask: RememberAsk
    let store: TodayStore
    @State private var line = ""
    /// The line's id, made once; a new one only when the words change after a try that failed, so a resend of the
    /// same words never saves twice and changed words are never answered with the old line.
    @State private var actionId = UUID()
    @State private var isSaving = false
    @State private var problem: String?

    var body: some View {
        RememberSheet(
            did: ask.did, question: ask.question, text: $line, placeholder: ask.placeholder,
            // "Nudge will bring it back at a good time." waits for F8's nudges from notes: until then it isn't true.
            hint: nil, problem: problem, isSaving: isSaving,
            onDone: save, onSkip: { store.sheet = nil }
        )
        .onChange(of: line) { _, typed in
            let fitted = RememberAsk.fitted(typed)
            if fitted != typed { line = fitted }
            if problem != nil {
                problem = nil
                actionId = UUID()
            }
        }
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        problem = nil
        Task {
            switch await store.remember(ask, line: line, actionId: actionId) {
            case .done:
                if case .remember(let open)? = store.sheet, open.bubbleId == ask.bubbleId { store.sheet = nil }
            case .problem(let words): problem = words
            }
            isSaving = false
        }
    }
}
