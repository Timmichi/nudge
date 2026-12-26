import SwiftUI

/// New note on Notes: a pencil in search's glass circle, at the bottom right beside search. No words, as in Apple's Notes
/// (Tim, 2026-12-24); VoiceOver says "New note".
public struct NewNoteButton: View {
    let action: () -> Void

    public init(action: @escaping () -> Void) { self.action = action }

    public var body: some View {
        Button(action: action) {
            Image(systemName: "square.and.pencil").font(.system(size: 18, weight: .semibold))
                .foregroundStyle(NudgeColor.ink)
                .frame(width: NudgeChrome.rowHeight, height: NudgeChrome.rowHeight)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .nudgeChromeGlass(in: Circle(), onSoftPage: true)
        .accessibilityLabel("New note")
    }
}

/// New note at the end of its row, after search, for the gallery and the snapshots.
public struct NewNoteButtonStates: View {
    public init() {}

    public var body: some View {
        HStack(spacing: NudgeChrome.gap) {
            SearchButton {}
            NewNoteButton {}
        }
    }
}

#Preview("New note") {
    NewNoteButtonStates().padding().nudgeSoftPage()
}

#Preview("New note, dark") {
    NewNoteButtonStates().padding().nudgeSoftPage().preferredColorScheme(.dark)
}
