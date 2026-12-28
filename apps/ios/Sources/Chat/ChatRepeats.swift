import Foundation
import NudgeUI

/// How often a card in the chat repeats, changed by hand on the "How it repeats" tray (specs/016-repeats, rule 10).
extension ChatStore {
    /// The tray for `card`, opened on its day. On a card Nudge asks about it starts at Never, which is what it shows.
    func repeatEdit(_ card: ProposedCard) -> RepeatEdit {
        var pings = card.kind == .promise ? pingsOfEachDate(card) : card.pings
        // A promise starts today though its ping has passed; with that time the footer would say its next date.
        if card.kind == .promise, !pings.contains(where: isAhead) { pings = [] }
        let day = max(ownDay(card), today())
        return RepeatEdit(
            card.repeats?.pick, words: card.repeats?.pick?.words ?? "Never", day: day, startsOn: day,
            times: Set(pings.map(\.time)).sorted())
    }

    /// What the tray holds now: the card shows its pick at once, on the first day it comes on; only ✓ keeps it. Worked
    /// out from the card as it was, so a look at Every day and back to Every week leaves the day where it was.
    func pick(repeats: RepeatEdit) {
        guard edit?.part == .repeats, let before = edit?.before else { return }
        edit?.repeats = repeats
        change { card in
            card = before
            guard repeats.changed || before.needsRepeat else { return }
            card.needed.removeAll { $0 == "repeats" }
            card.repeats = .init(pick: repeats.pick)
            guard let pick = repeats.pick else {
                // A reminder that comes once can't ping in the past, though a repeat's first date could.
                if card.kind == .reminder { card.pings.removeAll { !isAhead($0) } }
                return
            }
            start(&card, pick, from: repeats.day)
        }
    }

    /// `card` repeating as `pick`, starting on the first day it comes on from `day`. Its pings go with the day, as each
    /// date has them; a reminder whose last ping has passed today starts on its next date, as the server starts it.
    func start(_ card: inout ProposedCard, _ pick: RepeatPick, from day: String) {
        let (was, asWas) = (ownDay(card), card.pings)
        func move(to first: String) {
            let days = ReminderCardPings.daysBefore(.init(day: was, time: ""), day: first)
            card.pings = asWas.map { .init(day: LocalDay.adding(days, to: $0.day), time: $0.time) }
            card.day = first
        }
        move(to: pick.first(from: day))
        if card.kind == .reminder, card.day == today(), !asWas.isEmpty, !card.pings.contains(where: isAhead) {
            move(to: pick.first(from: LocalDay.adding(1, to: today())))
        }
        if card.day != was { card.makeYours(.day) }
        card.needed.removeAll { $0 == "day" }
        card.repeats = .init(pick: pick)
        // It can't end before it starts.
        if let ends = pick.endsOn, let first = card.day, ends < first { card.repeats?.pick?.endsOn = nil }
    }

    /// The day on the card: its own, or a reminder's last ping's; today with neither.
    private func ownDay(_ card: ProposedCard) -> String { card.day ?? card.pings.map(\.day).max() ?? today() }
}
