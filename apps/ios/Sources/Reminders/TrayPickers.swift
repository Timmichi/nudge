import NudgeUI
import SwiftUI

/// The small tray, in the keyboard's place, that changes a tray row's time or who it's for (spec 012, "Change it in
/// the row"): the bar says what's changing and what it was; × leaves it as it was, ✓ saves. The row stays in view above
/// it, with the reminders tray riding on it as on the keyboard.
struct TrayPicking: Equatable {
    enum Part: Equatable {
        /// The ping the row shows, its day and time picked.
        case time(ReminderItem.Ping)
        /// nil for Just me.
        case who(String?)
    }

    let reminder: ReminderItem
    var part: Part
    /// The ping the time opened on, which ✓ replaces even if its time passes while the tray is open.
    let was: ReminderItem.Ping?

    enum Opening { case time, who }

    /// The row's time opens on the ping it shows; who on who it's for. nil for a time with no ping.
    init?(opening reminder: ReminderItem, part: Opening, now: Date = .now) {
        self.reminder = reminder
        switch part {
        case .time:
            guard let ping = TrayPickerView.shownPing(reminder, now: now) else { return nil }
            self.part = .time(ping)
            was = ping
        case .who:
            self.part = .who(reminder.friendId)
            was = nil
        }
    }

    /// The reminder's pings with the one the time opened on put as `ping`.
    func pings(with ping: ReminderItem.Ping) -> [ReminderItem.Ping] {
        reminder.pings.map { $0 == was ? ping : $0 }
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
            case .who(let friendId): who(friendId)
            }
        }
    }

    private var title: String {
        switch picking.part {
        case .time: "Changing the time"
        case .who: "Changing who it's for"
        }
    }

    /// "Wed · 9 AM · was Tue · 11 AM", "Was Sam".
    private var detail: String {
        switch picking.part {
        case .time(let ping):
            let was = picking.was.map { ReminderWords.ping($0, today: today) } ?? ""
            let now = ReminderWords.ping(ping, today: today)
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

    /// Today and the 6 days after it, and the ping's own day if it's later; then the time wheel.
    private func time(_ ping: ReminderItem.Ping) -> some View {
        let week = (0..<7).map { LocalDay.adding($0, to: today) }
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
