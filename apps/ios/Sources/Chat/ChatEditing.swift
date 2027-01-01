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
        /// What the "How it repeats" tray holds, while that part is open.
        var repeats: RepeatEdit? = nil

        /// The words and Details are typed in the chat's box; the day, the time, the repeat and who are picked on a tray.
        var typed: Bool { part == .what || part == .details }
    }

    /// The card being changed, as it shows now.
    var editedCard: ProposedCard? { edit.flatMap { openCard($0.cardId, for: $0.part) } }

    /// Opens `part` of the card `id` to change by hand. Another open part is left first, as a tap outside it would
    /// leave it. Only a promise Nudge proposed and not saved (or how its reminder repeats), not while it's saving, and
    /// not while Nudge is answering (its answer could change the same card under your hands).
    func startEditing(_ id: UUID, _ part: ChatPromisePart) {
        guard !busy else { return }
        if let edit {
            guard edit.cardId != id || edit.part != part else { return }
            leave()
        }
        guard let card = openCard(id, for: part), !saving.contains(id) else { return }
        edit = Edit(cardId: id, part: part, before: card)
        if part == .repeats { pick(repeats: repeatEdit(card)) }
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

    /// A day tapped on the day tray: the card shows it at once; only ✓ keeps it. A repeat starts there: Every week goes
    /// with the day, and Custom's days stay.
    func pick(day: String) {
        guard let edit, edit.part == .day else { return }
        change { card in
            if let was = edit.before.day,
                let pick = RepeatPicker.pick(edit.before.repeats?.pick, day: was, movedTo: day)
            {
                card = edit.before
                start(&card, pick, from: day)
            } else {
                card.day = day
            }
            card.makeYours(.day)
        }
    }

    /// The time wheel turned ("19:30"), or "Remove the time" (nil).
    func pick(time: String?) {
        guard edit?.part == .time else { return }
        change { card in
            card.time = time
            card.makeYours(.time)
        }
    }

    /// Morning, Afternoon or Evening tapped on the card: that is the change, with no tray, and the picked one tapped
    /// again comes off. An open part is left first, as any tap outside it does.
    func pick(part: DayPart, on id: UUID) {
        guard !busy, !saving.contains(id) else { return }
        leave()
        guard let before = openPromise(id) else { return }
        var card = before
        card.partOfDay = before.partOfDay == part ? nil : part
        card.makeYours(.time)
        handChanged(id, from: before, to: card)
    }

    /// Who's on the card while the who tray is open, by the New promise sheet's rules.
    var who: WhoPick? {
        guard edit?.part == .friends, let card = editedCard else { return nil }
        return WhoPick(picked: card.friendIds)
    }

    /// A face tapped on the who tray: added or taken off by the New promise sheet's rules (1 to 5 friends).
    /// Nobody picked asks "Who's it for?" and Promise it waits. Picking anyone answers "Who is Lily?" too.
    func tapFace(_ id: String) {
        guard var who else { return }
        let before = who
        who.tap(id)
        // A tap the rules refuse (a sixth friend) changes nothing, "Who is Lily?" included.
        guard who != before else { return }
        change { card in
            card.friendIds = who.friendIds
            card.unknownNames = []
            card.needed.removeAll { $0 == "friends" }
            if who.choosing { card.needed.append("friends") }
        }
    }

    /// The names on the card `id` that "Add Lily" offers to add as friends (spec 010, "Adding a friend from "Who is
    /// Lily?""): not a name in `friends`, which asks "Which Sam do you mean?". A name on two cards is offered once, on
    /// the first.
    /// shortcut: a nickname two friends could have ("Mike", with two Michaels) is offered too, until the server says which
    /// names it was torn on.
    func namesToAdd(on id: UUID, friends: [String]) -> [String] {
        guard case .card(let card, nil) = todays.first(where: { $0.id == id })?.body else { return [] }
        return card.unknownNames.filter { name in
            cards(asking: name).first?.id == id
                && !friends.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
        }
    }

    /// The friend added for `name`: they're on every card that asked who that is.
    func added(_ friendId: String, for name: String) {
        for (id, before) in cards(asking: name) {
            var card = before
            card.unknownNames.removeAll { $0.caseInsensitiveCompare(name) == .orderedSame }
            if !card.friendIds.contains(friendId) { card.friendIds.append(friendId) }
            card.needed.removeAll { $0 == "friends" }
            handChanged(id, from: before, to: card)
        }
    }

    /// Today's cards not saved or turned down that ask who `name` is, with room for one more friend.
    private func cards(asking name: String) -> [(id: UUID, card: ProposedCard)] {
        todays.compactMap { item in
            guard case .card(let card, nil) = item.body, card.notNow != true, card.friendIds.count < FriendPicker.most,
                card.unknownNames.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame })
            else { return nil }
            return (item.id, card)
        }
    }

    /// The friends taken off whose names the words still say: "Remove the name" offers to take them out.
    var namesLeftInWords: [String] {
        guard let edit, edit.part == .friends, let card = editedCard else { return [] }
        let removed = edit.before.friendIds.filter { !card.friendIds.contains($0) }.map(name)
        return removed.filter { WhatField.namesFound(in: card.what, names: [$0]) }
    }

    /// "Remove the name": the friends taken off leave the words too.
    func removeNamesFromWords() {
        let names = namesLeftInWords
        guard !names.isEmpty else { return }
        change { $0.what = WhatField.removingNames(names, from: $0.what) }
    }

    /// Counts as picked from its menu: picking is the change, with no tray (spec 010, as on the New promise sheet).
    func pick(countsAs kind: CountsAs, on id: UUID) {
        guard edit == nil, !saving.contains(id), let before = openPromise(id), before.kindOfPromise != kind else {
            return
        }
        var card = before
        card.countsAs = kind.rawValue
        handChanged(id, from: before, to: card)
    }

    /// ✓, Return on the words, or (for the words and Details) a tap outside: the change stays on the card and glows.
    /// Words left empty get their old words back, as a promise needs words.
    func keepEdit() {
        guard let edit else { return }
        defer { finishEdit() }
        guard var card = openCard(edit.cardId, for: edit.part) else { return }
        card.what = card.what.trimmingCharacters(in: .whitespacesAndNewlines)
        card.details = card.details.trimmingCharacters(in: .whitespacesAndNewlines)
        if card.what.isEmpty { card.what = edit.before.what }
        // Words typed for a card Nudge needed them for: Promise it can wake.
        if !card.what.isEmpty { card.needed.removeAll { $0 == "what" } }
        if card.day != nil { card.needed.removeAll { $0 == "day" } }
        // ✓ on the day or time Nudge guessed: it's yours now, and the "?" goes.
        card.makeYours(edit.part)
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

    /// The card whose missing time Nudge's line `lineId` offers to add ("Add a time?"), if any: the first card of the
    /// line's answer, right under it, while it's a promise not saved, with no time of day and nothing Nudge still needs. At
    /// most one offer, and none when every part is filled. Once that card has moved down under a later line, the next
    /// card up here gets no offer of its own; a card that moved down here does, whatever its place was in the answer it
    /// came from (from /code-review).
    func timeOffer(after lineId: UUID) -> UUID? {
        guard let line = todays.firstIndex(where: { $0.id == lineId }), case .nudge(_, true, _) = items[line].body,
            items.indices.contains(line + 1), case .card(let card, nil) = items[line + 1].body,
            items[line + 1].proposed.map({ $0.place == 0 || $0.actionId != items[line].actionId }) ?? true,
            card.kind == .promise, card.when == nil,
            // Nudge is already asking for a part it must have: that shows Needed, and no second question.
            card.needed.isEmpty, !card.needsFriend
        else { return nil }
        return items[line + 1].id
    }

    /// Whether `card` is still right under Nudge's line `lineId`, not moved down under a later one.
    func isUnder(_ lineId: UUID, card: UUID) -> Bool {
        guard let line = items.firstIndex(where: { $0.id == lineId }) else { return false }
        return items.indices.contains(line + 1) && items[line + 1].id == card
    }

    /// The card under "Here's a plan." while it has no day: the line offers "Which day works?" (spec 010, item 7).
    func dayOffer(after lineId: UUID) -> UUID? {
        guard let line = todays.firstIndex(where: { $0.id == lineId }),
            case .nudge(ChatWords.plan, false, _) = items[line].body,
            items.indices.contains(line + 1), case .card(let card, nil) = items[line + 1].body, card.day == nil
        else { return nil }
        return items[line + 1].id
    }

    // MARK: Helpers

    private func openPromise(_ id: UUID) -> ProposedCard? { openCard(id, for: nil) }

    /// The card `id` while `part` of it can change by hand: any part of a promise, and how a reminder repeats.
    private func openCard(_ id: UUID, for part: ChatPromisePart?) -> ProposedCard? {
        guard let item = items.first(where: { $0.id == id }), case .card(let card, nil) = item.body,
            card.kind == .promise || (card.kind == .reminder && part == .repeats)
        else { return nil }
        return card
    }

    /// The card being changed, changed by `update`, shown at once.
    func change(_ update: (inout ProposedCard) -> Void) {
        guard let edit, var card = openCard(edit.cardId, for: edit.part) else { return }
        update(&card)
        replace(edit.cardId, with: card)
    }

    private func finishEdit() {
        edit = nil
        editWords = ""
        keep()
    }
}
