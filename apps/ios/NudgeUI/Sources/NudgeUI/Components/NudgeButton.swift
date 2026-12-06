import SwiftUI

/// The buttons from the final screens' sheets: one main action, outlined actions beside it, and quiet links.
public struct NudgeButton: View {
    public enum Kind: Sendable {
        /// The one main action on a sheet ("Already showed up"): maroon, filled.
        case main
        /// Other actions ("Show up now", "Call it off"): white with a maroon edge.
        case outlined
        /// A calm alternative ("Keep it as it was"): soft grey, filled.
        case soft
        /// A link under the buttons ("Make it a reminder instead"): words only.
        case quiet
        /// Something that can't be undone ("Delete account"): red, filled.
        case danger
    }

    let title: String
    let systemImage: String?
    let kind: Kind
    let isLoading: Bool
    let action: () -> Void

    public init(
        _ title: String, systemImage: String? = nil, kind: Kind = .main, isLoading: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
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
            HStack(spacing: 6) {
                if isLoading {
                    ProgressView().tint(kind.foreground)
                } else if let systemImage {
                    Image(systemName: systemImage).font(NudgeFont.button).accessibilityHidden(true)
                }
                Text(title).font(NudgeFont.button)
            }
            .frame(maxWidth: kind == .quiet ? nil : .infinity)
        }
        .buttonStyle(NudgeButtonStyle(kind: kind))
        // Busy, not unavailable: it ignores taps without fading.
        .allowsHitTesting(!isLoading)
        .accessibilityAddTraits(isLoading ? .updatesFrequently : [])
    }
}

private struct NudgeButtonStyle: ButtonStyle {
    let kind: NudgeButton.Kind
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .foregroundStyle(kind.foreground)
            .frame(minHeight: 44)
            .padding(.horizontal, kind == .quiet ? 0 : NudgeSpace.l)
            .background {
                switch kind {
                case .main: Capsule().fill(NudgeColor.maroonFill)
                case .danger: Capsule().fill(NudgeColor.dangerFill)
                case .outlined:
                    Capsule().fill(NudgeColor.paper).overlay(Capsule().strokeBorder(NudgeColor.maroon, lineWidth: 1.5))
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
        case .quiet: NudgeColor.inkSoft
        }
    }
}

#Preview("Buttons") {
    VStack(spacing: NudgeSpace.m) {
        NudgeButton("Already showed up", systemImage: "checkmark") {}
        NudgeButton("Delete account", systemImage: "trash", kind: .danger) {}
        HStack(spacing: NudgeSpace.s) {
            NudgeButton("Show up now", systemImage: "paperplane", kind: .outlined) {}
            NudgeButton("Call it off", systemImage: "xmark", kind: .outlined) {}
        }
        NudgeButton("Keep it as it was", kind: .soft) {}
        NudgeButton("Make it a reminder instead", kind: .quiet) {}
        NudgeButton("Saving", kind: .main, isLoading: true) {}
        NudgeButton("Can't tap me", kind: .main) {}.disabled(true)
    }
    .padding()
    .background(NudgeColor.background)
}
