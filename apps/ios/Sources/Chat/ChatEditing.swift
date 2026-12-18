import Foundation
import NudgeUI

/// Changing a promise card in the chat by hand (spec 010, "Changing a card by hand"): one part at a time, shown on the
/// card as you change it, then kept or put back. Nothing is saved: the card is still only proposed.
extension ChatStore {
    /// A part of a card being changed by hand.
    struct Edit: Equatable {
        let cardId: UUID
        let part: ChatPromisePart
        /// The card as it was, for ×.
        let before: ProposedCard

        /// The words and Details are typed in the chat's box; the day, the time and who are picked on a tray.
        var typed: Bool { part == .what || part == .details }
    }

    /// The card being changed, as it shows now.
    var editedCard: ProposedCard? { edit.flatMap { openPromise($0.cardId) } }

    /// Opens `part` of the card `id` to change by hand. Another open part is left first, as a tap outside it would
    /// leave it. Only a promise Nudge proposed and not saved, not while it's saving, and not while Nudge is answering
    /// (its answer could change the same card under your hands).
    func startEditing(_ id: UUID, _ part: ChatPromisePart) {
        guard !busy else { return }
        if let edit {
            guard edit.cardId != id || edit.part != part else { return }
            leave()
        }
        guard let card = openPromise(id), !saving.contains(id) else { return }
        edit = Edit(cardId: id, part: part, before: card)
        editWords = part == .details ? card.details : card.what
    }

    /// Words typed while the words or Details are open: they show on the card as they're typed. The words stop at 40,
    /// as when you type a promise (`WhatField.fitted`); the box is cut to match once the change lands (`fitBox`).
    func type(_ words: String) {
        guard let edit, edit.typed else { return }
        editWords = words
        change { card in
            if edit.part == .what { card.what = WhatField.fitted(words) } else { card.details = words }
        }
    }

    /// The box cut to what the card took, after typing past 40 (corrected after the change lands, not in the binding,
    /// so the field redraws with what's kept).
    func fitBox() {
        guard edit?.part == .what else { return }
        let fitted = WhatField.fitted(editWords)
        if fitted != editWords { editWords = fitted }
    }

    /// A day tapped on the day tray: the card shows it at once; only ✓ keeps it.
    func pick(day: String) {
        guard edit?.part == .day else { return }
        change { $0.day = day }
    }

    /// The time wheel turned ("19:30"), or "Remove the time" (nil).
    func pick(time: String?) {
        guard edit?.part == .time else { return }
        change { $0.time = time }
    }

    /// ✓, Return on the words, or (for the words and Details) a tap outside: the change stays on the card and glows.
    /// Words left empty get their old words back, as a promise needs words.
    func keepEdit() {
        guard let edit else { return }
        defer { finishEdit() }
        guard var card = openPromise(edit.cardId) else { return }
        card.what = card.what.trimmingCharacters(in: .whitespacesAndNewlines)
        card.details = card.details.trimmingCharacters(in: .whitespacesAndNewlines)
        if card.what.isEmpty { card.what = edit.before.what }
        // Words typed for a card Nudge needed them for: Promise it can wake.
        if !card.what.isEmpty { card.needed.removeAll { $0 == "what" } }
        if card.day != nil { card.needed.removeAll { $0 == "day" } }
        if card == edit.before {
            replace(edit.cardId, with: card)
        } else {
            handChanged(edit.cardId, from: edit.before, to: card)
        }
    }

    /// ×, or a tap on the chat while a tray is open: the card goes back as it was, with no glow.
    func putBack() {
        guard let edit else { return }
        replace(edit.cardId, with: edit.before)
        finishEdit()
    }

    /// A tap or drag on the chat above: the words and Details are kept; a tray's pick is put back, so a day tapped only
    /// to see what's on it is never kept by mistake.
    func leave() {
        guard let edit else { return }
        if edit.typed { keepEdit() } else { putBack() }
    }

    // MARK: Helpers

    private func openPromise(_ id: UUID) -> ProposedCard? {
        guard let item = items.first(where: { $0.id == id }), case .card(let card, nil) = item.body,
            card.kind == .promise
        else { return nil }
        return card
    }

    /// The card being changed, changed by `update`, shown at once.
    private func change(_ update: (inout ProposedCard) -> Void) {
        guard let edit, var card = openPromise(edit.cardId) else { return }
        update(&card)
        replace(edit.cardId, with: card)
    }

    private func finishEdit() {
        edit = nil
        editWords = ""
        keep()
    }
}
