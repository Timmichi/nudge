import SwiftUI

/// One row on a settings page: the title, an optional line under it, and an optional value and chevron (the Settings
/// frames, option B). Rows go inside a `SettingsGroup`, which draws the lines between them.
public struct SettingsRow: View {
    public enum Style: Sendable {
        /// Opens something: ink, with a chevron.
        case normal
        /// Signs you out: maroon, no chevron.
        case signOut
        /// Can't be undone: red, no chevron.
        case danger
    }

    let title: String
    let subtitle: String?
    let value: String?
    let style: Style
    let action: () -> Void

    public init(
        _ title: String, subtitle: String? = nil, value: String? = nil, style: Style = .normal,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.value = value
        self.style = style
        self.action = action
    }

    public var body: some View {
        Button(role: style == .danger ? .destructive : nil, action: action) {
            HStack(spacing: NudgeSpace.m) {
                SettingsRowTitle(title, subtitle: subtitle, tint: tint)
                if let value { Text(value).font(NudgeFont.settingsValue).foregroundStyle(NudgeColor.inkSoft) }
                if style == .normal {
                    Image(systemName: "chevron.right").font(NudgeFont.caption).foregroundStyle(NudgeColor.quiet)
                        .accessibilityHidden(true)
                }
            }
            .settingsRowPadding(hasSubtitle: subtitle != nil)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // VoiceOver: the title is the name, then the value, then the line under it as a hint.
        .accessibilityLabel(title)
        .accessibilityValue(value ?? "")
        .accessibilityHint(subtitle ?? "")
    }

    private var tint: Color {
        switch style {
        case .normal: NudgeColor.ink
        case .signOut: NudgeColor.maroon
        case .danger: NudgeColor.danger
        }
    }
}

/// A row with a small choice of options right in it, like Appearance's System, Light and Dark. Changes apply at once.
public struct SettingsChoiceRow<Value: Hashable>: View {
    let title: String
    let subtitle: String?
    let options: [(value: Value, label: String)]
    @Binding var selection: Value

    public init(
        _ title: String, subtitle: String? = nil, options: [(value: Value, label: String)], selection: Binding<Value>
    ) {
        self.title = title
        self.subtitle = subtitle
        self.options = options
        self._selection = selection
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            HStack(spacing: NudgeSpace.m) {
                Text(title).font(NudgeFont.settingsTitle).foregroundStyle(NudgeColor.ink)
                Spacer(minLength: 0)
                SegmentedChoice(options: options, selection: $selection)
            }
            if let subtitle {
                Text(subtitle).font(NudgeFont.settingsSubtitle).foregroundStyle(NudgeColor.inkSoft)
            }
        }
        .settingsRowPadding(hasSubtitle: true)
    }
}

/// The small track of options in a `SettingsChoiceRow`. VoiceOver reads each option as a button, the chosen one as
/// selected.
private struct SegmentedChoice<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let chosen = option.value == selection
                Button {
                    selection = option.value
                } label: {
                    Text(option.label).font(NudgeFont.body(14, .semibold, relativeTo: .subheadline))
                        .foregroundStyle(chosen ? NudgeColor.ink : NudgeColor.inkSoft)
                        .padding(.vertical, 6).padding(.horizontal, NudgeSpace.m)
                        .background {
                            if chosen {
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(scheme == .dark ? Color.white.opacity(0.14) : Color.white)
                                    .shadow(
                                        color: NudgeColor.ink.opacity(scheme == .dark ? 0 : 0.12), radius: 1.5, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .padding(2)
        .background(
            scheme == .dark ? Color.white.opacity(0.05) : Color(hex: 0xEEF1F6),
            in: RoundedRectangle(cornerRadius: NudgeRadius.small))
    }
}

/// A rounded card of settings rows with an optional small label above it ("LOOK"); lines go between the rows.
public struct SettingsGroup<Content: View>: View {
    let label: String?
    let content: Content
    @Environment(\.colorScheme) private var scheme

    public init(_ label: String? = nil, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            if let label {
                Text(label).textCase(.uppercase).font(NudgeFont.body(12, .heavy, relativeTo: .caption))
                    .tracking(0.8).foregroundStyle(NudgeColor.quiet).padding(.horizontal, NudgeSpace.l)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        row.overlay(alignment: .top) {
                            if index > 0 { Rectangle().fill(NudgeColor.ink.opacity(0.07)).frame(height: 1) }
                        }
                    }
                }
            }
            .padding(.horizontal, NudgeSpace.l)
            .background(scheme == .dark ? Color.white.opacity(0.05) : Color.white, in: card)
            .overlay(card.strokeBorder(scheme == .dark ? Color.white.opacity(0.12) : NudgeColor.ink.opacity(0.08)))
        }
    }

    private var card: RoundedRectangle { RoundedRectangle(cornerRadius: NudgeRadius.row) }
}

extension View {
    /// A settings page's background: a pale grey in light, the Obsidian sky in dark.
    public func settingsBackground() -> some View { modifier(SettingsBackground()) }

    fileprivate func settingsRowPadding(hasSubtitle: Bool) -> some View {
        padding(.vertical, hasSubtitle ? NudgeSpace.m : 15).frame(minHeight: 52)
    }
}

private struct SettingsBackground: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.background {
            if scheme == .dark {
                NudgeColor.sky.ignoresSafeArea()
            } else {
                Color(hex: 0xF2F4F8).ignoresSafeArea()
            }
        }
    }
}

/// A row's title and the line under it.
private struct SettingsRowTitle: View {
    let title: String
    let subtitle: String?
    let tint: Color

    init(_ title: String, subtitle: String?, tint: Color) {
        self.title = title
        self.subtitle = subtitle
        self.tint = tint
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(NudgeFont.settingsTitle).foregroundStyle(tint)
            if let subtitle {
                Text(subtitle).font(NudgeFont.settingsSubtitle).foregroundStyle(NudgeColor.inkSoft)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private enum Appearance: Hashable { case system, light, dark }

#Preview("Settings groups") {
    @Previewable @State var look = Appearance.system
    VStack(spacing: NudgeSpace.xl) {
        SettingsGroup {
            SettingsRow("Your look", value: "3") {}
            SettingsRow("Celebration", value: "Jump") {}
        }
        SettingsGroup("Look") {
            SettingsChoiceRow(
                "Appearance", subtitle: "Dark is Obsidian. Changes right away.",
                options: [(.system, "System"), (.light, "Light"), (.dark, "Dark")], selection: $look)
        }
        SettingsGroup {
            SettingsRow("Sign out", style: .signOut) {}
            SettingsRow("Delete account", subtitle: "Everything goes. Asks you first.", style: .danger) {}
        }
    }
    .padding(NudgeSpace.l).frame(maxHeight: .infinity).settingsBackground()
}
