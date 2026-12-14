import SwiftUI

/// Search on Friends, Coming up and Notes (spec 009): a magnifier in a glass circle at the bottom right, beside Nudge's
/// orb. It never shrinks while the list scrolls. Tapping it grows it into the `DockedSearchField`: give both one
/// `glassEffectID`.
public struct SearchButton: View {
    let action: () -> Void

    public init(action: @escaping () -> Void) { self.action = action }

    public var body: some View {
        Button(action: action) {
            Image(systemName: "magnifyingglass").font(.system(size: 18, weight: .semibold))
                .foregroundStyle(NudgeColor.ink)
                .frame(width: NudgeChrome.rowHeight, height: NudgeChrome.rowHeight)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .nudgeChromeGlass(in: Circle(), onSoftPage: true)
        .accessibilityLabel("Search")
    }
}

/// A roomy search field docked on the keyboard, with Cancel (spec 009): it searches the tab you're on. The keyboard
/// comes up with it.
public struct DockedSearchField: View {
    let prompt: String
    @Binding var text: String
    let focused: FocusState<Bool>.Binding
    let onCancel: () -> Void

    /// - Parameters:
    ///   - prompt: "Search friends", "Search promises", "Search notes".
    ///   - focused: the field's focus, so the screen can put the keyboard away (a tap outside) and keep the field.
    public init(
        _ prompt: String, text: Binding<String>, focused: FocusState<Bool>.Binding, onCancel: @escaping () -> Void
    ) {
        self.prompt = prompt
        _text = text
        self.focused = focused
        self.onCancel = onCancel
    }

    public var body: some View {
        HStack(spacing: NudgeSpace.m) {
            HStack(spacing: NudgeSpace.s) {
                Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(NudgeColor.inkSoft).accessibilityHidden(true)
                TextField(prompt, text: $text).font(NudgeFont.body(17, .regular, relativeTo: .body))
                    .foregroundStyle(NudgeColor.ink).autocorrectionDisabled().submitLabel(.search)
                    .focused(focused)
                if !text.isEmpty {
                    Button {
                        // As in iOS's own search: clearing goes back to typing, even after the keyboard was put away.
                        text = ""
                        focused.wrappedValue = true
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 17)).foregroundStyle(
                            NudgeColor.inkSoft)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .nudgeChromeGlass(in: Capsule(), onSoftPage: true, interactive: false)
            Button("Cancel") {
                focused.wrappedValue = false
                onCancel()
            }
            .font(NudgeFont.body(17, .medium, relativeTo: .body))
            .foregroundStyle(NudgeColor.ink)
        }
        .onAppear { focused.wrappedValue = true }
    }
}

#Preview("Search: the button, the docked field") {
    @Previewable @State var empty = ""
    @Previewable @State var typed = "Pri"
    @Previewable @FocusState var emptyFocused: Bool
    @Previewable @FocusState var typedFocused: Bool
    VStack(spacing: NudgeSpace.xl) {
        HStack(spacing: NudgeChrome.gap) {
            Spacer()
            ActionOrb {}
            SearchButton {}
        }
        DockedSearchField("Search friends", text: $empty, focused: $emptyFocused) {}
        DockedSearchField("Search promises", text: $typed, focused: $typedFocused) {}
    }
    .padding(NudgeChrome.keyboardInset).nudgeSoftPage()
}

#Preview("Search, dark") {
    @Previewable @State var typed = "Sam"
    @Previewable @FocusState var focused: Bool
    VStack(spacing: NudgeSpace.xl) {
        SearchButton {}
        DockedSearchField("Search friends", text: $typed, focused: $focused) {}
    }
    .padding().nudgeSoftPage().preferredColorScheme(.dark)
}
