import SwiftUI

/// What you're changing on a chat card, over the box or the picker tray that changes it (spec 010, "Changing a card by
/// hand"; board "Exploring · editing a chat card in place", last row): a pencil, what you're changing ("Changing the
/// day") with a line under it, × to put it back, and on the picker tray ✓ to keep it. Pink, as the part on the card is.
public struct EditBar: View {
    let title: String
    let detail: String
    let systemImage: String
    let cancel: () -> Void
    let keep: (() -> Void)?
    @Environment(\.editBarFits) private var fits

    /// - Parameters:
    ///   - systemImage: the mark before the words: the pencil, or a bell on a reminder's ping tray (design A).
    ///   - title: "Changing the words", "Adding details", "Changing the day".
    ///   - detail: the line under it: "Goes on the card, not to Nudge.", or what it was ("Sat, Dec 19 · was Fri, Dec 18").
    ///   - cancel: ×: puts the part back as it was.
    ///   - keep: ✓ in the bar; nil when ✓ sits in the box instead.
    public init(
        title: String, detail: String, systemImage: String = "pencil", cancel: @escaping () -> Void,
        keep: (() -> Void)? = nil
    ) {
        self.title = title
        self.detail = detail
        self.systemImage = systemImage
        self.cancel = cancel
        self.keep = keep
    }

    public var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage).font(.system(size: 15, weight: .semibold)).foregroundStyle(NudgeColor.maroon)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(NudgeFont.label).foregroundStyle(NudgeColor.maroon)
                Text(detail).font(NudgeFont.body(12.5, .regular, relativeTo: .caption)).foregroundStyle(
                    NudgeColor.inkSoft)
            }
            .lineLimit(1).minimumScaleFactor(fits ? 0.8 : 1).dynamicTypeSize(...(fits ? .xxxLarge : .accessibility5))
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button(action: cancel) {
                Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(NudgeColor.inkSoft)
                    .frame(width: 34, height: 34).background(NudgeColor.paper.opacity(0.7), in: Circle())
                    .frame(width: 44, height: 44).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(.vertical, -5)
            .accessibilityLabel("Put it back")
            if let keep { KeepButton(enabled: true, action: keep).padding(.vertical, -1) }
        }
        .padding(.leading, NudgeSpace.l).padding(.trailing, keep == nil ? 5 : 10).padding(.vertical, 9)
        .background(NudgeColor.openRow)
    }
}

extension EnvironmentValues {
    /// The bar's lines shrink a little before they're cut, and stop growing at the largest ordinary text size: for a
    /// long line, as in "Due day and pings".
    @Entry public var editBarFits = false
}

/// ✓: keeps the change. Faded, and not tappable, while there's nothing to keep.
struct KeepButton: View {
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(NudgeColor.onFill)
                .frame(width: 36, height: 36).background(NudgeColor.maroonFill, in: Circle())
                .opacity(enabled ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel("Keep it")
    }
}

/// The box as a chat card's editor, and the bar as a picker tray's top, for previews, the gallery and the snapshot
/// tests (board frames 1 to 3 and 7).
public struct EditBarStates: View {
    @State private var words = "Dinner with Noah at Lucia's"
    @State private var details = "Ask about his new job.\nBring the Lisbon photos"
    @State private var empty = ""
    @FocusState private var typing: Bool

    public init() {}

    public var body: some View {
        VStack(spacing: NudgeSpace.l) {
            editor($words, "Changing the words", returnKeeps: true)
            editor($details, "Changing the details", returnKeeps: false)
            // Nothing typed yet: ✓ is faded.
            editor($empty, "Adding details", returnKeeps: false)
            EditBar(title: "Changing the day", detail: "Sat, Dec 19 · was Fri, Dec 18", cancel: {}, keep: {})
            EditBar(title: "Changing the time", detail: "Was 7:00 PM", cancel: {}, keep: {})
        }
    }

    private func editor(_ text: Binding<String>, _ title: String, returnKeeps: Bool) -> some View {
        ActionBox(
            text: text, listening: false, onSoftPage: true, typing: $typing, onSpeak: {}, onSend: {}, tallest: 160,
            editing: .init(
                title: title, placeholder: "Anything to remember for it", returnKeeps: returnKeeps,
                canKeep: !text.wrappedValue.isEmpty, cancel: {}, keep: {}))
    }
}

#Preview("Editing a chat card: the box and the bar") {
    EditBarStates().padding(NudgeChrome.keyboardInset).frame(maxHeight: .infinity).nudgeSoftPage()
}

#Preview("Editing a chat card, dark") {
    EditBarStates().padding(NudgeChrome.keyboardInset).frame(maxHeight: .infinity).nudgeSoftPage()
        .preferredColorScheme(.dark)
}
