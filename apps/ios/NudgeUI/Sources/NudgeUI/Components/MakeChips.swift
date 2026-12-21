import SwiftUI

/// "＋ Promise", "＋ Reminder" and "＋ Note": make one by hand, with no AI (spec 009; `specs/014-quick-promise`). Above
/// the action bar on Today all the time, and above the box docked on the keyboard on every tab. Given the bottom's glass
/// namespace, each chip keeps its glass ID in both places, so opening the box carries them up with it.
public struct MakeChips: View {
    let onSoftPage: Bool
    let glass: Namespace.ID?
    let latest: LatestPill?
    let onPromise: () -> Void
    let onReminder: () -> Void
    let onNote: () -> Void

    /// - Parameters:
    ///   - glass: the namespace of the `GlassEffectContainer` the chips sit in, so they morph with it.
    ///   - latest: the chat's back to the newest, at the row's right end (spec 010, "Back to the newest").
    public init(
        onSoftPage: Bool, glass: Namespace.ID? = nil, latest: LatestPill? = nil, onPromise: @escaping () -> Void,
        onReminder: @escaping () -> Void, onNote: @escaping () -> Void
    ) {
        self.onSoftPage = onSoftPage
        self.glass = glass
        self.latest = latest
        self.onPromise = onPromise
        self.onReminder = onReminder
        self.onNote = onNote
    }

    public var body: some View {
        HStack(alignment: .top, spacing: NudgeSpace.s) {
            chips
            if let latest {
                Spacer(minLength: 0)
                latest
            }
        }
    }

    private var chips: some View {
        // At large text sizes, or on a small phone, the three don't fit across: they wrap, never cut short.
        ViewThatFits(in: .horizontal) {
            row { all }
            VStack(alignment: .leading, spacing: NudgeSpace.s) {
                row {
                    chip("Promise", action: onPromise)
                    chip("Reminder", action: onReminder)
                }
                row { chip("Note", action: onNote) }
            }
            VStack(alignment: .leading, spacing: NudgeSpace.s) { all }.padding(.leading, NudgeSpace.xs)
        }
    }

    @ViewBuilder private var all: some View {
        chip("Promise", action: onPromise)
        chip("Reminder", action: onReminder)
        chip("Note", action: onNote)
    }

    private func row(@ViewBuilder _ chips: () -> some View) -> some View {
        HStack(spacing: NudgeSpace.s) { chips() }.padding(.leading, NudgeSpace.xs)
    }

    @ViewBuilder
    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        let chip = Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "plus").font(.system(size: 13, weight: .bold))
                Text(title).font(NudgeFont.body(15, .semibold, relativeTo: .subheadline))
            }
            .foregroundStyle(NudgeColor.ink)
            .padding(.horizontal, 14).padding(.vertical, 6)
            // 36 tall at the usual text size; taller as the words grow.
            .frame(minHeight: 36)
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

/// The chips on Today's sky and on the soft page, then at a large text size, wrapped, for the gallery and the snapshot
/// test.
public struct MakeChipsStates: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            MakeChips(onSoftPage: false, onPromise: {}, onReminder: {}, onNote: {})
            MakeChips(onSoftPage: true, onPromise: {}, onReminder: {}, onNote: {})
            MakeChips(onSoftPage: true, onPromise: {}, onReminder: {}, onNote: {})
                .dynamicTypeSize(.accessibility3)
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
