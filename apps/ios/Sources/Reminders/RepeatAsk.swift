import Foundation
import NudgeUI
import SwiftUI

/// "Also promise it?", asked once right after a repeating reminder about a friend is saved (spec 008, "Reminders and
/// repeating"; Tim, 2026-12-26): a yes promises every date. A one-off is asked on Today instead (`PromiseQuestion`).
struct RepeatAsk {
    /// The promise's repeat is made with this, so sending it twice makes one.
    let id = UUID().uuidString.lowercased()
    let reminder: ReminderItem
    let regularId: String
    let friend: FriendItem
    let ask: PromiseAsk
    let repeats: Components.Schemas.RepeatInput

    init?(_ reminder: ReminderItem, repeats: Components.Schemas.RepeatInput, friend: FriendItem?) {
        guard let friend, let regularId = reminder.regularId, let ask = PromiseAsk(about: reminder, friend: friend)
        else { return nil }
        (self.reminder, self.regularId, self.friend, self.ask, self.repeats) = (
            reminder, regularId, friend, ask, repeats
        )
    }

    /// "every Sunday".
    private var every: String { reminder.repeats.map(RepeatQuestion.every) ?? "every time" }

    /// "Reminder saved: Call Mom, every Sunday".
    var saved: String {
        let says = Self.saysEvery(reminder.what)
        return "Reminder saved: \(reminder.what)" + (says ? "" : ", \(every)")
    }

    /// "Promise to call Mom every Sunday", "Promise coffee with Sam every Tuesday".
    var promise: String {
        let first = ask.text.prefix { !$0.isWhitespace }
        let isPlan = Self.plans.contains(first.lowercased())
        let words = first.lowercased() + ask.text.dropFirst(first.count)
        return "Promise \(isPlan ? "" : "to ")\(words)" + (Self.saysEvery(ask.text) ? "" : " \(every)")
    }

    /// "Kept Sundays earn 30 stars instead of 20, after the first day. A missed one can put your flame out." The first
    /// day has no Kept your word only when it's the day you set it up.
    func stakes(today: String) -> String {
        let stars = ask.countsAs.stars
        let kept =
            reminder.repeats.flatMap(StopRepeatingSheet.weekday).map { "Kept \($0)s earn" } ?? "Each kept one earns"
        let after = isOn(today) ? ", after the first day" : ""
        return "\(kept) \(stars + CountsAs.keptYourWord) stars instead of \(stars)\(after). "
            + "A missed one can put your flame out."
    }

    /// Whether one of its dates is `today`.
    private func isOn(_ today: String) -> Bool {
        guard repeats.startsOn <= today, reminder.day.map({ $0 <= today }) ?? true else { return false }
        return repeats.weekdays?.contains(LocalDay.weekday(today)) ?? true
    }

    private static func saysEvery(_ words: String) -> Bool {
        words.lowercased().split { !$0.isLetter }.contains("every")
    }

    /// Words for a plan, which you promise without "to".
    private static let plans: Set<String> = [
        "breakfast", "brunch", "lunch", "dinner", "coffee", "drinks", "movie", "movies",
    ]
}

extension CountsAs {
    /// The stars doing it earns (spec 008, "Stars"), shown before the server answers with what it paid.
    var stars: Int {
        switch self {
        case .text, .thinkOfThem: 10
        case .call, .play: 20
        case .give, .help, .meetUp: 40
        }
    }

    /// Kept your word, the same for every kind.
    static let keptYourWord = 10
}

extension TodayStore {
    /// Promise it: every date is promised. In place of the reminder, as a one-off's is, unless the reminder is for
    /// getting something ("Pick up Sam's lunch"), which stays.
    func promiseEvery(_ asked: RepeatAsk) async {
        let instead = asked.ask.kind == .instead
        let day = asked.reminder.day ?? asked.repeats.startsOn
        let fields = PromiseCalls.Fields(
            text: asked.ask.text, details: asked.ask.details, countsAs: asked.ask.countsAs, day: day, time: nil,
            place: "", friendIds: [asked.friend.id])
        let pings = asked.reminder.pings
        // It pings as the reminder did; one that stays does that itself.
        let remind = (instead && !pings.isEmpty ? NewReminder.pings(pings) : .off).forEveryDate(day)
        var ending: Task<Void, Never>?
        await save("Promise every date", hiding: nil, bubble: asked.id) { [api] in
            await RegularCalls.make(
                api, actionId: asked.id, fields, repeats: asked.repeats, remind: remind, fromBubbleId: nil)
        } then: { [weak self] _ in
            self?.show(.note("Promised", detail: asked.promised, sentence: true))
            if instead { ending = Task { await self?.endPromised(asked.regularId) } }
        }
        await ending?.value
    }

    /// The reminder the promise takes the place of goes. A save of its own: by now the promise is made, so "Couldn't
    /// save" and its Try again are only about this.
    private func endPromised(_ regularId: String) async {
        let row = board?.reminders.first { $0.regularId == regularId }?.id
        await save("End a promised reminder", hiding: row, bubble: Self.repeating(regularId)) {
            [api] () -> Saving.Answer<Saving.Saved> in
            let ended = await RegularCalls.end(api, id: regularId)
            // Deleted on another phone meanwhile: gone either way.
            if case .refused("not_found") = ended { return .saved(.init()) }
            return ended
        } then: { _ in
        }
    }
}

extension RepeatAsk {
    /// The pill: "Call Mom, every Sunday".
    var promised: String { ask.text + (Self.saysEvery(ask.text) ? "" : ", \(every)") }
}

/// The question itself (board "Also promise it?"). Closed without an answer, the reminder stays.
struct RepeatAskSheet: View {
    let asked: RepeatAsk
    let store: TodayStore
    let photos: ContactPhotos

    var body: some View {
        let today = store.board?.days.first?.date ?? NudgeDay.of(.now)
        NudgeSheet {
            VStack(alignment: .leading, spacing: NudgeSpace.l) {
                SavedLine(asked.saved)
                FriendSheetTop(
                    "Also promise it?", detail: asked.promise, name: asked.friend.initialsName,
                    photo: photos.photo(for: asked.friend.contactId))
                FlameNote(asked.stakes(today: today), days: 1)
            }
        } footer: {
            NudgeButton("Promise it") {
                store.sheet = nil
                Task { await store.promiseEvery(asked) }
            }
            NudgeButton("Keep as a reminder", kind: .choice) { store.sheet = nil }
        }
    }
}

/// A green tick and what was just saved, over the question it brings.
struct SavedLine: View {
    let words: String
    let detail: String?

    init(_ words: String, detail: String? = nil) {
        self.words = words
        self.detail = detail
    }

    var body: some View {
        HStack(spacing: NudgeSpace.m) {
            Image(systemName: "checkmark.circle.fill").font(NudgeFont.display(24, relativeTo: .title3))
                .foregroundStyle(NudgeColor.onFill, NudgeColor.swipeDone).accessibilityHidden(true)
            Text("\(Text(words).fontWeight(.semibold))\(detail.map { "  \($0)" } ?? "")")
                .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
