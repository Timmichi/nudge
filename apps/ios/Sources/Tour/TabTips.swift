import NudgeUI
import SwiftUI

/// What a list tab's tip lights up, and what tapping it does (specs/019-first-setup, "After the tour"). Of several on
/// one tab, the first counts.
struct TabTipTarget {
    let place: Anchor<CGRect>
    let title: String
    let line: String
    let corner: CGFloat
    let action: () -> Void

    struct Key: PreferenceKey {
        static var defaultValue: [TabBar.Tab: TabTipTarget] { [:] }

        static func reduce(
            value: inout [TabBar.Tab: TabTipTarget], nextValue: () -> [TabBar.Tab: TabTipTarget]
        ) {
            value.merge(nextValue()) { first, _ in first }
        }
    }
}

extension TabBar.Tab {
    static let withTips: Set<TabBar.Tab> = [.comingUp, .friends, .notes]
}

extension EnvironmentValues {
    /// The tabs whose tip may come up now.
    @Entry var tipsDue: Set<TabBar.Tab> = []
}

extension View {
    /// - Parameter action: what a tap on this does; nil for a row that opens nothing, which is never lit up.
    func tabTip(
        _ tab: TabBar.Tab, _ title: String, line: String, corner: CGFloat = NudgeRadius.row, action: (() -> Void)?
    ) -> some View {
        modifier(TabTipMark(tab: tab, title: title, line: line, corner: corner, action: action))
    }
}

private struct TabTipMark: ViewModifier {
    let tab: TabBar.Tab
    let title: String
    let line: String
    let corner: CGFloat
    let action: (() -> Void)?
    @Environment(\.tipsDue) private var due

    func body(content: Content) -> some View {
        content.anchorPreference(key: TabTipTarget.Key.self, value: .bounds) { place in
            guard due.contains(tab), let action else { return [:] }
            return [tab: TabTipTarget(place: place, title: title, line: line, corner: corner, action: action)]
        }
    }
}
