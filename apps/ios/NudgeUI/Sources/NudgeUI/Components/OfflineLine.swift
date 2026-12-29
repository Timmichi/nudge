import SwiftUI

/// The line under a tab's title while it shows what this phone last read (specs/020-offline; picture approved
/// 2026-12-29): "Can't reach Nudge · Last updated 9:10 PM". With no words there's no line and no space for it.
public struct OfflineLine: View {
    let words: String?
    let onSoftPage: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameter onSoftPage: Coming up, Friends and Notes; Today's sky needs the darker ink.
    public init(_ words: String?, onSoftPage: Bool) {
        self.words = words
        self.onSoftPage = onSoftPage
    }

    public var body: some View {
        VStack(spacing: 0) {
            if let words {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Image(systemName: "wifi.slash").accessibilityHidden(true)
                    Text(words).fixedSize(horizontal: false, vertical: true)
                }
                .font(NudgeFont.link)
                .foregroundStyle(onSoftPage ? NudgeColor.inkSoft : NudgeColor.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, NudgeChrome.headerSide)
                .padding(.top, 6)
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : NudgeMotion.settle, value: words)
        // Today doesn't scroll: past the size its title stops at, three rows of this left the bubbles too small to read.
        .dynamicTypeSize(...(onSoftPage ? DynamicTypeSize.accessibility5 : .xxxLarge))
    }
}

/// The line under each kind of title, with its longest words. For the previews and the snapshot test.
public struct OfflineLineStates: View {
    public init() {}

    public var body: some View {
        VStack(spacing: NudgeSpace.xxl) {
            VStack(spacing: 0) {
                TodayHeader(title: "Today", streak: 41, stars: 45, onMenu: {})
                OfflineLine("Can't reach Nudge · Last updated 9:10 PM", onSoftPage: false)
            }
            .padding(.vertical, NudgeSpace.m)
            .nudgeSky()
            PageHeaderBar(
                title: "Notes", collapse: 0, offline: "Can't reach Nudge · Last updated Tue Dec 22", onMenu: {})
            PageHeaderBar(
                title: "Friends", collapse: 0, offline: "Can't reach Nudge · 2 changes will save later", onMenu: {}
            ) {
                Chip(systemImage: "person.badge.plus", label: "Add a friend") {}
            }
        }
    }
}

#Preview("Can't reach Nudge") {
    OfflineLineStates().frame(maxHeight: .infinity, alignment: .top).nudgeSoftPage()
}

#Preview("Can't reach Nudge, dark") {
    OfflineLineStates().frame(maxHeight: .infinity, alignment: .top).nudgeSoftPage().preferredColorScheme(.dark)
}

#Preview("Can't reach Nudge, largest text") {
    ScrollView { OfflineLineStates() }.nudgeSoftPage().dynamicTypeSize(.accessibility5)
}
