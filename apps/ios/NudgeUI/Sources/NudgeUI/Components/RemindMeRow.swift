import SwiftUI

/// A promise card's Remind me row (spec F4 and Q33; frame `Sheet/regular · remind me`): a bell, "Remind me" and its
/// switch, on by default; under it each ping as a small maroon pill ("6 PM", "Sat 9 AM"), tap to change, and
/// "+ Add another time". Switched off, the pings hide but are kept. With iOS's notifications off for Nudge, one quiet
/// line says so, "Notifications are off · Turn on", which opens iOS Settings (spec F11, decision 7).
public struct RemindMeRow: View {
    @Binding var isOn: Bool
    let pings: [String]
    let notificationsOff: Bool
    let changePing: (Int) -> Void
    let addPing: () -> Void
    let turnOn: () -> Void

    /// - Parameters:
    ///   - pings: each ping as the card words it ("6 PM" on the promise's day, "Sat 9 AM" another day), soonest first.
    ///   - notificationsOff: iOS won't show Nudge's notifications.
    ///   - turnOn: "Turn on" was tapped: open iOS Settings.
    public init(
        isOn: Binding<Bool>, pings: [String], notificationsOff: Bool = false, changePing: @escaping (Int) -> Void,
        addPing: @escaping () -> Void, turnOn: @escaping () -> Void = {}
    ) {
        _isOn = isOn
        self.pings = pings
        self.notificationsOff = notificationsOff
        self.changePing = changePing
        self.addPing = addPing
        self.turnOn = turnOn
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            Toggle(isOn: $isOn) {
                Label {
                    Text("Remind me").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                } icon: {
                    Image(systemName: isOn ? "bell" : "bell.slash").font(NudgeFont.textStrong)
                        .foregroundStyle(isOn ? NudgeColor.maroon : NudgeColor.inkSoft)
                }
            }
            .tint(NudgeColor.maroonFill)
            if isOn {
                // The pills wrap onto more lines when there are many, or the text is large.
                FlowLine(spacing: NudgeSpace.s) {
                    ForEach(Array(pings.enumerated()), id: \.offset) { index, ping in
                        Button {
                            changePing(index)
                        } label: {
                            Text(ping).font(NudgeFont.body(14, .heavy, relativeTo: .subheadline))
                                .foregroundStyle(NudgeColor.maroon)
                                .padding(.horizontal, 10).frame(minHeight: 30)
                                .background(NudgeColor.openRow, in: RoundedRectangle(cornerRadius: NudgeRadius.small))
                                // Keeps two pills apart when large text makes them taller than 44.
                                .padding(.vertical, 2).frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Reminder at \(ping)")
                        .accessibilityHint("Change this time")
                    }
                    Button(action: addPing) {
                        Text("+ Add another time").font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, -NudgeSpace.s)
            }
            if notificationsOff && isOn { NotificationsOffLine(turnOn: turnOn) }
        }
        .padding(.horizontal, NudgeSpace.l).padding(.vertical, NudgeSpace.m)
        .fieldBox()
    }
}

/// Every state, for previews, the gallery and the snapshot tests: a promise bubble with its bell, then Remind me on
/// with one ping, on with two, off, and on with iOS's notifications off (`.rows`). `.bell` is the bubble's small line
/// alone, with the bell and without, as the bubble's glass makes too big a picture for the repo.
public struct RemindMeStates: View {
    public enum Part: CaseIterable, Sendable { case all, bell, rows }

    let part: Part

    public init(_ part: Part = .all) { self.part = part }

    public var body: some View {
        VStack(spacing: NudgeSpace.l) {
            if part == .all {
                BubbleView(
                    Bubble(
                        id: "on", kind: .promise, eyebrow: "Promise · 7 PM", title: "Dinner with Mom", stars: 40,
                        person: .mom, reminds: true))
            }
            if part == .bell {
                VStack(alignment: .leading, spacing: NudgeSpace.s) {
                    BubbleEyebrow(text: "Promise · 7 PM", reminds: true)
                    BubbleEyebrow(text: "Promise · 7 PM", reminds: false)
                }
                .foregroundStyle(NudgeColor.maroon).padding(NudgeSpace.m)
            }
            if part != .bell {
                RemindMeRow(isOn: .constant(true), pings: ["6 PM"], changePing: { _ in }, addPing: {})
                RemindMeRow(isOn: .constant(true), pings: ["Sat 9 AM", "6 PM"], changePing: { _ in }, addPing: {})
                RemindMeRow(isOn: .constant(false), pings: ["6 PM"], changePing: { _ in }, addPing: {})
                RemindMeRow(
                    isOn: .constant(true), pings: ["6 PM"], notificationsOff: true, changePing: { _ in }, addPing: {})
            }
        }
    }
}

#Preview("Remind me") {
    ScrollView { RemindMeStates().padding(NudgeChrome.side) }.nudgeSky()
}

#Preview("Remind me, dark") {
    ScrollView { RemindMeStates().padding(NudgeChrome.side) }.nudgeSky().preferredColorScheme(.dark)
}

#Preview("Remind me, largest text") {
    ScrollView { RemindMeStates().padding(NudgeChrome.side) }.nudgeSky().dynamicTypeSize(.accessibility3)
}

#Preview("Remind me, switch it") {
    @Previewable @State var isOn = true
    RemindMeRow(isOn: $isOn, pings: ["6 PM"], changePing: { _ in }, addPing: {}).padding().nudgeSky()
}
