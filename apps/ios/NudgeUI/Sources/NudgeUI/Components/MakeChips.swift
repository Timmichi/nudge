import SwiftUI

/// "＋ Promise", "＋ Reminder" and "＋ Note": make one by hand, with no AI (spec 009; `specs/014-quick-promise`). Above
/// the action bar on Today all the time, and above the box docked on the keyboard on every tab. Given the bottom's glass
/// namespace, each chip keeps its glass ID in both places, so opening the box carries them up with it.
public struct MakeChips: View {
    let onSoftPage: Bool
    let glass: Namespace.ID?
    let onPromise: () -> Void
    let onReminder: () -> Void
    let onNote: () -> Void

    /// - Parameter glass: the namespace of the `GlassEffectContainer` the chips sit in, so they morph with it.
    public init(
        onSoftPage: Bool, glass: Namespace.ID? = nil, onPromise: @escaping () -> Void,
        onReminder: @escaping () -> Void, onNote: @escaping () -> Void
    ) {
        self.onSoftPage = onSoftPage
        self.glass = glass
        self.onPromise = onPromise
        self.onReminder = onReminder
        self.onNote = onNote
    }

    public var body: some View {
        HStack(spacing: NudgeSpace.s) {
            chip("Promise", action: onPromise)
            chip("Reminder", action: onReminder)
            chip("Note", action: onNote)
        }
        .padding(.leading, NudgeSpace.xs)
    }

    @ViewBuilder
    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        let chip = Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "plus").font(.system(size: 13, weight: .bold))
                Text(title).font(NudgeFont.body(15, .semibold, relativeTo: .subheadline))
            }
            .foregroundStyle(NudgeColor.ink)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .nudgeChromeGlass(in: Capsule(), onSoftPage: onSoftPage)
        .accessibilityLabel("New \(title.lowercased())")
        if let glass {
            chip.glassEffectID("make-\(title)", in: glass)
        } else {
            chip
        }
    }
}

/// The chips on Today's sky and on the soft page, for the gallery and the snapshot test.
public struct MakeChipsStates: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            MakeChips(onSoftPage: false, onPromise: {}, onReminder: {}, onNote: {})
            MakeChips(onSoftPage: true, onPromise: {}, onReminder: {}, onNote: {})
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Make chips: on the sky, on the soft page") {
    MakeChipsStates().padding().nudgeSky()
}

#Preview("Make chips, dark") {
    MakeChipsStates().padding().nudgeSoftPage().preferredColorScheme(.dark)
}
