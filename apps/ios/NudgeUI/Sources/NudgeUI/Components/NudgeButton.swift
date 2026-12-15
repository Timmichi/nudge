import SwiftUI

/// The buttons from the final screens' sheets: one main action, outlined actions beside it, and quiet links.
public struct NudgeButton: View {
    public enum Kind: Sendable {
        /// The one main action on a sheet ("Already showed up"): maroon, filled.
        case main
        /// Other actions that do something for the friend ("Promise", "Show up now"): white with a maroon edge (decided
        /// 2026-12-13).
        case outlined
        /// Setting a nudge or a promise aside ("Not today", "Skip", "Call it off"): white with a soft grey edge, ink-soft words at medium weight.
        case setAside
        /// A calm alternative ("Keep it as it was"): soft grey, filled.
        case soft
        /// A link under the buttons ("Make it a reminder instead"): words only.
        case quiet
        /// Something that can't be undone ("Delete account"): red, filled.
        case danger
    }

    let title: String
    let detail: String?
    let systemImage: String?
    let person: Bubble.Person?
    let kind: Kind
    let isLoading: Bool
    let action: () -> Void

    /// - Parameters:
    ///   - detail: a small second line under the title, saying what the choice costs ("Counts as broken", "No
    ///     penalty"). The button grows to fit it.
    public init(
        _ title: String, detail: String? = nil, systemImage: String? = nil, kind: Kind = .main,
        isLoading: Bool = false, action: @escaping () -> Void
    ) {
        self.init(
            title, detail: detail, systemImage: systemImage, person: nil, kind: kind, isLoading: isLoading,
            action: action)
    }

    /// A choice about a friend ("Jeun cancelled"), with their face (contact photo, or their ghost) before the words.
    public init(
        _ title: String, detail: String? = nil, person: Bubble.Person, kind: Kind = .main, isLoading: Bool = false,
        action: @escaping () -> Void
    ) {
        self.init(
            title, detail: detail, systemImage: nil, person: person, kind: kind, isLoading: isLoading,
            action: action)
    }

    private init(
        _ title: String, detail: String?, systemImage: String?, person: Bubble.Person?, kind: Kind,
        isLoading: Bool, action: @escaping () -> Void
    ) {
        self.title = title
        self.detail = detail
        self.systemImage = systemImage
        self.person = person
        self.kind = kind
        self.isLoading = isLoading
        self.action = action
    }

    public var body: some View {
        // VoiceOver says a danger button can't be undone, not only its colour. A VoiceOver double-tap still reaches a
        // loading button, so the action itself waits too.
        Button(role: kind == .danger ? .destructive : nil) {
            if !isLoading { action() }
        } label: {
            HStack(spacing: detail == nil ? 6 : NudgeSpace.s) {
                if isLoading {
                    ProgressView().tint(kind.foreground)
                } else if let person {
                    FriendFace(name: person.name, photo: person.photo, size: NudgeButton.faceSize)
                } else if let systemImage {
                    Image(systemName: systemImage).font(font).accessibilityHidden(true)
                }
                if let detail {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(font)
                        Text(detail).font(NudgeFont.caption).foregroundStyle(kind.detail)
                    }
                    .multilineTextAlignment(.leading)
                } else {
                    Text(title).font(font)
                }
            }
            .frame(maxWidth: kind == .quiet ? nil : .infinity)
        }
        .buttonStyle(NudgeButtonStyle(kind: kind, tall: detail != nil))
        // Busy, not unavailable: it ignores taps without fading.
        .allowsHitTesting(!isLoading)
        .accessibilityAddTraits(isLoading ? .updatesFrequently : [])
    }

    private var font: Font { kind == .setAside ? NudgeFont.buttonQuiet : NudgeFont.button }

    /// A friend's face before a button's words.
    static let faceSize: CGFloat = 28
}

