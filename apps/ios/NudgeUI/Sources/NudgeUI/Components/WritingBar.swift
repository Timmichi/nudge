import SwiftUI

/// The row over the keyboard while a note is written (board "Notes, every step", 2 and 3, approved 2026-12-23): the mic
/// at the left and Done at the right, in the bottom bar's glass. The note saves itself, so Done only closes it.
public struct WritingBar: View {
    let onSpeak: () -> Void
    let onDone: () -> Void

    public init(onSpeak: @escaping () -> Void, onDone: @escaping () -> Void) {
        self.onSpeak = onSpeak
        self.onDone = onDone
    }

    public var body: some View {
        HStack(spacing: NudgeChrome.gap) {
            Button(action: onSpeak) {
                Image(systemName: "mic.fill").font(.system(size: 18, weight: .semibold))
                    .frame(width: NudgeChrome.rowHeight, height: NudgeChrome.rowHeight).contentShape(Circle())
            }
            .nudgeChromeGlass(in: Circle(), onSoftPage: true)
            .accessibilityLabel("Speak")
            Spacer(minLength: 0)
            Button(action: onDone) {
                Text("Done").font(NudgeFont.body(17, .bold, relativeTo: .body)).lineLimit(1).fixedSize()
                    .padding(.horizontal, 19).frame(height: NudgeChrome.rowHeight).contentShape(Capsule())
            }
            .nudgeChromeGlass(in: Capsule(), onSoftPage: true)
        }
        .buttonStyle(.plain)
        .foregroundStyle(NudgeColor.ink)
        // The row keeps its height, so the word stops growing where it would touch the glass's edge.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// The writing row under a note's day, before and after the note is on the server. For the gallery and the snapshots.
public struct WritingBarStates: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            NoteDayLabel("Today", saved: false)
            NoteDayLabel("Today", saved: true)
            NoteDayLabel("Saturday, December 12, 2025", saved: true)
            WritingBar(onSpeak: {}, onDone: {})
        }
    }
}

#Preview("Writing a note: tap Done to save") {
    @Previewable @State var saved = false
    VStack {
        NoteDayLabel("Today", saved: saved)
        Spacer()
        WritingBar(onSpeak: {}, onDone: { withAnimation(NudgeMotion.settle) { saved.toggle() } })
    }
    .padding(NudgeChrome.side).nudgeSoftPage()
}

#Preview("Writing a note, dark") {
    WritingBarStates().padding().nudgeSoftPage().preferredColorScheme(.dark)
}

#Preview("Writing a note, large text") {
    WritingBarStates().padding().nudgeSoftPage().dynamicTypeSize(.accessibility5)
}
