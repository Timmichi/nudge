import SwiftUI

/// Under the month once the flame is out (board `T7d4g`, "Out"): when it went out, how far it got and why, and the
/// button that starts a new one. Nothing to tap when nobody is late: a new one starts by itself.
public struct FlameOutCard: View {
    let title: String
    let words: String
    let button: String?
    let action: () -> Void

    /// - Parameters:
    ///   - title: "It went out on Tue, Dec 22".
    ///   - words: "It got to 22 days, then Leo was 3 days late. Catch up with Leo and a new one starts at 1."
    ///   - button: "Catch up with Leo", or "See who’s late" for several.
    public init(_ title: String, words: String, button: String?, action: @escaping () -> Void) {
        self.title = title
        self.words = words
        self.button = button
        self.action = action
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                Text(title).font(NudgeFont.rowTitle).foregroundStyle(NudgeColor.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(words).font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
            }
            .fixedSize(horizontal: false, vertical: true)
            if let button { NudgeButton(button, action: action).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(NudgeSpace.l)
        .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.row))
        .overlay(RoundedRectangle(cornerRadius: NudgeRadius.row).strokeBorder(NudgeColor.line))
    }
}