private struct NudgeButtonStyle: ButtonStyle {
    let kind: NudgeButton.Kind
    /// With a second line: taller, with room above and below the two lines.
    let tall: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .foregroundStyle(kind.foreground)
            // 52, as drawn (2026-12-15); a quiet text link keeps 44, the least a tap target can be.
            .frame(minHeight: kind == .quiet ? 44 : tall ? 62 : 52)
            .padding(.vertical, tall ? NudgeSpace.xs : 0)
            .padding(.horizontal, kind == .quiet ? 0 : NudgeSpace.l)
            .background {
                switch kind {
                case .main: Capsule().fill(NudgeColor.maroonFill)
                case .danger: Capsule().fill(NudgeColor.dangerFill)
                case .outlined:
                    Capsule().fill(NudgeColor.paper).overlay(Capsule().strokeBorder(NudgeColor.maroon, lineWidth: 1.5))
                case .setAside:
                    Capsule().fill(NudgeColor.paper).overlay(
                        Capsule().strokeBorder(NudgeColor.chipEdge, lineWidth: 1.5))
                case .soft: Capsule().fill(NudgeColor.ink.opacity(0.07))
                case .quiet: EmptyView()
                }
            }
            .contentShape(Capsule())
            .opacity(isEnabled ? (pressed ? 0.75 : 1) : 0.4)
            .scaleEffect(pressed && kind != .quiet ? 0.97 : 1)
            .animation(NudgeMotion.settle, value: pressed)
    }
}

extension NudgeButton.Kind {
    fileprivate var foreground: Color {
        switch self {
        case .main, .danger: .white
        case .outlined: NudgeColor.maroon
        case .soft: NudgeColor.ink
        case .quiet, .setAside: NudgeColor.inkSoft
        }
    }

    /// A second line's colour: quieter than the title.
    fileprivate var detail: Color {
        switch self {
        case .main, .danger: .white.opacity(0.85)
        case .outlined: NudgeColor.maroon.opacity(0.8)
        case .soft, .quiet, .setAside: NudgeColor.inkSoft.opacity(0.8)
        }
    }
}

/// A nudge's sheet's four actions: Did it the one main button, Show up now and Promise maroon outlines (they do
/// something for the friend), Not today quiet (decided 2026-12-13).
struct NudgeSheetActions: View {
    var body: some View {
        VStack(spacing: NudgeSheetSpace.buttonGap) {
            HStack(spacing: NudgeSheetSpace.buttonGap) {
                NudgeButton("Did it", systemImage: "checkmark") {}
                NudgeButton("Show up now", systemImage: "paperplane", kind: .outlined) {}
            }
            HStack(spacing: NudgeSheetSpace.buttonGap) {
                NudgeButton("Promise", systemImage: "calendar.badge.plus", kind: .outlined) {}
                NudgeButton("Not today", systemImage: "moon", kind: .setAside) {}
            }
        }
    }
}

#Preview("Buttons") {
    VStack(spacing: NudgeSpace.m) {
        NudgeButton("Already showed up", systemImage: "checkmark") {}
        NudgeButton("Delete account", systemImage: "trash", kind: .danger) {}
        HStack(spacing: NudgeSpace.s) {
            NudgeButton("Show up now", systemImage: "paperplane", kind: .outlined) {}
            NudgeButton("Call it off", systemImage: "xmark", kind: .setAside) {}
        }
        NudgeButton("Keep it as it was", kind: .soft) {}
        NudgeButton("Make it a reminder instead", kind: .quiet) {}
        NudgeSheetActions()
        NudgeButton("Call it off", detail: "Counts as broken", systemImage: "xmark", kind: .setAside) {}
        NudgeButton("Jeun cancelled", detail: "No penalty", person: .init(name: "Jeun"), kind: .setAside) {}
        NudgeButton("Saving", kind: .main, isLoading: true) {}
        NudgeButton("Can't tap me", kind: .main) {}.disabled(true)
    }
    .padding()
    .background(NudgeColor.background)
}
