import Combine
import NudgeUI
import SwiftUI

/// "We caught up" from a friend's menu (spec F4, "What you can do" 7; board "Exploring · F4 promises", Round 2 e,
/// option B): what you did, anything to remember, and when (today, or "Earlier?" for the six days before). No stars
/// while choosing; they show in the done pill once it's saved.
struct CaughtUpSheet: View {
    let friend: FriendItem
    let photo: Image?
    let store: FriendsStore
    /// What was saved, before the sheet closes: the Friends list shows its done pill.
    let saved: (FriendsStore.CaughtUp) -> Void
    let close: () -> Void
    /// Made once per sheet, so Save after a failed try sends the same id and never makes a second catch-up.
    @State private var id = UUID()
    @State private var kind: CountsAs?
    @State private var remember = ""
    @FocusState private var rememberTyping: Bool
    /// The day it happened, "YYYY-MM-DD"; nil is today.
    @State private var day: String?
    /// The week as tiles, worked out when "Earlier?" opens; nil until then.
    @State private var week: [Day]?
    @State private var isSaving = false
    /// A try went out and its answer didn't come back. It may have been saved, so what was sent stays as it was and
    /// Save sends the same again.
    @State private var failed = false

    var body: some View {
        NudgeSheet(eyebrow: "We caught up") {
            PersonChip(
                [Bubble.Person(name: friend.initialsName, shortName: friend.name, photo: photo)], size: .card)
            Text("What did you do?").font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
            Group {
                CountsAsChips(selection: $kind)
                // A few lines as it wraps, then it scrolls, as Welcome back's note does (`RememberField`).
                NudgeField("Anything to remember about \(plainName(friend.name))?") {
                    VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                        TextField("Optional", text: $remember, axis: .vertical).lineLimit(1...4)
                            .submitLabel(.done).focused($rememberTyping)
                            .accessibilityIdentifier("caught-up-remember")
                            .limited($remember, to: .details)
                            // Its ✓ key puts the keyboard away, as when it was one line; pasted lines stay.
                            .onChange(of: remember) { old, typed in
                                guard let kept = TypedChange.withoutReturn(from: old, to: typed) else { return }
                                remember = TypedLimit.details.fitted(kept, from: old)
                                rememberTyping = false
                            }
                        LimitCounter(text: remember, limit: .details)
                    }
                }
                when
            }
            // Locked while saving, so what's saved is what's shown.
            .disabled(isSaving || failed)
            if failed {
                Text("Couldn't save that. Try again.").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
            }
        } footer: {
            NudgeButton(
                kind == nil ? "Pick what you did" : "Save", systemImage: kind == nil ? nil : "checkmark",
                isLoading: isSaving, action: save
            )
            .disabled(kind == nil)
            NudgeButton("Cancel", kind: .quiet, action: close).disabled(isSaving)
        }
        .nudgeSheetStaysOpen(isSaving)
        // After midnight "Yesterday" is another day: work the week out again, keeping a choice still in it.
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) {
            _ in
            guard week != nil, !failed else { return }
            let fresh = Self.days()
            week = fresh
            if !fresh.contains(where: { $0.sent == day }) { day = nil }
        }
    }

    /// Today, until "Earlier?" opens the week as tiles.
    @ViewBuilder private var when: some View {
        if let week {
            VStack(alignment: .leading, spacing: NudgeSpace.s) {
                Text("When").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: NudgeSpace.s), count: 3),
                    spacing: NudgeSpace.s
                ) {
                    ForEach(week, id: \.words) { option in
                        ChoicePill(option.words, selected: day == option.sent) { day = option.sent }
                    }
                }
            }
        } else {
            NudgeField("When") {
                HStack {
                    Text("Today")
                    Spacer(minLength: NudgeSpace.s)
                    NudgeButton("Earlier?", kind: .quiet) { week = Self.days() }
                }
            }
        }
    }

    private func save() {
        guard let kind, !isSaving else { return }
        isSaving = true
        failed = false
        Task {
            if let made = await store.caughtUp(friend.id, id: id, countsAs: kind, remember: remember, day: day) {
                saved(made)
                close()
            } else {
                failed = true
            }
            isSaving = false
        }
    }

    /// A day you can pick: its words on the tile and what's sent (nil for today, which the server fills in).
    struct Day: Equatable {
        let words: String
        let sent: String?
    }

    /// Today and the six days before ("Today", "Yesterday", "Mon 7" …), newest first. `earliest` ("YYYY-MM-DD", the
    /// day the friend was added) leaves out the days before it; the API doesn't send that day yet, so it's nil for now.
    /// Gregorian, in the phone's time zone, which HomeView sends as your account's each time Nudge comes to the front.
    static func days(from today: Date = .now, earliest: String? = nil) -> [Day] {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = .current
        let short = DateFormatter()
        short.calendar = gregorian
        short.timeZone = .current
        short.locale = Locale(identifier: "en_US_POSIX")
        short.dateFormat = "EEE d"
        return (0...6).compactMap { back in
            guard let date = gregorian.date(byAdding: .day, value: -back, to: today),
                let sent = BreakSheet.until(-back, from: today)
            else { return nil }
            if let earliest, sent < earliest { return nil }
            let words = back == 0 ? "Today" : back == 1 ? "Yesterday" : short.string(from: date)
            return Day(words: words, sent: back == 0 ? nil : sent)
        }
    }
}
