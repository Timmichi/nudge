import SwiftUI
import UIKit

/// One row on a settings page: the title, an optional line under it, and an optional value and chevron (the Settings
/// frames, option B). Rows go inside a `SettingsGroup`, which draws the lines between them.
public struct SettingsRow: View {
    public enum Style: Sendable {
        /// Opens something: ink, with a chevron.
        case normal
        /// Signs you out: ink like any row, no chevron (maroon is only for promise things, 2026-12-07).
        case signOut
        /// Can't be undone: red, no chevron.
        case danger
    }

    let title: String
    let subtitle: String?
    let value: String?
    let style: Style
    /// It's at work: a spinner at its end, and more taps do nothing.
    let isLoading: Bool
    let action: () -> Void

    public init(
        _ title: String, subtitle: String? = nil, value: String? = nil, style: Style = .normal,
        isLoading: Bool = false, action: @escaping () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.value = value
        self.style = style
        self.isLoading = isLoading
        self.action = action
    }

    public var body: some View {
        Button(role: style == .danger ? .destructive : nil) {
            if !isLoading { action() }
        } label: {
            HStack(spacing: NudgeSpace.m) {
                SettingsRowTitle(title, subtitle: subtitle, tint: tint)
                if let value { Text(value).font(NudgeFont.settingsValue).foregroundStyle(NudgeColor.inkSoft) }
                if isLoading {
                    ProgressView().tint(tint)
                } else if style == .normal {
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
        case .signOut: NudgeColor.ink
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
            // Side by side when it fits; at large text sizes the options go under the title.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: NudgeSpace.m) {
                    titleText
                    Spacer(minLength: 0)
                    choice
                }
                VStack(alignment: .leading, spacing: NudgeSpace.s) {
                    titleText
                    choice
                }
            }
            if let subtitle {
                Text(subtitle).font(NudgeFont.settingsSubtitle).foregroundStyle(NudgeColor.inkSoft)
            }
        }
        .settingsRowPadding(hasSubtitle: subtitle != nil)
    }

    private var titleText: some View {
        Text(title).font(NudgeFont.settingsTitle).foregroundStyle(NudgeColor.ink).fixedSize()
    }

    private var choice: some View { SegmentedChoice(title: title, options: options, selection: $selection) }
}

/// The small track of options in a `SettingsChoiceRow`. VoiceOver reads each option as a button, the chosen one as
/// selected.
private struct SegmentedChoice<Value: Hashable>: View {
    let title: String
    let options: [(value: Value, label: String)]
    @Binding var selection: Value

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
                                RoundedRectangle(cornerRadius: 8).fill(NudgeColor.choiceThumb)
                                    .shadow(color: NudgeColor.choiceThumbShadow, radius: 1.5, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .padding(2)
        .background(NudgeColor.choiceTrack, in: RoundedRectangle(cornerRadius: NudgeRadius.small))
        // VoiceOver: "Appearance" first, then each option, so "Dark, selected" has its context.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// A settings row with a switch, and an optional time beside it (board "Settings/notifications", Tim 2026-12-20):
/// tap the time to change it in iOS's small time picker, in 5-minute steps; flip the switch to turn it off. Off, the
/// time stays where it is, greyed and not tappable, so the card never changes size. `dimmed` when iOS Settings blocks
/// the app's notifications: the row stays as chosen and can still be changed.
public struct SettingsSwitchRow: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool
    let time: Binding<Date>?
    let dimmed: Bool

    public init(
        _ title: String, subtitle: String, isOn: Binding<Bool>, time: Binding<Date>? = nil, dimmed: Bool = false
    ) {
        self.title = title
        self.subtitle = subtitle
        self._isOn = isOn
        self.time = time
        self.dimmed = dimmed
    }

    public var body: some View {
        HStack(spacing: NudgeSpace.m) {
            SettingsRowTitle(title, subtitle: subtitle, tint: NudgeColor.ink)
            if let time {
                // Off, VoiceOver skips the greyed time, which can't be changed; the switch says it's off.
                TimeChip(time: time, isOn: isOn).fixedSize().accessibilityLabel("\(title) time")
                    .accessibilityHidden(!isOn)
            }
            Toggle(isOn: $isOn) { EmptyView() }.labelsHidden().tint(NudgeColor.maroonFill).accessibilityLabel(title)
                .accessibilityHint(subtitle)
        }
        .settingsRowPadding(hasSubtitle: true)
        .opacity(dimmed ? 0.5 : 1)
    }
}

/// iOS's compact time picker, which SwiftUI's `DatePicker` can't set to 5-minute steps. It saves as soon as the wheel
/// stops. The time given must be on a 5-minute mark (the server's defaults are; this picker only makes such times),
/// or the wheel would show a time other than the one kept.
private struct TimeChip: UIViewRepresentable {
    @Binding var time: Date
    /// The row's switch. Not SwiftUI's `disabled`, which gives the picker iOS's own disabled look.
    let isOn: Bool

