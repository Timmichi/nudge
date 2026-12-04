import SwiftUI

/// One row on a settings page: a line above, the title, and an optional value and chevron (the Settings frames).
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
    let value: String?
    let style: Style
    let action: () -> Void

    public init(_ title: String, value: String? = nil, style: Style = .normal, action: @escaping () -> Void) {
        self.title = title
        self.value = value
        self.style = style
        self.action = action
    }

    public var body: some View {
        Button(role: style == .danger ? .destructive : nil, action: action) {
            HStack {
                Text(title).font(NudgeFont.body(16, .medium, relativeTo: .body)).foregroundStyle(tint)
                Spacer()
                if let value { Text(value).font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft) }
                if style == .normal {
                    Image(systemName: "chevron.right").font(NudgeFont.caption).foregroundStyle(NudgeColor.quiet)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // On the button, not its label, so the line doesn't dim with the words when pressed.
        .overlay(alignment: .top) { Rectangle().fill(NudgeColor.line).frame(height: 1) }
    }

    private var tint: Color {
        switch style {
        case .normal: NudgeColor.ink
        case .signOut: NudgeColor.maroon
        case .danger: NudgeColor.danger
        }
    }
}

#Preview("Settings rows") {
    VStack(spacing: 0) {
        SettingsRow("Your look") {}
        SettingsRow("Celebration", value: "Jump") {}
        SettingsRow("Sign out", style: .signOut) {}
        SettingsRow("Delete account", style: .danger) {}
    }
    .padding(NudgeSpace.page).background(NudgeColor.paper)
}
