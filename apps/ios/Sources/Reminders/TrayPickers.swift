import NudgeUI
import SwiftUI

/// The small tray, in the keyboard's place, that changes a tray row's time, its day, or who it's for (spec 012,
/// "Change it in the row"): the bar says what's changing and what it was; × leaves it as it was, ✓ saves. The row
/// stays in view above it, with the reminders tray riding on it as on the keyboard.
struct TrayPicking: Equatable {
    enum Part: Equatable {
        /// The ping the row shows, its day and time picked; for one with no ping, a new one.
        case time(ReminderItem.Ping)
        /// The reminder's day, from Change the day in its menu: its pings move with it.
        case day(String)
        /// nil for Just me.
        case who(String?)
    }

    let reminder: ReminderItem
    var part: Part
    /// The ping the time opened on, which ✓ replaces even if its time passes while the tray is open; nil for a new one.
    let was: ReminderItem.Ping?

    enum Opening { case time, day, who }

    /// The row's time opens on the ping it shows, or on a new one for a reminder with no ping (design A: ✓ adds it);
    /// the day on its day, or today for one with No day yet; who on who it's for. nil for a time with no day.
    init?(opening reminder: ReminderItem, part: Opening, now: Date = .now) {
        self.reminder = reminder
        switch part {
        case .time:
            if let ping = TrayPickerView.shownPing(reminder, now: now) {
                self.part = .time(ping)
                was = ping
            } else {
                guard let day = reminder.day else { return nil }
                self.part = .time(ReminderCardPings.new(day: day, now: now))
                was = nil
            }
        case .day:
            self.part = .day(reminder.day ?? NudgeDay.of(now))
            was = nil
        case .who:
            self.part = .who(reminder.friendId)
            was = nil
        }
    }

    /// The reminder's pings with the one the time opened on put as `ping`, or `ping` added for a new one.
    func pings(with ping: ReminderItem.Ping) -> [ReminderItem.Ping] {
        guard let was else { return reminder.pings + [ping] }
        return reminder.pings.map { $0 == was ? ping : $0 }
    }

    /// Where ✓ moves it, for the pill: "tomorrow" for its day, "Thu · 9 AM" for a ping's. nil when it stays on its day.
    func movedTo(today: String) -> String? {
        switch part {
        case .time(let ping):
            let day = NudgeDay.of(ping: ping)
            guard let was, NudgeDay.of(ping: was) != day else { return nil }
            return "\(MoveCost.words(day, today: today)) · \(PromiseItem.clock(ping.time))"
        case .day(let day): return day == reminder.day ? nil : MoveCost.words(day, today: today)
        case .who: return nil
        }
    }
}

/// What the bottom draws in the keyboard's place while a row's time or who changes. Sent up from the tray, which knows
/// the reminder, to the bottom, which knows where the screen ends.
struct TrayPicker {
    /// Changes when another row or part opens, so the tray slides in again.
    let id: String
    let view: AnyView

    struct Key: PreferenceKey {
        static var defaultValue: TrayPicker? { nil }

        static func reduce(value: inout TrayPicker?, nextValue: () -> TrayPicker?) {
            value = value ?? nextValue()
        }
    }
}

struct TrayPickerView: View {
    @Binding var picking: TrayPicking
    let today: String
    /// Your friends, for who it's for.
    let friends: [FriendItem]
    let photos: ContactPhotos
    let cancel: () -> Void
    let keep: () -> Void

    var body: some View {
        PickerTray(
            title: title, detail: detail, height: PickerTray<EmptyView>.keyboardHeight, cancel: cancel, keep: keep
        ) {
            switch picking.part {
            case .time(let ping): time(ping)
            case .day(let day): days(day)
            case .who(let friendId): who(friendId)
            }
        }
    }

    private var title: String {
        switch picking.part {
        case .time: picking.was == nil ? "Adding a ping" : "Changing the time"
        case .day: "Changing the day"
        case .who: "Changing who it's for"
        }
    }

    /// "Wed · 9 AM · was Tue · 11 AM", "Was Sam".
    private var detail: String {
        switch picking.part {
        case .time(let ping):
            let now = ReminderWords.ping(ping, today: today)
            guard let was = picking.was.map({ ReminderWords.ping($0, today: today) }) else { return now }
            return now == was ? "Was \(was)" : "\(now) · was \(was)"
        case .day(let day):
            let was = picking.reminder.day.map { ReminderWords.happens($0) } ?? "No day yet"
            let now = ReminderWords.happens(day)
            return now == was ? "Was \(was)" : "\(now) · was \(was)"
        case .who:
            return "Was \(name(picking.reminder.friendId))"
        }
    }

    private func name(_ friendId: String?) -> String {
        guard let friendId else { return "Just me" }
        return friends.first { $0.id == friendId }.map { plainName($0.name) } ?? "a friend"
    }

    /// The ping the row's time is about: the first still to come, or the first.
    static func shownPing(_ reminder: ReminderItem, now: Date = .now) -> ReminderItem.Ping? {
        reminder.pings.first { !$0.sent && (ReminderWords.moment($0).map { $0 > now } ?? false) }
            ?? reminder.pings.first
    }

    /// Today up to the reminder's day (at most 7 days: a ping never comes after its day; a later day is Change the
    /// day), and the ping's own day if it's further; then the time wheel.
    private func time(_ ping: ReminderItem.Ping) -> some View {
        let last = picking.reminder.day ?? LocalDay.adding(6, to: today)
        // A day gone by ("Still need it?") still offers today.
        let week = (0..<7).map { LocalDay.adding($0, to: today) }.filter { $0 <= max(last, today) }
        return VStack(spacing: NudgeSpace.s) {
            DayTiles(
                selection: Binding {
                    ping.day
                } set: { day in
                    if let day { picking.part = .time(.init(day: day, time: ping.time)) }
                }, days: week.contains(ping.day) || ping.day < today ? week : week + [ping.day])
            DatePicker("Time", selection: wheel(ping), displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel).labelsHidden()
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: 216).clipped()
        }
    }

    /// Today and the 6 days after it, and its own day if it's later: the pings move with it.
    private func days(_ day: String) -> some View {
        let week = (0..<7).map { LocalDay.adding($0, to: today) }
        return DayTiles(
            selection: Binding {
                day
            } set: { picked in
                if let picked { picking.part = .day(picked) }
            }, days: week.contains(day) || day < today ? week : week + [day])
    }

    private func wheel(_ ping: ReminderItem.Ping) -> Binding<Date> {
        Binding {
            let parts = ping.time.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2 else { return .now }
            return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: .now) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            // A ping left unsent on a past day (the server down) moves to today when its time changes.
            picking.part = .time(
                .init(
                    day: max(ping.day, today),
                    time: String(format: "%02d:%02d", parts.hour ?? 9, parts.minute ?? 0)))
        }
    }

    /// Me, then your friends; one at a time.
    private func who(_ friendId: String?) -> some View {
        let me = FacePicker.Face(id: WhoPick.me, person: nil, state: friendId == nil ? .picked : .plain)
        let faces = friends.map { friend in
            FacePicker.Face(
                id: friend.id,
                person: Bubble.Person(
                    name: friend.fullName, shortName: friend.name, photo: photos.photo(for: friend.contactId)),
                state: friend.id == friendId ? .picked : .plain)
        }
        return FacePicker(faces: [me] + faces) { id in
            picking.part = .who(id == WhoPick.me ? nil : id)
        }
    }
}