    func makeUIView(context: Context) -> UIDatePicker {
        let picker = UIDatePicker()
        picker.datePickerMode = .time
        picker.preferredDatePickerStyle = .compact
        picker.minuteInterval = 5
        // While the wheel is open the time shows in ink, not iOS's blue (blue is only for nudges).
        picker.tintColor = UIColor(NudgeColor.ink)
        picker.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        return picker
    }

    func updateUIView(_ picker: UIDatePicker, context: Context) {
        context.coordinator.time = $time
        if picker.date != time { picker.date = time }
        // Off: greyed and still, its grey box kept. iOS's own disabled look drops the box and keeps the time black.
        picker.isUserInteractionEnabled = isOn
        picker.alpha = isOn ? 1 : 0.4
    }

    /// The compact picker's own size: SwiftUI otherwise gives it none, and the time doesn't show.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView picker: UIDatePicker, context: Context) -> CGSize? {
        picker.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
    }

    func makeCoordinator() -> Coordinator { Coordinator(time: $time) }

    @MainActor final class Coordinator: NSObject {
        var time: Binding<Date>
        init(time: Binding<Date>) { self.time = time }
        @objc func changed(_ picker: UIDatePicker) { time.wrappedValue = picker.date }
    }
}

/// Every state, for previews, the gallery and the snapshot tests: all on, one off (its time greyed in place), and
/// dimmed while iOS Settings blocks notifications. The times are iOS's own picker, which a snapshot can't draw.
public struct SettingsSwitchStates: View {
    public init() {}

    public var body: some View {
        let six = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: .now) ?? .now
        VStack(spacing: NudgeSpace.l) {
            ForEach(0..<3) { state in
                SettingsGroup {
                    SettingsSwitchRow(
                        "Still open", subtitle: "When something on Today isn't answered yet",
                        isOn: .constant(state != 1), time: .constant(six), dimmed: state == 2)
                    SettingsSwitchRow(
                        "Check-in warning", subtitle: "About an hour before a check-in closes", isOn: .constant(true),
                        dimmed: state == 2)
                }
            }
        }
    }
}

/// A rounded card of settings rows with an optional small label above it ("LOOK"); lines go between the rows.
public struct SettingsGroup<Content: View>: View {
    let label: String?
    let content: Content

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
                            if index > 0 { Rectangle().fill(NudgeColor.settingsDivider).frame(height: 1) }
                        }
                    }
                }
            }
            .padding(.horizontal, NudgeSpace.l)
            .background(NudgeColor.settingsCard, in: card)
            .overlay(card.strokeBorder(NudgeColor.settingsCardEdge))
        }
    }

    private var card: RoundedRectangle { RoundedRectangle(cornerRadius: NudgeRadius.row) }
}

extension View {
    /// A settings page's background: a pale grey in light, the Obsidian sky in dark.
    public func settingsBackground() -> some View { modifier(SettingsBackground()) }

    fileprivate func settingsRowPadding(hasSubtitle: Bool) -> some View {
        padding(.vertical, hasSubtitle ? NudgeSpace.m : 15).frame(minHeight: 52)
            // A row that gains its second line while it's showing grows for it, never squeezed back to one line. One
            // without can still give its room to the words around it ("See all 5" under what Nudge knows).
            .fixedSize(horizontal: false, vertical: hasSubtitle)
    }
}

/// Settings stands on the plain page, like Friends and Coming up (Tim, 2026-12-13); its cards keep their edge.
private struct SettingsBackground: ViewModifier {
    func body(content: Content) -> some View {
        content.nudgeSoftPage()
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

#Preview("Switch rows") {
    ScrollView { SettingsSwitchStates().padding(NudgeSpace.l) }.settingsBackground()
}

#Preview("Switch rows, dark") {
    ScrollView { SettingsSwitchStates().padding(NudgeSpace.l) }.settingsBackground().preferredColorScheme(.dark)
}

#Preview("Switch rows, largest text") {
    ScrollView { SettingsSwitchStates().padding(NudgeSpace.l) }.settingsBackground().dynamicTypeSize(.accessibility3)
}

#Preview("Switch row, try it") {
    @Previewable @State var isOn = true
    @Previewable @State var time = Calendar.current.date(bySettingHour: 21, minute: 0, second: 0, of: .now) ?? .now
    SettingsGroup {
        SettingsSwitchRow(
            "Evening review", subtitle: "Tomorrow's promises, while you can still move them", isOn: $isOn, time: $time)
    }
    .padding().settingsBackground()
}
