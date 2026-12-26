import SwiftUI

/// The mark under a note's line Nudge won't use (spec 015, "A line Nudge won't use"; picture "Your notes are the truth",
/// approved 2026-12-23): a small crossed-out eye and "Nudge won't use this", in the ink the line's own words turn
/// (`words`). Nothing is crossed out: the words stay as they were written, only lighter.
///
/// Only the mark. The note and the Notes list each draw their own words, and whatever a tap on it does is theirs too.
public struct WontUseMark: View {
    /// The ink of the marked line's words, the mark's own.
    public static let words = NudgeColor.inkSoft

    public init() {}

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "eye.slash").font(NudgeFont.body(11, .semibold, relativeTo: .footnote))
                .accessibilityHidden(true)
            Text("Nudge won't use this").font(NudgeFont.body(13.5, .semibold, relativeTo: .footnote))
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Self.words)
    }
}

/// The picture's two places: a marked line between two others on a note's page, and a marked note in the list. For the
/// gallery, the previews and the snapshot test.
public struct WontUseMarkStates: View {
    let markedOnly: Bool

    /// - Parameter markedOnly: only the marked line, for the largest text snapshot (everything at that size is over the
    ///   200 KB an image may be).
    public init(markedOnly: Bool = false) { self.markedOnly = markedOnly }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            VStack(alignment: .leading, spacing: 14) {
                if !markedOnly { line("Sam had us over for dinner on Saturday.") }
                VStack(alignment: .leading, spacing: 6) {
                    line("He works nights at the hospital until March, so mornings are bad.", ink: WontUseMark.words)
                    WontUseMark()
                }
                if !markedOnly { line("He wants to learn to make dumplings.") }
            }
            if !markedOnly {
                SettingsGroup {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Sam is seeing someone new. He hasn't told anyone yet, so keep it quiet.")
                            .font(NoteLineFont.row).foregroundStyle(WontUseMark.words)
                            .fixedSize(horizontal: false, vertical: true)
                        WontUseMark()
                    }
                    .padding(.vertical, 13)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ words: String, ink: Color = NudgeColor.ink) -> some View {
        Text(words).font(NoteLineFont.words).lineSpacing(NoteLineFont.pageSpacing).foregroundStyle(ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#Preview("Nudge won't use this") {
    ScrollView { WontUseMarkStates().padding(NudgeChrome.headerSide) }.nudgeSoftPage()
}

#Preview("Nudge won't use this, dark") {
    ScrollView { WontUseMarkStates().padding(NudgeChrome.headerSide) }.nudgeSoftPage().preferredColorScheme(.dark)
}

#Preview("Nudge won't use this, largest text") {
    ScrollView { WontUseMarkStates().padding(NudgeChrome.headerSide) }.nudgeSoftPage().dynamicTypeSize(.accessibility5)
}
