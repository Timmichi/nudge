import NudgeUI
import SwiftUI

/// Under a No on a promise (frame `Sheet/check-in · after a No`): "Still want to call Priya?" with Pick a new day (the
/// next 7 days), Remind me (reminders come with F11, so it says Soon), Skip (picked unless changed), Did it another day
/// (the last 7 days) and, with a friend, a quiet "Priya cancelled" that takes the No back as not counting.
struct StillWantPicks: View {
    let row: CheckInRow
    let picked: StillWant
    let store: CheckInStore
    let today: String
    let friendName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            Text("Still want to \(Self.lowered(row.title))?").font(NudgeFont.label).foregroundStyle(NudgeColor.ink)
            HStack(spacing: 6) {
                pill("Pick a new day", isOn: isPickNewDay) { .pickNewDay(nil) }
                pill("Skip", isOn: picked == .skip) { .skip }
            }
            HStack(spacing: 6) {
                // Did it another day is a friend's part done on another day; the server takes it only with a friend
                // (/code-review).
                if row.friendId != nil {
                    pill("Did it another day", isOn: isDidItAnotherDay) { .didItAnotherDay(nil) }
                }
                pill("Remind me · Soon", isOn: picked == .remindMe) { .remindMe }
            }
            if let friendName {
                NudgeButton("\(friendName) cancelled", kind: .quiet) { store.stillWant[row.id] = .friendCancelled }
                    .accessibilityAddTraits(picked == .friendCancelled ? .isSelected : [])
                    .fixedSize()
            }
            switch picked {
            case .pickNewDay(let picked):
                DayTiles(selection: tiles(newDay: true, picked), days: DayTiles.week(after: today))
                if let friendName {
                    Text("Keep it this week and \(friendName) gets the pip back").font(NudgeFont.pillDetail)
                        .foregroundStyle(NudgeColor.inkSoft)
                }
            case .didItAnotherDay(let picked):
                DayTiles(
                    selection: tiles(newDay: false, picked), days: (0..<7).map { LocalDay.adding($0 - 6, to: today) })
            case .friendCancelled:
                Text("\(friendName ?? "They") cancelled · No penalty").font(NudgeFont.pillDetail)
                    .foregroundStyle(NudgeColor.inkSoft)
            case .remindMe, .skip:
                EmptyView()
            }
        }
        .padding(.top, NudgeSpace.xs)
    }

    private var isPickNewDay: Bool { if case .pickNewDay = picked { true } else { false } }
    private var isDidItAnotherDay: Bool { if case .didItAnotherDay = picked { true } else { false } }

    private func pill(_ title: String, isOn: Bool, _ choice: @escaping () -> StillWant) -> some View {
        ChoicePill(title, selected: isOn, size: .compact) {
            // Tapping the one already picked keeps its day.
            if !isOn { store.stillWant[row.id] = choice() }
        }
    }

    /// The day tiles' pick, kept in this row's choice: Pick a new day's, or Did it another day's.
    private func tiles(newDay: Bool, _ current: String?) -> Binding<String?> {
        Binding {
            current
        } set: { day in
            store.stillWant[row.id] = newDay ? .pickNewDay(day) : .didItAnotherDay(day)
        }
    }

    /// "Call Priya" → "call Priya".
    static func lowered(_ title: String) -> String { title.prefix(1).lowercased() + title.dropFirst() }
}
