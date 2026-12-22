import NudgeUI
import SwiftUI

/// Under a No on a promise (frames `Sheet/check-in · after a No`, `· did it another day`): "Still want to call Priya?"
/// with Pick a new day (the next 7 days), Remind me, Skip (the plain No), Did it another day (the last 7 days) and,
/// with a friend, a quiet "Priya cancelled". Each saves on its own tap and replaces the answer before it; a pick that
/// needs a day saves when the day is tapped.
struct StillWantPicks: View {
    let row: CheckInRow
    let picked: StillWant
    let store: CheckInStore
    let today: String
    let friendName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            Text(Self.question(row)).font(NudgeFont.label).foregroundStyle(NudgeColor.ink)
            HStack(spacing: 6) {
                pill("Pick a new day", isOn: isPickNewDay, .pickNewDay(nil))
                pill("Remind me", isOn: picked == .remindMe, .remindMe)
                pill("Skip", isOn: picked == .skip, .skip)
            }
            HStack(spacing: 6) {
                // Did it another day and "Priya cancelled" are a friend's part; the server takes them only with a
                // friend (/code-review).
                if row.friendId != nil {
                    pill("Did it another day", isOn: isDidItAnotherDay, .didItAnotherDay(nil))
                }
                Spacer(minLength: 0)
                if let friendName {
                    NudgeButton("\(friendName) cancelled", kind: .quiet) {
                        store.pick(then: .friendCancelled, for: row)
                    }
                    .accessibilityAddTraits(picked == .friendCancelled ? .isSelected : [])
                    .fixedSize()
                }
            }
            switch picked {
            case .pickNewDay(let day):
                DayTiles(selection: tiles(day, { .pickNewDay($0) }), days: DayTiles.week(after: today))
            case .didItAnotherDay(let day):
                DayTiles(
                    selection: tiles(day, { .didItAnotherDay($0) }),
                    days: (0..<7).map { LocalDay.adding($0 - 6, to: today) })
            case .friendCancelled, .remindMe, .skip:
                EmptyView()
            }
        }
        .padding(.top, NudgeSpace.xs)
    }

    private var isPickNewDay: Bool { if case .pickNewDay = picked { true } else { false } }
    private var isDidItAnotherDay: Bool { if case .didItAnotherDay = picked { true } else { false } }

    private func pill(_ title: String, isOn: Bool, _ choice: StillWant) -> some View {
        ChoicePill(title, selected: isOn, size: .compact) {
            // Tapping the one already picked keeps its day.
            if !isOn { store.pick(then: choice, for: row) }
        }
    }

    /// The day tiles' pick: tapping a day saves it.
    private func tiles(_ current: String?, _ choice: @escaping (String) -> StillWant) -> Binding<String?> {
        Binding {
            current
        } set: { day in
            if let day { store.pick(then: choice(day), for: row) }
        }
    }

    /// "Call Priya" → "call Priya".
    /// The server's question, or one from the title when it sent none.
    static func question(_ row: CheckInRow) -> String {
        row.stillWant ?? "Still want to \(row.title.prefix(1).lowercased() + row.title.dropFirst())?"
    }
}
