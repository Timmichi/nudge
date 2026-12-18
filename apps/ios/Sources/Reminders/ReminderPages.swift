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
    /// The words Back goes back to ("Pick up Sam's jersey", or "New reminder").
    let back: String
    let off: Off?
    /// The ping picked, or nil when it was taken off.
    let done: (ReminderItem.Ping?) -> Void
    let close: () -> Void
    @State private var day: String
    @State private var time: String

    init(
        start: ReminderItem.Ping, today: String, plans: [String: [DayPicker.Plan]], back: String, off: Off?,
        done: @escaping (ReminderItem.Ping?) -> Void, close: @escaping () -> Void
    ) {
        self.today = today
        self.plans = plans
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
                    if $0 >= today { day = $0 }
                }, today: today, plans: plans)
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

/// WHEN IT HAPPENS's page, slid in over the card: "When does it happen?" and the month. Optional, so it can be taken
/// off ("Remove the day"). Nothing changes on the card until "Choose Sat".
struct ReminderHappensPage: View {
    let today: String
    let plans: [String: [DayPicker.Plan]]
    let back: String
    /// It had a day: "Remove the day" shows.
    let removable: Bool
    /// The day picked, or nil when taken off.
    let done: (String?) -> Void
    let close: () -> Void
    @State private var day: String

    init(
        start: String, today: String, plans: [String: [DayPicker.Plan]], back: String, removable: Bool,
        done: @escaping (String?) -> Void, close: @escaping () -> Void
    ) {
        self.today = today
        self.plans = plans
        self.back = back
        self.removable = removable
        self.done = done
        self.close = close
        _day = State(initialValue: max(start, today))
    }

    var body: some View {
        NudgeSheet(title: "When does it happen?", back: SheetBack(back, go: close)) {
            DayPicker(
                selection: Binding {
                    day
                } set: {
                    if $0 >= today { day = $0 }
                }, today: today, plans: plans)
        } footer: {
            NudgeButton("Choose \(MoveCost.words(day, today: today))", systemImage: "calendar") { done(day) }
            if removable { NudgeButton("Remove the day", kind: .quiet) { done(nil) } }
        }
    }
}
