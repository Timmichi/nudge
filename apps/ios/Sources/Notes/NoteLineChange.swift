import Foundation
import NudgeUI

/// One line changed from its menus (PATCH /v1/notes/lines/:id): tags added or removed, a "Sam?" or "Who?" answered,
/// the Me tag, or a date confirmed, moved or removed. Read into the generated body with a JSON round trip, as
/// `NotePage` is, so it stays short.
struct NoteLineChange: Encodable, Equatable {
    struct Tags: Encodable, Equatable {
        var add: [String]?
        var remove: [String]?
    }

    /// The "Sam?" or "Who?" by its words, and the friend picked or "not_a_friend".
    struct Who: Encodable, Equatable {
        let said: String
        let answer: String
    }

    struct LineDate: Encodable, Equatable {
        enum To: Encodable, Equatable {
            case confirm
            case remove
            case on(String)

            func encode(to encoder: any Encoder) throws {
                switch self {
                case .confirm: try "confirm".encode(to: encoder)
                case .remove: try "remove".encode(to: encoder)
                case .on(let day): try ["on": day].encode(to: encoder)
                }
            }
        }

        /// The date's place in the line as the API counts it: 1 or 2.
        let place: Int
        let to: To
    }

    var tags: Tags?
    var who: Who?
    /// "you" or "removed".
    var me: String?
    var date: LineDate?

    var body: Operations.changeNoteLine.Input.Body.jsonPayload {
        get throws {
            try JSONDecoder().decode(
                Operations.changeNoteLine.Input.Body.jsonPayload.self, from: JSONEncoder().encode(self))
        }
    }
}

extension NotePage.Line {
    /// What a tap in one of the line's menus asks for: a change to send, or a tray to pick from first.
    enum Ask: Equatable {
        case send(NoteLineChange)
        /// The friend tray: a friend or Me, in place of the tag (a tag id) or added.
        case pickWho(replacing: String?)
        /// The friend tray for a "Who?" with no friend to guess, by its words.
        case pickAnswer(said: String)
        /// The day tray, for the date at this place (1 or 2).
        case pickDay(place: Int)
    }

    /// Tag ids as `NoteChips` gives them to `NoteLine`: a friend's id, "me", or "unsure:" and the words.
    static func unsureTag(_ said: String) -> String { "unsure:\(said)" }

    /// - Parameter offered: each "Sam?"'s friends by its words, as its menu shows them. A friend the phone's friends
    ///   list doesn't have yet isn't shown, so a pick's place counts only these.
    func ask(_ action: NoteLineAction, offered: [String: [String]] = [:]) -> Ask? {
        switch action {
        case .remove(let tag): return .send(removing(tag))
        case .change(let tag): return .pickWho(replacing: tag)
        case .add: return .pickWho(replacing: nil)
        case .answer(let tag):
            // Gone when a save just changed the line's words: Nudge asks again once it has read them.
            return unsure.first { Self.unsureTag($0.said) == tag && $0.friendIds.isEmpty }.map {
                .pickAnswer(said: $0.said)
            }
        case .pick(let tag, let index):
            guard let said = said(tag), let choices = offered[said], choices.indices.contains(index) else { return nil }
            return .send(NoteLineChange(who: .init(said: said, answer: choices[index])))
        case .confirmDate(let shown):
            return place(shown).map { .send(NoteLineChange(date: .init(place: $0, to: .confirm))) }
        case .noDate(let shown): return place(shown).map { .send(NoteLineChange(date: .init(place: $0, to: .remove))) }
        case .pickDate(let shown): return place(shown).map { .pickDay(place: $0) }
        case .split: return nil
        }
    }

    /// `NoteLine` numbers its date chips 0 and 1 as shown; the API numbers a date by its place in the line, 1 or 2.
    /// With the first date removed, the one chip shown is place 2.
    func place(_ shown: Int) -> Int? {
        let places = dates.map(\.place).sorted().prefix(2)
        return places.indices.contains(shown) ? places[shown] : nil
    }

    /// Picked in the friend tray: Me or a friend's id, in place of `replacing` or added. Nil when nothing changes.
    func picked(_ who: String, replacing: String?) -> NoteLineChange? {
        guard who != replacing else { return nil }
        if let said = replacing.flatMap(said) {
            // Someone else… on a "Who?", or one with no guess: that friend or Not a friend answers it. Me answers Not a
            // friend and tags the line Me.
            guard who == "me" else { return NoteLineChange(who: .init(said: said, answer: who)) }
            return NoteLineChange(who: .init(said: said, answer: "not_a_friend"), me: "you")
        }
        var change = replacing.map(removing) ?? NoteLineChange()
        if who == "me" {
            change.me = "you"
        } else {
            change.tags = .init(add: [who], remove: change.tags?.remove)
        }
        return change
    }

    /// The same, a moment later: the dates as they were on the chips (`shown`) are found again, since a save numbers them
    /// anew. One chip stands for every date on the line that reads the same.
    func asks(_ action: NoteLineAction, offered: [String: [String]], shown: [String]) -> [Ask] {
        func each(_ chip: Int, _ action: (Int) -> NoteLineAction) -> [Ask] {
            guard shown.indices.contains(chip) else { return [] }
            return dates.sorted { $0.place < $1.place }.enumerated().filter { $1.shown == shown[chip] }
                .compactMap { ask(action($0.offset)) }
        }
        switch action {
        case .confirmDate(let chip): return each(chip) { .confirmDate($0) }
        case .noDate(let chip): return each(chip) { .noDate($0) }
        case .pickDate(let chip): return each(chip) { .pickDate($0) }
        default: return ask(action, offered: offered).map { [$0] } ?? []
        }
    }

    private func removing(_ tag: String) -> NoteLineChange {
        if tag == "me" { return NoteLineChange(me: "removed") }
        if let said = said(tag) { return NoteLineChange(who: .init(said: said, answer: "not_a_friend")) }
        return NoteLineChange(tags: .init(remove: [tag]))
    }

    private func said(_ tag: String) -> String? {
        tag.hasPrefix("unsure:") ? String(tag.dropFirst("unsure:".count)) : nil
    }
}
