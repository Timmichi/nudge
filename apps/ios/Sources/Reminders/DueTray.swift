import NudgeUI
import SwiftUI

/// "Due day and pings" (spec 012, "The due day tray"). A ping, or the month from More…, opens over it at the same
/// place; its × and ✓ come back here, and only ✓ here saves.
struct DueTray: View {
    @Binding var due: DuePicking
    /// The reminder's words, under the title until something changes.
    let what: String
    /// The days another date of its repeat is on; nil for one that doesn't repeat.
    let isTaken: ((String) -> Bool)?
    let cancel: () -> Void
    let keep: () -> Void
    /// The whole tray, but for the month: taller, it covers the reminders a little instead of moving them.
    private static let height: CGFloat = 400

    var body: some View {
        ZStack {
            // Under an open ping, which covers it, VoiceOver passes it over.
            days.accessibilityHidden(true, isEnabled: due.ping != nil)
            if let ping = due.ping, let day = due.plan.day {
                ReminderPingTray(
                    edit: Binding {
                        due.ping ?? ping
                    } set: {
                        // The wheel can still be turning as the page closes.
                        if due.ping != nil { due.ping = $0 }
                    }, day: day, today: due.today, repeats: due.reminder.regularId != nil,
                    problem: due.refused ? PingEdit.passed : nil, height: Self.height, cancel: { due.ping = nil },
                    keep: { due.keepPing() }, remove: { due.removePing() }
                )
                // Drawn over the day as it fades away too; without this it drops behind it and is gone at once.
                .transition(.opacity).zIndex(1)
            }
        }
        .frame(height: Self.height, alignment: .bottom)
        .animation(.easeOut(duration: 0.2), value: due.ping != nil)
        .environment(\.editBarFits, true)
    }

    /// The day and its pings, or the month from More…, in one tray: it glides up to the month's height and back down
    /// with its bar on its top edge, as a chat card's day tray does.
    private var days: some View {
        let back = { due.month = false }
        return PickerTray(
            title: due.month ? "Changing the due day" : "Due day and pings",
            detail: due.month ? due.plan.day.map(ReminderWords.happens) ?? "No day yet" : due.detail ?? what,
            systemImage: "calendar", height: Self.height, cancel: due.month ? back : cancel,
            keep: due.month ? back : keep
        ) {
            ZStack(alignment: .top) {
                if due.month { month.transition(.opacity) } else { fields.transition(.opacity) }
            }
        }
        // The month at its own height; offered the tray's, it kept to that and ran off the screen's foot.
        .fixedSize(horizontal: false, vertical: due.month)
        .animation(NudgeMotion.settle, value: due.month)
    }

    private var fields: some View {
        ScrollView {
            ReminderDueFields(
                day: Binding {
                    due.plan.day
                } set: {
                    due.pick($0)
                }, days: due.tiles, today: due.today, pings: pings, isTaken: isTaken, more: { due.month = true },
                changePing: { due.open($0) }, addPing: { due.open(nil) }
            )
            .padding(.horizontal, NudgeSheetSpace.side).padding(.vertical, NudgeSpace.m)
        }
        .scrollBounceBehavior(.basedOnSize)
        // Out to the tray's edges, so many pings scroll away under them.
        .padding(.horizontal, -NudgeSheetSpace.side).padding(.top, -NudgeSpace.m).padding(.bottom, -NudgeSpace.xxl)
    }

    private var pings: [ReminderPingLine] {
        guard let day = due.plan.day else { return [] }
        return due.plan.toCome.map { ReminderCardPings.line($0, day: day, today: due.today) }
    }

    /// Any later day. A day tapped goes back to the tiles with it picked.
    private var month: some View {
        let picked = Binding {
            due.plan.day ?? due.today
        } set: {
            due.pick($0)
        }
        // As tall for a month of five weeks as of six.
        return DayPicker(selection: picked, today: due.today, plans: [:], isTaken: isTaken ?? { _ in false }).frame(
            minHeight: 420, alignment: .top)
    }
}
