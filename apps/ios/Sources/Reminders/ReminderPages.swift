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

/// The reminder card's time chip page (Tim, 2026-12-21: Remind me folded into the time chip): every ping in one place.
/// The day and the time wheel change the lit ping; "+ Add another time" adds one the day after the last at 9 AM and
/// lights it; with several, Remove this time takes the lit one off; with one and no WHEN IT HAPPENS, No day yet. A ping
/// already sent can't change (the server keeps it as it rang). Nothing changes on the card until the main button.
/// Repeats will live here too (spec 016).
struct ReminderTimesPage: View {
    let today: String
    let back: String
    /// No WHEN IT HAPPENS: the reminder can have no day at all.
    let canBeNoDay: Bool
    /// The pings picked, soonest first; [] for No day yet.
    let done: ([ReminderItem.Ping]) -> Void
    let close: () -> Void
    @State private var pings: [ReminderItem.Ping]
    @State private var lit: Int

    /// - Parameter start: the card's pings; with none (No day yet), one at 9 AM on `startDay`.
    init(
        start: [ReminderItem.Ping], startDay: String, today: String, back: String, canBeNoDay: Bool,
        done: @escaping ([ReminderItem.Ping]) -> Void, close: @escaping () -> Void
    ) {
        self.today = today
        self.back = back
        self.canBeNoDay = canBeNoDay
        self.done = done
        self.close = close
        opened = Set(start)
        let pings = start.isEmpty ? [ReminderItem.Ping(day: max(startDay, today), time: "09:00")] : start
        _pings = State(initialValue: pings)
        _lit = State(initialValue: pings.firstIndex { !$0.sent } ?? 0)
    }

    private var ping: ReminderItem.Ping { pings[lit] }

    /// The card's pings as the page opened: one left as it was may have passed unsent (the server down), and still saves.
    private let opened: Set<ReminderItem.Ping>

    /// A ping picked here whose time has passed can't be saved (the server refuses it).
    private var passed: Bool {
        pings.contains { !opened.contains($0) && (ReminderWords.moment($0).map { $0 <= .now } ?? false) }
    }

    var body: some View {
        NudgeSheet(title: "When should it remind you?", back: SheetBack(back, go: close)) {
            ReminderTimeChoices(
                times: pings.map { ReminderWords.ping($0, today: today) }, lit: lit,
                pick: { if !pings[$0].sent { lit = $0 } }, add: add)
            Group {
                DayPicker(
                    selection: Binding {
                        ping.day
                    } set: {
                        if $0 >= today { pings[lit] = .init(day: $0, time: ping.time) }
                    }, today: today, plans: [:])
                DatePicker("Time", selection: wheel, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity)
            }
            .disabled(ping.sent)
        } footer: {
            if passed {
                Text("That time has passed. Pick a later one.").font(NudgeFont.rowStatus)
                    .foregroundStyle(NudgeColor.inkSoft)
            }
            NudgeButton(
                pings.count == 1
                    ? "Remind me \(ReminderWords.ping(ping, today: today))" : "Remind me at these \(pings.count) times",
                systemImage: "bell"
            ) { done(Array(Set(pings)).sorted { ($0.day, $0.time) < ($1.day, $1.time) }) }
            .disabled(passed)
            if pings.count > 1 {
                NudgeButton("Remove this time", kind: .quiet) {
                    pings.remove(at: lit)
                    lit = pings.firstIndex { !$0.sent } ?? 0
                }
                .disabled(ping.sent)
            } else if canBeNoDay, !ping.sent {
                // A sent ping stays on the server, so the reminder can't go back to No day yet.
                NudgeButton("No day yet", kind: .quiet) { done([]) }
            }
        }
    }

    /// The day after the last ping, at 9 AM, lit so the pickers change it.
    private func add() {
        let last = pings.map(\.day).max() ?? today
        pings.append(.init(day: LocalDay.adding(1, to: last), time: "09:00"))
        lit = pings.count - 1
    }

    private var wheel: Binding<Date> {
        Binding {
            let parts = ping.time.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2 else { return .now }
            return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: .now) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            // A ping left unsent on a past day (the server down) moves to today when its time changes.
            pings[lit] = .init(
                day: max(ping.day, today), time: String(format: "%02d:%02d", parts.hour ?? 9, parts.minute ?? 0))
        }
    }
}

/// The day a reminder is for, on a page slid in over the card: "Which day is it for?" and the month. Nothing changes on
/// the card until "Choose Sat"; "No day yet" takes the day off, and its pings with it.
struct ReminderDayPage: View {
    let today: String
    let back: String
    /// The day picked, or nil for No day yet.
    let done: (String?) -> Void
    let close: () -> Void
    @State private var day: String

    init(start: String, today: String, back: String, done: @escaping (String?) -> Void, close: @escaping () -> Void) {
        self.today = today
        self.back = back
        self.done = done
        self.close = close
        _day = State(initialValue: max(start, today))
    }

    var body: some View {
        NudgeSheet(title: "Which day is it for?", back: SheetBack(back, go: close)) {
            DayPicker(
                selection: Binding {
                    day
                } set: {
                    if $0 >= today { day = $0 }
                }, today: today, plans: [:])
        } footer: {
            NudgeButton("Choose \(MoveCost.words(day, today: today))", systemImage: "calendar") { done(day) }
            NudgeButton("No day yet", kind: .quiet) { done(nil) }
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
    /// ✓ refused: "That time has passed."
    let problem: String?
    let cancel: () -> Void
    let keep: () -> Void
    let remove: () -> Void

    var body: some View {
        let ping = ReminderSheet.ping(edit, day: day)
        PickerTray(
            title: edit.was == nil ? "Adding a ping" : "Changing a ping", detail: detail(ping), systemImage: "bell",
            height: PickerTray<EmptyView>.keyboardHeight, cancel: cancel, keep: keep
        ) {
            VStack(alignment: .leading, spacing: NudgeSpace.m) {
                ReminderPingChoices(
                    from: ReminderWords.happens(day), picked: edit.howEarly,
                    gone: ReminderCardPings.gone(day: day, today: today)
                ) { choice in
                    edit.choose(choice, day: day)
                }
                if edit.howEarly == .pickADay {
                    DayTiles(
                        selection: Binding {
                            edit.picked
                        } set: {
                            if let picked = $0 { edit.picked = picked }
                        }, days: ReminderCardPings.pickable(day: day, today: today, picked: edit.picked))
                }
                DatePicker("Time", selection: wheel, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel).labelsHidden()
                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: 216).clipped()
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

    /// "Sat, Mar 27 at 6 PM · was 9 AM": what it is now, and what it was when that differs.
    private func detail(_ ping: ReminderItem.Ping) -> String {
        let now = "\(ReminderWords.happens(ping.day)) at \(PromiseItem.clock(ping.time))"
        guard let was = edit.was, was != ping else { return now }
        let wasWords =
            was.day == ping.day
            ? PromiseItem.clock(was.time) : "\(ReminderWords.happens(was.day)) at \(PromiseItem.clock(was.time))"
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
