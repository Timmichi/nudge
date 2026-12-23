import SwiftUI

/// "New note" on Notes: search's glass, at the bottom right (board "Notes, every step", 1 and 2, approved 2026-12-23).
/// While the list scrolls down it folds to its pencil, as the tabs fold to their circle.
public struct NewNoteButton: View {
    let folded: Bool
    let action: () -> Void

    /// - Parameter folded: only the pencil, in a circle the size of search.
    public init(folded: Bool = false, action: @escaping () -> Void) {
        self.folded = folded
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: "square.and.pencil").font(.system(size: 18, weight: .semibold))
                if !folded {
                    Text("New note").font(NudgeFont.body(17, .bold, relativeTo: .body)).lineLimit(1).fixedSize()
                        .transition(NudgeMotion.makingRoom)
                }
            }
            .foregroundStyle(NudgeColor.ink)
            .padding(.horizontal, folded ? 0 : 18)
            .frame(width: folded ? NudgeChrome.rowHeight : nil, height: NudgeChrome.rowHeight)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .nudgeChromeGlass(in: Capsule(), onSoftPage: true)
        // The row keeps its height, so the words stop growing where they would touch the glass's edge.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityLabel("New note")
    }
}

/// "New note" open and folded, for the gallery and the snapshots.
public struct NewNoteButtonStates: View {
    public init() {}

    public var body: some View {
        HStack(spacing: NudgeChrome.gap) {
            NewNoteButton {}
            NewNoteButton(folded: true) {}
        }
    }
}

#Preview("New note: tap to fold") {
    @Previewable @State var folded = false
    NewNoteButton(folded: folded) { withAnimation(NudgeMotion.chrome(reduceMotion: false)) { folded.toggle() } }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .padding(NudgeChrome.side).nudgeSoftPage()
}

#Preview("New note, dark") {
    NewNoteButtonStates().padding().nudgeSoftPage().preferredColorScheme(.dark)
}

#Preview("New note, large text") {
    NewNoteButtonStates().padding().nudgeSoftPage().dynamicTypeSize(.accessibility5)
}
