import NudgeUI
import SwiftUI

/// Settings › Notifications (board `Settings/notifications`, Tim 2026-12-20; specs/012-reminders, spec 10): Nudge's own
/// three notifications, each with a switch, the first two with a time. iOS Settings links here.
struct NotificationsView: View {
    let store: NotificationSettingsStore
    @Environment(PushNotifications.self) private var push
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NudgeSpace.xl) {
                Text("Notifications").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                    .accessibilityAddTraits(.isHeader)
                content
            }
            .padding(.horizontal, NudgeSpace.l)
            .padding(.bottom, NudgeSpace.xxl)
        }
        .pageBar(side: NudgeSpace.l, bottom: NudgeSpace.xl) {
            Chip(systemImage: "chevron.left", label: "Back") { dismiss() }
        }
        .settingsBackground()
        .toolbar(.hidden, for: .navigationBar)
        .task { await store.load() }
    }

    @ViewBuilder private var content: some View {
        switch store.state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity)
        case .failed:
            VStack(spacing: NudgeSpace.m) {
                Text("Couldn't load your notification settings.").font(NudgeFont.textStrong)
                    .foregroundStyle(NudgeColor.ink)
                NudgeButton("Try again", kind: .outlined) { Task { await store.load() } }.fixedSize()
            }
            .frame(maxWidth: .infinity)
        case .loaded(let chosen):
            NotificationChoices(
                chosen: chosen, blocked: push.allowed == false, saveFailed: store.saveFailed,
                change: { store.change($0) }, turnOn: push.openSettings)
        }
    }
}

/// The page under its title, from your choices: also drawn on its own for the `-notifications` screenshots.
struct NotificationChoices: View {
    let chosen: NotificationSettings
    /// iOS Settings blocks Nudge's notifications: the card on top says so, and the rows dim but can still be changed.
    let blocked: Bool
    let saveFailed: Bool
    let change: (NotificationSettingsStore.Change) -> Void
    let turnOn: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xl) {
            if blocked {
                blockedCard
            } else {
                Text("Your reminders ping at their own times. These three are Nudge's.").font(NudgeFont.text)
                    .foregroundStyle(NudgeColor.inkSoft)
            }
            VStack(alignment: .leading, spacing: NudgeSpace.s) {
                SettingsGroup {
                    SettingsSwitchRow(
                        "Evening review", subtitle: "Tomorrow's promises, while you can still move them",
                        isOn: on(chosen.reviewOn, Change.reviewOn), time: time(chosen.reviewAt, Change.reviewAt),
                        dimmed: blocked)
                    SettingsSwitchRow(
                        "Still open", subtitle: "When something on Today isn't answered yet",
                        isOn: on(chosen.stillOpenOn, Change.stillOpenOn),
                        time: time(chosen.stillOpenAt, Change.stillOpenAt), dimmed: blocked)
                    SettingsSwitchRow(
                        "Check-in warning", subtitle: "About an hour before a check-in closes",
                        isOn: on(chosen.checkInWarningOn, Change.checkInWarningOn), dimmed: blocked)
                }
                if saveFailed {
                    Text("Couldn't save that change. Try again.").font(NudgeFont.settingsSubtitle)
                        .foregroundStyle(NudgeColor.danger)
                }
                Text(
                    "If you haven't opened Nudge for 3 days, Evening review and Still open stop until you're back. "
                        + "To stop everything from Nudge, use iOS Settings."
                )
                .font(NudgeFont.settingsSubtitle).foregroundStyle(NudgeColor.quiet).opacity(blocked ? 0.5 : 1)
            }
        }
    }

    private typealias Change = NotificationSettingsStore.Change

    private var blockedCard: some View {
        SettingsGroup {
            VStack(alignment: .leading, spacing: NudgeSpace.m) {
                HStack(spacing: NudgeSpace.m) {
                    Image(systemName: "bell.slash").foregroundStyle(NudgeColor.inkSoft).accessibilityHidden(true)
                    Text("Notifications are off for Nudge").font(NudgeFont.rowTitle).foregroundStyle(NudgeColor.ink)
                }
                Text("iOS Settings is blocking them, so none of these can reach you. Your choices below are kept.")
                    .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
                NudgeButton("Turn on in iOS Settings", action: turnOn)
            }
            .padding(.vertical, NudgeSpace.l)
        }
    }

    private func on(_ value: Bool, _ make: @escaping (Bool) -> Change) -> Binding<Bool> {
        Binding {
            value
        } set: {
            change(make($0))
        }
    }

    /// The server's "20:00" as today at 8 PM for the picker, and back.
    private func time(_ clock: String, _ make: @escaping (String) -> Change) -> Binding<Date> {
        Binding {
            NotificationSettingsStore.date(clock, on: .now) ?? .now
        } set: {
            change(make(NotificationSettingsStore.clock($0)))
        }
    }
}

#if DEBUG
    /// `-notifications` (add `-one-off` or `-blocked`): the page's states without a server, for the PR's screenshots.
    struct NotificationsSample: View {
        let oneOff: Bool
        let blocked: Bool

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: NudgeSpace.xl) {
                    Chip(systemImage: "chevron.left", label: "Back") {}
                    Text("Notifications").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                    NotificationChoices(
                        chosen: .init(
                            reviewOn: true, reviewAt: "20:00", stillOpenOn: !oneOff, stillOpenAt: "18:00",
                            checkInWarningOn: true),
                        blocked: blocked, saveFailed: false, change: { _ in }, turnOn: {})
                }
                .padding(.horizontal, NudgeSpace.l)
            }
            .settingsBackground()
        }
    }
#endif
