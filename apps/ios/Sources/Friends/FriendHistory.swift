import NudgeUI
import SwiftUI

/// "With Leo" on a friend's page (specs/003-friends, "Friend history"; board "Flame rules, every step · Leo's page"):
/// the latest 5 things that happened, then the rest a page at a time. Nothing at all until something has.
struct FriendHistory: View {
    /// How many show before "Show more".
    private static let latest = 5

    /// The friend's, as the page's sentences say it.
    let name: String
    let history: FriendHistoryStore
    /// How many times "13 of 16" brought you here. Once it has, the list is open and VoiceOver reads from its title.
    var visits = 0
    @State private var opened = false
    @AccessibilityFocusState private var readsTitle: Bool

    var body: some View {
        if !history.items.isEmpty {
            VStack(alignment: .leading, spacing: NudgeSpace.s) {
                Text("With \(name)").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                    .accessibilityAddTraits(.isHeader).accessibilityFocused($readsTitle)
                // One child, so the group draws no lines between them (the board has none).
                SettingsGroup {
                    VStack(alignment: .leading, spacing: NudgeSpace.s) {
                        ForEach(showsAll ? history.items : Array(history.items.prefix(Self.latest))) {
                            FriendHistoryRow(item: $0, name: name)
                        }
                        if hasMore { showMore }
                    }
                    .padding(.top, NudgeSpace.m).padding(.bottom, hasMore ? 0 : NudgeSpace.m)
                }
                if let problem = history.problem {
                    Text(problem).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
                }
            }
            .onChange(of: visits) { readsTitle = true }
        }
    }

    private var showsAll: Bool { opened || visits > 0 }
    private var hasMore: Bool { history.next != nil || (!showsAll && history.items.count > Self.latest) }

    private var showMore: some View {
        Button {
            if showsAll { Task { await history.more() } } else { opened = true }
        } label: {
            Text("Show more").font(NudgeFont.buttonQuiet).foregroundStyle(NudgeColor.inkSoft)
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(history.readsMore)
    }
}

/// What it was, its day, and the stars it added.
private struct FriendHistoryRow: View {
    let item: FriendHistoryItem
    let name: String

    var body: some View {
        HStack(spacing: NudgeSpace.m) {
            // No bigger than its column, or at large text it covers the words.
            icon.font(NudgeFont.settingsTitle).foregroundStyle(isAmber ? NudgeColor.drifting : NudgeColor.inkSoft)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title(name)).font(NudgeFont.settingsTitle).foregroundStyle(NudgeColor.ink)
                Text(item.dayLine).font(NudgeFont.settingsSubtitle).foregroundStyle(NudgeColor.inkSoft)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let stars = item.stars {
                HStack(spacing: NudgeSpace.xs) {
                    RainbowStar(size: 16, relativeTo: .body)
                    Text(StarCount.shown(stars)).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                }
                .fixedSize()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [item.title(name), item.dayLine, item.stars.map { "\(StarCount.shown($0)) stars" }].compactMap { $0 }
                .joined(separator: ", "))
    }

    @ViewBuilder private var icon: some View {
        switch item.what {
        case .did(let kind): Image(systemName: kind.systemImage)
        case .kept, .keptLate: Image.promiseMark.resizable().scaledToFit().frame(width: 20, height: 20)
        case .late: Image(systemName: "calendar.badge.exclamationmark")
        case .missed, .letGo: Image(systemName: "xmark.circle")
        case .theyCancelled, .calledOff: Image(systemName: "calendar.badge.minus")
        }
    }

    /// The ones that were late or not kept. What cost nothing is quiet, like what you did.
    private var isAmber: Bool {
        switch item.what {
        case .late, .missed, .letGo: true
        case .did, .kept, .keptLate, .theyCancelled, .calledOff: false
        }
    }
}
