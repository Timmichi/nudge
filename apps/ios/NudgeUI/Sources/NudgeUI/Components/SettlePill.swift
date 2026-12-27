import SwiftUI

/// While a day is waiting in the check-in, the glass pill under the day strip (the final `Toast · to settle`): a moon,
/// what's waiting and when it closes ("3 to settle · closes 8:40 PM", in the last hour "closes in 42 min"), and an ink
/// Settle button that opens the check-in again. The whole pill opens it too. The screen gives the words.
public struct SettlePill: View {
    let words: String
    let settle: () -> Void

    public init(_ words: String, settle: @escaping () -> Void) {
        self.words = words
        self.settle = settle
    }

    public var body: some View {
        Button(action: settle) {
            HStack(spacing: NudgeSpace.s) {
                Image(systemName: "moon.stars").font(NudgeFont.pillDetail.weight(.bold))
                    .foregroundStyle(NudgeColor.inkSoft).accessibilityHidden(true)
                Text(words).font(NudgeFont.body(13, .semibold, relativeTo: .footnote)).foregroundStyle(NudgeColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Settle").font(NudgeFont.pill).foregroundStyle(NudgeColor.onFill)
                    .padding(.horizontal, NudgeSpace.m).frame(minHeight: 26)
                    .background(NudgeColor.night, in: Capsule())
            }
            .padding(.leading, 14).padding(.trailing, 5).padding(.vertical, 5)
            .frame(minHeight: 36)
            .nudgeGlass(.chip, in: Capsule())
            // Drawn 36 pt tall; the tap area is the full 44.
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .toastAnchor()
        .frame(maxWidth: Toast.maxWidth)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words)
        .accessibilityHint("Opens the check-in")
        .accessibilityAddTraits(.isButton)
    }
}

#Preview("Settle pill") {
    VStack(spacing: NudgeSpace.m) {
        SettlePill("3 to settle · closes 8:40 PM") {}
        SettlePill("1 to settle · closes in 42 min") {}
        SettlePill("Back · 3 to settle") {}
    }
    .padding(NudgeSpace.l).frame(maxWidth: .infinity).background(NudgeColor.sky)
}
