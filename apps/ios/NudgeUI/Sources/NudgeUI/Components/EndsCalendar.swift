import SwiftUI

/// Picks when a repeat ends: a day on a month, or Never (`specs/016-repeats/spec.md`, rule 1; board "Exploring ·
/// repeats and new day, no date strips", frame 4, approved by Tim on 2026-12-23). `DayPicker` can't draw it: its days are
/// taller, with a line for faces, and its arrows are where Never goes.
struct EndsCalendar: View {
    let endsOn: String?
    let first: String
    let change: (String?) -> Void
    @State private var month: String

    /// - Parameters:
    ///   - endsOn: the last day it can come back ("2026-12-31"); nil for Never.
    ///   - first: the first date it makes; it can't end before it.
    ///   - change: a tap on a day, or on Never (nil).
    init(endsOn: String?, first: String, change: @escaping (String?) -> Void) {
        self.endsOn = endsOn
        self.first = first
        self.change = change
        _month = State(initialValue: LocalDay.startOfMonth(endsOn ?? first))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xs) {
            HStack(spacing: 0) {
                Text(LocalDay.words(month, .dateTime.month(.wide).year()))
                    .font(NudgeFont.display(20, relativeTo: .title3)).foregroundStyle(NudgeColor.ink)
                    .lineLimit(1).minimumScaleFactor(0.8)
                arrow("chevron.left", "Previous month", to: LocalDay.adding(-1, to: month))
                    .disabled(month <= LocalDay.startOfMonth(first))
                    .opacity(month <= LocalDay.startOfMonth(first) ? 0.4 : 1)
                arrow("chevron.right", "Next month", to: LocalDay.adding(31, to: month))
                Spacer(minLength: NudgeSpace.xs)
                ChoicePill("Never", selected: endsOn == nil, size: .compact, fill: NudgeColor.maroonFill) {
                    change(nil)
                }
            }
            // The 44-point arrows and Never need no more room than their words.
            .padding(.vertical, -5)
            WeekdayLetters()
            // Five weeks' room for every month, so the tray never moves: six weeks sit closer together.
            let weeks = LocalDay.monthGrid(month)
            VStack(spacing: 0) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                    HStack(spacing: 0) {
                        ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                            Group { if let day { cell(day) } else { Color.clear } }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(height: min(38, 5 * 38 / CGFloat(weeks.count)))
                }
            }
            .frame(height: 5 * 38, alignment: .top)
        }
        // Past this, seven days no longer fit across the phone.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func arrow(_ icon: String, _ label: String, to day: String) -> some View {
        Button {
            month = LocalDay.startOfMonth(day)
        } label: {
            Image(systemName: icon).font(NudgeFont.link).foregroundStyle(NudgeColor.ink)
                .frame(width: 34, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func cell(_ day: String) -> some View {
        let picked = day == endsOn
        let gone = !DayPicker.canPick(day, today: first)
        return Button {
            change(day)
        } label: {
            Text(LocalDay.words(day, .dateTime.day())).font(
                NudgeFont.body(15, picked ? .heavy : .medium, relativeTo: .body)
            )
            .foregroundStyle(picked ? .white : gone ? NudgeColor.quiet : NudgeColor.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if picked {
                    RoundedRectangle(cornerRadius: NudgeRadius.small).fill(NudgeColor.maroonFill)
                        .aspectRatio(1, contentMode: .fit).frame(maxWidth: 36, maxHeight: 36)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(gone)
        .accessibilityLabel(LocalDay.words(day, .dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}

/// A day picked, Never in the month it starts in, and a month of six weeks, which takes the same room.
struct EndsCalendarStates: View {
    var body: some View {
        VStack(spacing: NudgeSpace.xxl) {
            EndsCalendar(endsOn: "2026-12-31", first: "2026-11-25") { _ in }
            EndsCalendar(endsOn: nil, first: "2026-11-25") { _ in }
            EndsCalendar(endsOn: "2027-05-31", first: "2026-11-25") { _ in }
        }
    }
}

#Preview("When it ends") {
    ScrollView { EndsCalendarStates().padding(NudgeSheetSpace.side) }.nudgeSoftPage()
}

#Preview("When it ends, dark") {
    ScrollView { EndsCalendarStates().padding(NudgeSheetSpace.side) }.nudgeSoftPage().preferredColorScheme(.dark)
}
