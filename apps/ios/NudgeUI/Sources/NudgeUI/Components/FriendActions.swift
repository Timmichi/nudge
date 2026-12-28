import SwiftUI

/// What to do for this friend, side by side at the top of their sheet; two by two at the largest text sizes.
public struct FriendActions: View {
    public struct Action {
        let title: String
        let systemImage: String
        let label: String
        let act: () -> Void

        /// - Parameter label: what VoiceOver says ("Caught up with Leo").
        public init(_ title: String, systemImage: String, label: String, act: @escaping () -> Void) {
            self.title = title
            self.systemImage = systemImage
            self.label = label
            self.act = act
        }
    }

    let actions: [Action]
    @Environment(\.dynamicTypeSize) private var typeSize
    /// One height for every icon, so the words under them line up.
    @ScaledMetric(relativeTo: .body) private var iconHeight: CGFloat = 20

    /// - Parameter actions: the first is the one that does something for them, so its icon is maroon.
    public init(_ actions: [Action]) { self.actions = actions }

    public var body: some View {
        let across = typeSize.isAccessibilitySize ? 2 : actions.count
        LazyVGrid(columns: Array(repeating: GridItem(spacing: NudgeSpace.s), count: across), spacing: NudgeSpace.s) {
            ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
                Button(action: action.act) {
                    VStack(spacing: 5) {
                        Image(systemName: action.systemImage).font(NudgeFont.body(17, .semibold, relativeTo: .body))
                            .foregroundStyle(index == 0 ? NudgeColor.maroon : NudgeColor.ink)
                            .frame(height: iconHeight)
                        Text(action.title).font(NudgeFont.body(12.5, .semibold, relativeTo: .caption))
                            .foregroundStyle(NudgeColor.ink).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .padding(.horizontal, NudgeSpace.xs).padding(.vertical, NudgeSpace.s)
                    .frame(maxWidth: .infinity, minHeight: 62)
                    .nudgeCard(radius: NudgeRadius.row)
                    .contentShape(RoundedRectangle(cornerRadius: NudgeRadius.row))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(action.label)
            }
        }
    }
}

/// The four on a friend's page.
public struct FriendActionsStates: View {
    public init() {}

    public var body: some View {
        FriendActions([
            .init("Caught up", systemImage: "checkmark", label: "Caught up with them") {},
            .init("Promise", systemImage: "calendar.badge.plus", label: "New promise") {},
            .init("Reminder", systemImage: "bell", label: "New reminder") {},
            .init("Note", systemImage: "square.and.pencil", label: "New note") {},
        ])
    }
}

#Preview("What to do for a friend") { FriendActionsStates().padding().background(NudgeColor.softPage) }
