import NudgeUI
import SwiftUI

/// The pages behind the Time of day row, slid in over the promise card.
enum TimeOfDayPage: Equatable {
    /// "Pick a time": the wheel.
    case time
    /// "Change": the reminder's switch and its times.
    case reminder
    /// One of its times, over that page.
    case ping(PromiseRemindMe.Pick)
}

/// The Time of day question on a promise's card (specs/012-reminders, point 7): what's picked, and the line that says
/// when it reminds you.
struct PromiseTimeOfDay: View {
    @Binding var fields: PromiseCalls.Fields
    /// The server's today.
    let today: String
    /// The pings still to come, none with the reminder off.
    let reminds: [ReminderItem.Ping]
    /// Whether "Change" shows: not until there's a reminder or something picked.
    let canChange: Bool
    /// The time is being typed, over the row's first line.
    let typing: Bool
    let open: (TimeOfDayPage) -> Void
    @Environment(PushNotifications.self) private var push: PushNotifications?

    var body: some View {
        TimeOfDayRow(
            picked: fields.partOfDay.map { .part($0) } ?? fields.time.map { .time(PromiseItem.clock($0)) },
            passed: TimeOfDay.passed(on: fields.day, today: today, now: .now),
            reminder: ReminderLine(
                TimeOfDay.reminds(reminds, day: fields.day, today: today), isOn: !reminds.isEmpty,
                canChange: canChange, longest: longest),
            notificationsOff: push?.allowed == false, hidesQuestion: typing,
            pick: { fields.partOfDay = fields.partOfDay == $0 ? nil : $0 },
            pickTime: { open(.time) }, change: { open(.reminder) }, turnOn: { push?.openSettings() })
    }

    /// The longest words a tap on a part can bring, whose room the line keeps: two times when it's over a week away.
    private var longest: String {
        var evening = fields
        evening.partOfDay = .evening
        return TimeOfDay.reminds(
            TimeOfDay.expected(evening, today: today, now: .distantPast), day: fields.day, today: today)
    }
}

/// "Pick a time": the wheel, on a page slid in over the promise card. Nothing changes on the card until "Choose 7 PM";
/// Back changes nothing. A time already picked can be taken off here.
struct PromiseTimePage: View {
    let back: String
    /// The promise already has a time.
    let canRemove: Bool
    /// The time picked ("19:00"), or nil when it was taken off.
    let done: (String?) -> Void
    let close: () -> Void
    @State private var time: String

    init(time: String?, back: String, done: @escaping (String?) -> Void, close: @escaping () -> Void) {
        self.back = back
        self.done = done
        self.close = close
        canRemove = time != nil
        _time = State(initialValue: time ?? "18:00")
    }

    var body: some View {
        NudgeSheet(title: "What time?", back: SheetBack(back, go: close)) {
            DatePicker("Time", selection: wheel, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity)
        } footer: {
            NudgeButton("Choose \(PromiseItem.clock(time))", systemImage: "clock") { done(time) }
            if canRemove { NudgeButton("Remove the time", kind: .quiet) { done(nil) } }
        }
    }

    private var wheel: Binding<Date> {
        Binding {
            let parts = time.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2 else { return .now }
            return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: .now) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            time = String(format: "%02d:%02d", parts.hour ?? 18, parts.minute ?? 0)
        }
    }
}
