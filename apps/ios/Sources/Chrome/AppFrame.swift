import NudgeUI
import SwiftUI

extension View {
    /// Puts the app's frame around the tabs (spec 009): the bottom over every tab, a frosted veil over the page while
    /// the box is open (tap it to close), and the drawer under the page. Only on the tabs themselves, not on a pushed
    /// page (a friend's, Settings), so the edge swipe never fights the back swipe.
    func appFrame(
        chrome: ChromeState, remindersLeft: Int?, onReminders: @escaping () -> Void, onPromise: @escaping () -> Void,
        onSoon: @escaping (String) -> Void, @ViewBuilder drawer: () -> Drawer
    ) -> some View {
        modifier(
            AppFrame(
                chrome: chrome, remindersLeft: remindersLeft, onReminders: onReminders, onPromise: onPromise,
                onSoon: onSoon, drawer: drawer()))
    }
}

private struct AppFrame: ViewModifier {
    @Bindable var chrome: ChromeState
    let remindersLeft: Int?
    let onReminders: () -> Void
    let onPromise: () -> Void
    let onSoon: (String) -> Void
    let drawer: Drawer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .ignoresSafeArea(.keyboard)
            .overlay { veil }
            .overlay(alignment: .bottom) {
                // Today still draws its own bottom until it moves to the frame.
                if chrome.tab != .today {
                    BottomChrome(
                        chrome: chrome, remindersLeft: remindersLeft, onReminders: onReminders, onPromise: onPromise,
                        onSoon: onSoon)
                }
            }
            .environment(chrome)
            .nudgeDrawer(isOpen: $chrome.drawerOpen, edgeSwipe: !chrome.boxOpen && !chrome.searchOpen) { drawer }
    }

    @ViewBuilder private var veil: some View {
        if chrome.boxOpen {
            Rectangle().fill(.ultraThinMaterial).opacity(0.55).ignoresSafeArea()
                .onTapGesture {
                    withAnimation(NudgeMotion.chrome(reduceMotion: reduceMotion)) { chrome.boxOpen = false }
                }
                .accessibilityLabel("Close")
                .accessibilityAddTraits(.isButton)
                // VoiceOver closes it directly, rather than tapping the veil's middle, where the box may sit.
                .accessibilityAction {
                    withAnimation(NudgeMotion.chrome(reduceMotion: reduceMotion)) { chrome.boxOpen = false }
                }
                .transition(.opacity)
        }
    }
}
