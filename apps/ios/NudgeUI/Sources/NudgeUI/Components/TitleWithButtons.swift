import SwiftUI

/// A sheet's big title with small buttons right after its last word (Tim, 2026-12-16, from the try build: "Big title +
/// pencil", "Round button"): the words in the heading font, then the buttons, 8 pt apart, centred on the last line and
/// wrapping with the last word, so they never hang alone on a line of their own. Tapping the words does what the
/// pencil does: edit them in place. With no words, it shows the prompt in quiet ink.
public struct TitleWithButtons<Buttons: View>: View {
    let text: String
    let prompt: String
    let edit: () -> Void
    let buttons: Buttons
    /// How wide the buttons are: the room kept free after the last word.
    @State private var buttonsWidth: CGFloat = 0

    /// - Parameters:
    ///   - edit: what tapping the words does.
    ///   - buttons: what follows the last word: a `PencilButton`, then a rhythm nudge's dice.
    public init(
        _ text: String, prompt: String = "", edit: @escaping () -> Void, @ViewBuilder buttons: () -> Buttons
    ) {
        self.text = text
        self.prompt = prompt
        self.edit = edit
        self.buttons = buttons()
    }

    public var body: some View {
        let words = Text(text.isEmpty ? prompt : text)
            .foregroundStyle(text.isEmpty ? NudgeColor.quiet : NudgeColor.ink)
        // The room after the last word: a blank as wide as the gap and the buttons, joined to that word by a word
        // joiner so it wraps with it (a wider space would hang past the line's end instead).
        let blank = Text(Image(size: CGSize(width: NudgeSpace.s + buttonsWidth, height: 1)) { _ in })
        Text("\(words)\u{2060}\(blank)").font(NudgeFont.heading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: edit)
            .accessibilityLabel(text.isEmpty ? prompt : text)
            .accessibilityAddTraits([.isHeader, .isButton])
            .accessibilityHint("Changes the words")
            .accessibilityIdentifier("title-words")
            .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
                GeometryReader { proxy in
                    // The blank is the last run on the last line: the buttons go where it starts, on that line's middle.
                    if let laidOut = layouts.first, let line = laidOut.layout.last, let blank = line.last {
                        let origin = proxy[laidOut.origin]
                        trailing.position(
                            x: origin.x + blank.typographicBounds.rect.minX + NudgeSpace.s + buttonsWidth / 2,
                            y: origin.y + line.typographicBounds.rect.midY)
                    }
                }
            }
    }

    private var trailing: some View {
        HStack(spacing: NudgeSpace.s) { buttons }
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                buttonsWidth = $0
            }
    }
}

/// The round glass edit button after a title: the pencil in ink soft at medium weight, 32 pt across, as tall as a
/// rhythm nudge's dice so they read as a pair (Tim, 2026-12-16: "the round glass edit button").
public struct PencilButton: View {
    let action: () -> Void
    /// The dice's height.
    static let size: CGFloat = 32

    public init(action: @escaping () -> Void) { self.action = action }

    public var body: some View {
        Button(action: action) {
            Image(systemName: "pencil").font(NudgeFont.body(15, .medium, relativeTo: .body))
                .foregroundStyle(NudgeColor.inkSoft)
                .frame(width: Self.size, height: Self.size)
                .nudgeGlass(.chip, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Edit")
        .accessibilityHint("Changes the words")
        .accessibilityIdentifier("title-pencil")
    }
}

/// Every state of the title with its buttons, for previews, the gallery and the snapshot test.
public struct TitleWithButtonsStates: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xxl) {
            // Short: the pencil right after the words.
            TitleWithButtons("Basketball with Sam", edit: {}) { PencilButton {} }
            // Long: the pencil wraps with the last word, centred on that line.
            TitleWithButtons("Help Noah move the big boxes on Sat", edit: {}) { PencilButton {} }
            // No words yet (New promise): the prompt in quiet ink.
            TitleWithButtons("", prompt: "What will you do?", edit: {}) { PencilButton {} }
            // A rhythm nudge: the dice after the pencil, at the same height.
            TitleWithButtons("Ask how the week went", edit: {}) {
                PencilButton {}
                DiceSample()
            }
        }
    }
}

/// A stand-in for a rhythm nudge's dice ("⚄ Try another idea · 3"), drawn as the app's `NudgeDice` chip is.
private struct DiceSample: View {
    var body: some View {
        HStack(spacing: NudgeSpace.xs) {
            Image(systemName: "dice")
            Text("Try another idea")
            Text("· 3").font(NudgeFont.link)
        }
        .lineLimit(1).fixedSize()
        .font(NudgeFont.label).foregroundStyle(NudgeColor.blueText)
        .padding(.horizontal, NudgeSpace.m)
        .frame(minHeight: PencilButton.size)
        .background(NudgeColor.blue.opacity(0.12), in: Capsule())
    }
}

#Preview("Title with buttons") {
    TitleWithButtonsStates().padding(NudgeSheetSpace.side).background(NudgeColor.background)
}

#Preview("Title with buttons, dark") {
    TitleWithButtonsStates().padding(NudgeSheetSpace.side).background(NudgeColor.background)
        .preferredColorScheme(.dark)
}

#Preview("Title with buttons, large type") {
    TitleWithButtonsStates().padding(NudgeSheetSpace.side).background(NudgeColor.background)
        .dynamicTypeSize(.accessibility2)
}
