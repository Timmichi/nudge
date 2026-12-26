import NudgeUI
import SwiftUI

extension NoteListStore {
    /// What Notes says in the place of its name: a note just deleted, with Undo; or one that couldn't be deleted or
    /// brought back, with Try again.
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
    /// "Couldn't save your note", at the top of the list on the Notes tab, for a note left before its words were saved;
    /// Open gives it back. It stays until they are, so the page keeps its name. It makes way for a message in the name's
    /// place, which at large text reaches down over it (from /code-review).
    func unsavedNotePill(
        _ store: NoteListStore, pills: ListTabPills, onOpen: @escaping (NotePageStore) -> Void
    ) -> some View {
        modifier(UnsavedNotePill(store: store, pills: pills, onOpen: onOpen))
    }
}

private struct UnsavedNotePill: ViewModifier {
    let store: NoteListStore
    let pills: ListTabPills
    let onOpen: (NotePageStore) -> Void

    func body(content: Content) -> some View {
        let here = pills.chrome.tab == .notes
        let alone = pills.pill(on: .notes) == nil
        let page = store.unsaved.first
        content
            .overlay(alignment: .top) {
                if let page {
                    ToastStack(
                        Toast(
                            "Couldn't save your note", detail: "Open it to try again.",
                            next: .init("Open") { onOpen(page) }),
                        message: page.id
                    )
                    .toastFrame(in: pills.chrome, shown: here && alone, above: NudgeChrome.underHeader)
                    .padding(.top, NudgeChrome.underHeader).padding(.horizontal, NudgeSpace.l)
                    .animation(nil) { $0.opacity(here ? 1 : 0) }
                    .animation(NudgeMotion.settle) { $0.opacity(alone ? 1 : 0) }
                    .allowsHitTesting(here && alone).accessibilityHidden(true, isEnabled: !(here && alone))
                    .nudgeFadesUnderGlass()
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(NudgeMotion.settle, value: page?.id)
    }
}
