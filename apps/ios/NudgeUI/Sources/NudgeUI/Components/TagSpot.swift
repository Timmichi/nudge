import SwiftUI

/// The empty spot that adds a tag, a dotted circle with a +: at the end of a note line about nobody, and on a reminder
/// card whose words name nobody. Drawn only: the line or the card makes it a button.
struct TagSpot: View {
    var body: some View {
        Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(NudgeColor.quiet)
            .frame(width: 26, height: 26)
            .overlay(Circle().strokeBorder(NudgeColor.noteTagSpot, style: DottedTag.line))
            .contentShape(Circle())
    }
}

/// A dotted chip for a name Nudge couldn't settle ("Sam?", "Who?"), on a note line and a reminder card. Drawn only.
struct DottedTag: View {
    static let line = StrokeStyle(lineWidth: 1.2, dash: [3, 3])

    let words: String

    init(_ words: String) { self.words = words }

    var body: some View {
        Text(words).font(NudgeFont.body(14, .bold, relativeTo: .subheadline))
            .foregroundStyle(NudgeColor.inkSoft)
            .padding(.horizontal, 10).frame(minHeight: 26)
            .overlay(Capsule().strokeBorder(NudgeColor.inkSoft, style: Self.line))
            .contentShape(Capsule())
    }
}
