import NudgeUI
import SwiftUI

/// Settings → Recently deleted (no frame drawn yet; built from the Settings groups): friends, promises, then
/// reminders, then notes, each with when it goes for good. Tapping one asks Restore or Delete now.
struct RecentlyDeletedView: View {
    let store: RecentlyDeletedStore
    @State private var chosen: DeletedThing?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NudgeSpace.xl) {
                VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                    Text("Recently deleted").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("Kept for 30 days, then deleted for good.").font(NudgeFont.text)
                        .foregroundStyle(NudgeColor.inkSoft)
                }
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
        .refreshable { await store.load() }
        .nudgeSheet(isPresented: sheetShown) {
            if let chosen { RestoreSheet(thing: chosen, store: store) { self.chosen = nil } }
        }
    }

    private var sheetShown: Binding<Bool> {
        Binding {
            chosen != nil
        } set: {
            if !$0 { chosen = nil }
        }
    }

    @ViewBuilder private var content: some View {
        switch store.state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity)
        case .failed:
            VStack(spacing: NudgeSpace.m) {
                Text("Couldn't load Recently deleted.").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                NudgeButton("Try again", kind: .outlined) { Task { await store.load() } }.fixedSize()
            }
            .frame(maxWidth: .infinity)
        case .loaded(let promises, let friends, let reminders, let notes)
        where promises.isEmpty && friends.isEmpty && reminders.isEmpty && notes.isEmpty:
            Text("Nothing here. A friend, promise, reminder or note you delete waits here for 30 days.")
                .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
        case .loaded(let promises, let friends, let reminders, let notes):
            if !friends.isEmpty { group("Friends", friends) }
            if !promises.isEmpty { group("Promises", promises) }
            if !reminders.isEmpty { group("Reminders", reminders) }
            if !notes.isEmpty { group("Notes", notes) }
        }
    }

    private func group(_ label: String, _ things: [DeletedThing]) -> some View {
        SettingsGroup(label) {
            ForEach(things) { thing in
                SettingsRow(thing.title, subtitle: thing.line) { chosen = thing }
            }
        }
    }
}

/// Restore or Delete now, for one thing in Recently deleted.
private struct RestoreSheet: View {
    let thing: DeletedThing
    let store: RecentlyDeletedStore
    let close: () -> Void
    enum Action {
        case restore, deleteNow
    }

    /// The action under way, whose button spins; nil when none is.
    @State private var running: Action?
    @State private var failed = false
    private var busy: Bool { running != nil }

    var body: some View {
        NudgeSheet(eyebrow: "Recently deleted", title: thing.title, message: explanation) {
            if failed {
                Text("Couldn't do that. Try again.").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
            }
        } footer: {
            NudgeButton("Restore", systemImage: "arrow.uturn.backward", isLoading: running == .restore) {
                run(.restore) { await store.restore(thing) }
            }
            .disabled(running == .deleteNow)
            NudgeButton("Delete now", systemImage: "trash", kind: .danger, isLoading: running == .deleteNow) {
                run(.deleteNow) { await store.deleteNow(thing) }
            }
            .disabled(running == .restore)
            NudgeButton("Cancel", kind: .quiet, action: close).disabled(busy)
        }
        .nudgeSheetStaysOpen(busy)
    }

    private var explanation: String {
        switch thing.kind {
        case .friend:
            "Restore brings them back with your history together. Delete now removes them and that history for good; "
                + "your stars stay. It can't be undone."
        case .promise:
            "Restore brings it back; if its day has passed, it comes back called off. Delete now removes it for good; "
                + "your stars stay. It can't be undone."
        case .reminder:
            "Restore brings it back; pings that came while it was deleted won't come. Delete now removes it for good. "
                + "It can't be undone."
        case .note:
            "Restore brings back the day's note with all its lines. Delete now removes it for good. It can't be undone."
        }
    }

    private func run(_ action: Action, _ change: @escaping () async -> Bool) {
        guard !busy else { return }
        running = action
        failed = false
        Task {
            if await change() { close() } else { failed = true }
            running = nil
        }
    }
}
