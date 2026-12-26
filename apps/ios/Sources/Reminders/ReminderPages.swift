import NudgeUI
import SwiftUI

/// A ping's page inside the reminder card, slid in over it as the promise card's Day page is: Back named after the
/// reminder, "When should it remind you?", the month with what's on each day, and the time wheel. Nothing changes on
/// the card until its maroon button ("Remind me Thu · 9 AM"); Back, or a swipe from the left edge, changes nothing.
/// An added ping can be taken off ("Remove this time"); the only one can become No day yet.
struct ReminderPingPage: View {
    enum Off {
        /// An added ping: "Remove this time".
        case remove
        /// The only ping: "No day yet" (spec, "Smaller rules").
        case noDayYet
    }

    /// The server's today.
    let today: String
    let plans: [String: [DayPicker.Plan]]
    /// The only days it can ring on at a time; nil for any from today on.
    let days: ((_ time: String) -> ClosedRange<String>)?
    /// The words Back goes back to ("Pick up Sam's jersey", or "New reminder").
    let back: String
    let off: Off?
    /// The ping picked, or nil when it was taken off.
    let done: (ReminderItem.Ping?) -> Void
    let close: () -> Void
    @State private var day: String
    @State private var time: String

    init(
        start: ReminderItem.Ping, today: String, plans: [String: [DayPicker.Plan]],
        days: ((_ time: String) -> ClosedRange<String>)? = nil, back: String, off: Off?,
        done: @escaping (ReminderItem.Ping?) -> Void, close: @escaping () -> Void
    ) {
        self.today = today
        self.plans = plans
        self.days = days
        self.back = back
        self.off = off
        self.done = done
        self.close = close
        _day = State(initialValue: max(start.day, today))
        _time = State(initialValue: start.time)
    }

    private var ping: ReminderItem.Ping { ReminderItem.Ping(day: day, time: time) }

    /// A ping that has already rung can't be saved (the server refuses it).
    private var passed: Bool { ReminderWords.moment(ping).map { $0 <= .now } ?? false }

    var body: some View {
        NudgeSheet(title: "When should it remind you?", back: SheetBack(back, go: close)) {
            DayPicker(
                selection: Binding {
                    day
                } set: {
                    if DayPicker.canPick($0, today: today, days: days?(time)) { day = $0 }
                }, today: today, plans: plans, days: days?(time))
            DatePicker("Time", selection: wheel, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity)
        } footer: {
            if passed {
                Text("That time has passed. Pick a later one.").font(NudgeFont.rowStatus)
                    .foregroundStyle(NudgeColor.inkSoft)
            }
            NudgeButton("Remind me \(ReminderWords.ping(ping, today: today))", systemImage: "bell") { done(ping) }
                .disabled(passed)
            switch off {
            case .remove: NudgeButton("Remove this time", kind: .quiet) { done(nil) }
            case .noDayYet: NudgeButton("No day yet", kind: .quiet) { done(nil) }
            case nil: EmptyView()
            }
        }
    }

    private var wheel: Binding<Date> {
        Binding {
            let parts = time.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2 else { return .now }
            return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: .now) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            time = String(format: "%02d:%02d", parts.hour ?? 9, parts.minute ?? 0)
        }
    }
}

/// The day a reminder is for, on a page slid in over the card: "What day is it for?" and the month. Nothing changes on
/// the card until "Choose Sat"; "No day yet" takes the day off, and its pings with it. One date of a repeat always has a
/// day, and another date's days are faded.
struct ReminderDayPage: View {
    let today: String
    /// nil for one that doesn't repeat.
    let isTaken: ((String) -> Bool)?
    let back: String
    /// The day picked, or nil for No day yet.
    let done: (String?) -> Void
    let close: () -> Void
    @State private var day: String

    init(
        start: String, today: String, isTaken: ((String) -> Bool)? = nil, back: String,
        done: @escaping (String?) -> Void, close: @escaping () -> Void
    ) {
        self.today = today
        self.isTaken = isTaken
        self.back = back
        self.done = done
        self.close = close
        _day = State(initialValue: max(start, today))
    }

    var body: some View {
        NudgeSheet(title: "What day is it for?", back: SheetBack(back, go: close)) {
            DayPicker(
                selection: Binding {
                    day
                } set: {
                    if $0 >= today { day = $0 }
                }, today: today, plans: [:], isTaken: isTaken ?? { _ in false })
        } footer: {
            NudgeButton("Choose \(MoveCost.words(day, today: today))", systemImage: "calendar") { done(day) }
            if isTaken == nil { NudgeButton("No day yet", kind: .quiet) { done(nil) } }
        }
    }
}

/// The ping tray (design A, frame A4), in the keyboard's place under the card: "Changing a ping" with what it was, how
/// early from the reminder's day, Pick a day's week (the 7 days up to the reminder's day, never before today), the
/// time wheel, and Remove this ping for one already on the card. × leaves the card as it was; ✓ keeps it.
struct ReminderPingTray: View {
    @Binding var edit: PingEdit
    /// The reminder's day.
    let day: String
    let today: String
    /// One that repeats: a day that has gone by can still be picked, since its later dates get the ping too.
    let repeats: Bool
    /// ✓ refused: "That time has passed."
    let problem: String?
    var height = PickerTray<EmptyView>.keyboardHeight
    let cancel: () -> Void
    let keep: () -> Void
    let remove: () -> Void

    var body: some View {
        let ping = edit.ping(day: day)
        let earliest = repeats ? LocalDay.adding(-7, to: day) : today
        PickerTray(
            title: edit.was == nil ? "Adding a ping" : "Changing a ping", detail: detail(ping), systemImage: "bell",
            height: height, cancel: cancel, keep: keep
        ) {
            VStack(alignment: .leading, spacing: NudgeSpace.m) {
                ReminderPingChoices(
                    from: ReminderWords.happens(day), picked: edit.howEarly,
                    gone: ReminderCardPings.gone(day: day, today: earliest)
                ) { choice in
                    edit.choose(choice, day: day)
                }
                if edit.howEarly == .pickADay {
                    DayTiles(
                        selection: Binding {
                            edit.picked
                        } set: {
                            if let picked = $0 { edit.picked = picked }
                        }, days: ReminderCardPings.pickable(day: day, today: earliest, picked: edit.picked))
                }
                // Clipped, a wheel takes taps over all of its 216 pt. Behind the rest, it leaves them the choices.
                DatePicker("Time", selection: wheel, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel).labelsHidden()
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 120, maxHeight: 216).clipped().zIndex(-1)
                if let problem {
                    Text(problem).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.danger)
                        .frame(maxWidth: .infinity)
                }
                if edit.was != nil {
                    NudgeButton("Remove this ping", kind: .quiet, action: remove)
                }
            }
        }
    }

    /// "Sat, Mar 27 at 6 PM · was 9 AM", or on another day "· was Thu at 6 PM": what it is now, and what it was when
    /// that differs.
    private func detail(_ ping: ReminderItem.Ping) -> String {
        let now = "\(ReminderWords.happens(ping.day)) at \(PromiseItem.clock(ping.time))"
        guard let was = edit.was, was != ping else { return now }
        let wasWords =
            was.day == ping.day
            ? PromiseItem.clock(was.time)
            : "\(ReminderWords.dayWord(was.day, today: today)) at \(PromiseItem.clock(was.time))"
        return "\(now) · was \(wasWords)"
    }

    private var wheel: Binding<Date> {
        Binding {
            let parts = edit.time.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2 else { return .now }
            return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: .now) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            edit.time = String(format: "%02d:%02d", parts.hour ?? 9, parts.minute ?? 0)
        }
    }
}
