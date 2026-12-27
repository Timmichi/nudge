import SwiftUI

/// The top of the morning check-in: what it asks and what happens next, beside Nudge.
public struct CheckInTop: View {
    let title: String
    let line: String

    /// - Parameters:
    ///   - title: "How did yesterday go?", "What happened since Wednesday?"
    ///   - line: "Answer all three and Today opens."
    public init(_ title: String, line: String) {
        self.title = title
        self.line = line
    }

    public var body: some View {
        HStack(alignment: .bottom, spacing: NudgeSpace.s) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(line).font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, NudgeSpace.s)
            Image("nudge-alien-standing", bundle: .module).resizable().scaledToFit().frame(height: 82)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 6)
    }
}

#Preview("Check-in top") {
    CheckInTop("How did yesterday go?", line: "Answer both and Today opens.").padding().nudgeSoftPage()
}
