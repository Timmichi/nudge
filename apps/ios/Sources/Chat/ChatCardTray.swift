import NudgeUI
import SwiftUI

/// The tray that picks a chat card's day, time, repeat or who, in the keyboard's place (spec 010, "Changing a card by
/// hand"): the bar says what's changing and what it was; × puts it back, ✓ keeps it. The card shows each pick at once.
struct ChatCardTray: View {
    let store: ChatStore
    let edit: ChatStore.Edit
    let card: ProposedCard
    /// What's already on each day, for the day picker; empty until read.
    let plans: [String: [PromiseItem]]
    let friends: FriendsStore
    let photos: ContactPhotos
    /// The whole tray's height: what it covers (the chips, the box and the keyboard).
    let height: CGFloat
    let cancel: () -> Void
    let keep: () -> Void

    var body: some View {
        if let repeats = edit.repeats {
            // Read as it is now, not as it was drawn, since the server's words arrive late. It's gone from the store as
            // the tray slides away.
            let live = Binding {
                store.edit?.repeats ?? repeats
            } set: {
                store.pick(repeats: $0)
            }
            RepeatTray(edit: live, api: store.api, height: height, cancel: cancel, keep: keep)
                // Another card's tray reads its own words, even when both repeat the same way.
                .id(edit.cardId)
        } else {
            PickerTray(title: title, detail: detail, height: height, cancel: cancel, keep: keep) {
                switch edit.part {
                case .day: day
                case .time: time
                default: who
                }
            }
        }
    }

    // MARK: The bar's words

    private var title: String {
        switch edit.part {
        case .day: "Changing the day"
        case .time: edit.before.time == nil ? "Adding a time" : "Changing the time"
        default: "Changing who it's for"
        }
    }

    /// "Sat, Dec 19 · was Fri, Dec 18", "Was 7:00 PM", "Was Noah", "Nobody picked yet", or "A guess from “this weekend”".
    private var detail: String {
        if let guess = Self.guessLine(edit, now: card) { return guess }
        switch edit.part {
        case .day:
            guard let before = edit.before.day else { return card.day.map(Self.dayWords) ?? "Pick a day" }
            guard let now = card.day, now != before else { return "Was \(Self.dayWords(before))" }
            return "\(Self.dayWords(now)) · was \(Self.dayWords(before))"
        case .time:
            guard let before = edit.before.time else { return card.time.map(PromiseItem.clock) ?? "Optional" }
            return "Was \(PromiseItem.clock(before))"
        default:
            return Self.whoLine(before: edit.before, now: card, name: store.name)
        }
    }

    /// "Was Noah"; with nobody on the card before, who you've picked, or "Nobody picked yet".
    static func whoLine(before: ProposedCard, now card: ProposedCard, name: (String) -> String) -> String {
        func people(_ card: ProposedCard) -> [String] { card.friendIds.map(name) + card.unknownNames }
        let was = people(before)
        guard was.isEmpty else { return "Was \(PromiseItem.joined(was))" }
        let picked = people(card)
        return picked.isEmpty ? "Nobody picked yet" : PromiseItem.joined(picked)
    }

    /// "A guess from “this weekend”" (spec 010, "A guessed day or time"), while the tray still shows the day or time
    /// Nudge guessed; nil once you've picked another, or when it wasn't a guess. The day itself is on the card, so the
    /// line stays short enough for one line on a 375-point-wide iPhone.
    static func guessLine(_ edit: ChatStore.Edit, now card: ProposedCard) -> String? {
        switch edit.part {
        case .day:
            guard let words = edit.before.guessed?.day, let day = edit.before.day, card.day == day else { return nil }
            return "A guess from “\(words)”"
        case .time:
            guard let words = edit.before.guessed?.time, let time = edit.before.time, card.time == time else {
                return nil
            }
            return "A guess from “\(words)”"
        default: return nil
        }
    }

    private static func dayWords(_ day: String) -> String {
        LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    // MARK: The pickers

    /// The day picker, opened on the week of the card's day, with who's already on each day. As with the time, what it
    /// shows is the pick: a card with no day shows today, so ✓ keeps today (from /code-review).
    private var day: some View {
        DayPicker(
            selection: Binding {
                card.day ?? store.today()
            } set: {
                store.pick(day: $0)
            }, today: store.today(),
            plans: plans.mapValues { day in
                day.map { DayPicker.Plan(id: $0.id, people: people($0.openFriends), title: $0.titleWithTime) }
            }, startsOnWeek: true
        )
        .onAppear { if card.day == nil { store.pick(day: store.today()) } }
    }

    /// The time wheel, as on the promise sheet: what it shows is the time; "Remove the time" is how to have none.
    private var time: some View {
        VStack(spacing: 0) {
            DatePicker("Time", selection: wheel, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity)
            NudgeButton("Remove the time", kind: .quiet) { store.pick(time: nil) }
                .disabled(card.time == nil)
        }
        .onAppear { if card.time == nil { store.pick(time: Self.wheelStart) } }
    }

    private static let wheelStart = "18:00"

    private var wheel: Binding<Date> {
        Binding {
            var parts = (card.time ?? Self.wheelStart).split(separator: ":").compactMap { Int($0) }
            if parts.count != 2 { parts = [18, 0] }
            return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: .now) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            store.pick(time: String(format: "%02d:%02d", parts.hour ?? 18, parts.minute ?? 0))
        }
    }

    /// The New promise sheet's faces and line, and "Remove the name" when the words still name a friend taken off.
    private var who: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            // Read from the card, so the faces stay as the tray slides away.
            NewPromiseWho(
                who: WhoPick(picked: card.friendIds), typed: "", people: whoCanBeOnIt, friends: friends.state,
                photos: photos, canType: false
            ) {
                store.tapFace($0)
            }
            if !store.namesLeftInWords.isEmpty { RemoveTheName { store.removeNamesFromWords() } }
        }
    }

    /// Your friends, and anyone on the card the list lacks.
    private var whoCanBeOnIt: [NewPromiseWho.Person] {
        let listed = friends.all.map {
            NewPromiseWho.Person(id: $0.id, name: $0.name, fullName: $0.fullName, contactId: $0.contactId)
        }
        let missing = (edit.before.friendIds + card.friendIds).filter { id in !listed.contains { $0.id == id } }
        return Array(Set(missing)).sorted().map {
            NewPromiseWho.Person(id: $0, name: store.name($0), fullName: store.name($0), contactId: nil)
        } + listed
    }

    private func people(_ friends: [PromiseItem.Friend]) -> [Bubble.Person] {
        friends.map {
            Bubble.Person(name: $0.shortName, shortName: $0.shortName, photo: photos.photo(for: $0.contactId))
        }
    }
}
