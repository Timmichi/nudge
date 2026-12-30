import NudgeUI
import SwiftUI

extension NoteListStore {
    /// What Notes says at its top: a note just deleted, with Undo; or one that couldn't be deleted or brought back, with
    /// Try again.
    var pill: ToastStack? { message.map { ToastStack(toast($0.kind), message: $0.id.uuidString) } }

    private func toast(_ kind: Message.Kind) -> Toast {
        switch kind {
        case .deleted:
            Toast("Note deleted", undo: { Task { await self.undoDelete() } })
        case .couldntRestore:
            Toast(
                "Couldn't restore your note · Try again", systemImage: "arrow.clockwise",
                tap: { Task { await self.undoDelete() } })
        case .couldntDelete:
            Toast(
                "Couldn't delete this note · Try again", systemImage: "arrow.clockwise",
                tap: { Task { await self.deleteAgain() } })
        case .couldntOpen:
            Toast("Couldn't open this note", detail: "Tap the line to try again.")
        }
    }
}

extension View {
    /// Notes' pills, right under the title, as Notes has no filters. Only on the Notes tab.
    /// - Parameter today: what the microphone and the bottom say while Notes shows ("Couldn't hear anything").
    func notesPill(
        _ store: NoteListStore, today: TodayStore? = nil, chrome: ChromeState, onOpen: @escaping (NotePageStore) -> Void
    ) -> some View {
        modifier(NotesPill(store: store, today: today, chrome: chrome, onOpen: onOpen))
    }
}

/// The small pill at the top of Notes: a note just deleted, with Undo; one that couldn't be deleted or brought back, with
/// Try again; or one left before its words were saved, which Open gives back. The next message changes the pill in place.
private struct NotesPill: ViewModifier {
    let store: NoteListStore
    let today: TodayStore?
    let chrome: ChromeState
    let onOpen: (NotePageStore) -> Void

    func body(content: Content) -> some View {
        let here = chrome.tab == .notes
        content
            .overlay(alignment: .top) {
                if let pill {
                    pill.view
                        .toastFrame(in: chrome, shown: here, above: NudgeChrome.underHeader)
                        .padding(.top, NudgeChrome.underHeader).padding(.horizontal, NudgeSpace.l)
                        .animation(nil) { $0.opacity(here ? 1 : 0) }
                        .allowsHitTesting(here).accessibilityHidden(true, isEnabled: !here)
                        .nudgeFadesUnderGlass()
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(NudgeMotion.settle, value: pill?.id)
    }

    private var pill: (id: String, view: ToastStack)? {
        // One that stays until it's closed makes way for a note's own, which goes by itself.
        if let today, let said = today.pill, said.tab == .notes, !said.stays || store.message == nil {
            return ("said \(said.id)", TodayPill(pill: said, store: today).body)
        }
        if let message = store.message, let pill = store.pill { return ("notes \(message.id)", pill) }
        guard let page = store.unsaved.first else { return nil }
        let id = "unsaved \(page.id)"
        let open = Toast(
            "Couldn't save your note", detail: "Open it to try again.", next: .init("Open") { onOpen(page) })
        return (id, ToastStack(open, message: id))
    }
}
