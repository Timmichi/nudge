import NudgeUI
import SwiftUI

extension View {
    /// Puts the app's frame around the tabs (spec 009): the bottom over every tab, a frosted veil over the page while
    /// the box is open (tap it to close), a tap outside the reminders tray or search putting it away, and the drawer
    /// under the page. Only on the tabs themselves, not on a pushed
    /// page (a friend's, Settings), so the edge swipe never fights the back swipe.
    /// - Parameters:
    ///   - speaking: the mic's listening; nil in the samples, where the mic does nothing.
    ///   - reopenChat: tapping the action bar opens today's chat instead of the box when it answers true.
    ///   - onTipDone: a tab's tip was answered.
    ///   - friends: your friends, closest first, for the suggestions over the box and the list on @.
    func appFrame(
        chrome: ChromeState, speaking: Speaking?, remindersLeft: Int?, tray: AnyView = AnyView(EmptyView()),
        question: AnyView? = nil, onTipDone: @escaping (TabBar.Tab) -> Void = { _ in },
        friends: [FriendItem] = [], photos: ContactPhotos = ContactPhotos(),
        onPromise: @escaping () -> Void,
        onReminder: @escaping () -> Void = {}, onNote: @escaping () -> Void = {},
        onSend: @escaping (MentionedText) -> Void,
        onSoon: @escaping (String) -> Void,
        reopenChat: @escaping () -> Bool = { false }, @ViewBuilder drawer: () -> Drawer
    ) -> some View {
        modifier(
            AppFrame(
                chrome: chrome, speaking: speaking, remindersLeft: remindersLeft, tray: tray, question: question,
                onTipDone: onTipDone, friends: friends, photos: photos, onPromise: onPromise, onReminder: onReminder,
                onNote: onNote,
                onSend: onSend, onSoon: onSoon, reopenChat: reopenChat, drawer: drawer()))
    }
}

private struct AppFrame: ViewModifier {
    @Bindable var chrome: ChromeState
    let speaking: Speaking?
    let remindersLeft: Int?
    let tray: AnyView
    let question: AnyView?
    let onTipDone: (TabBar.Tab) -> Void
    let friends: [FriendItem]
    let photos: ContactPhotos
    let onPromise: () -> Void
    let onReminder: () -> Void
    let onNote: () -> Void
    let onSend: (MentionedText) -> Void
    let onSoon: (String) -> Void
    let reopenChat: () -> Bool
    let drawer: Drawer
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .ignoresSafeArea(.keyboard)
            // With words typed in search, a tap anywhere on the page puts the keyboard away and still reaches what's
            // there, so a result opens (spec 009, "A tap outside").
            .simultaneousGesture(
                TapGesture().onEnded { chrome.searchTyping = false },
                including: chrome.searchTyping ? .all : .subviews
            )
            .overlay { veil.nudgeFadesUnderGlass() }
            .overlay { outside }
            .overlay(alignment: .bottom) {
                BottomChrome(
                    chrome: chrome, speaking: speaking, remindersLeft: remindersLeft, tray: tray, question: question,
                    friends: friends, photos: photos, onPromise: onPromise, onReminder: onReminder, onNote: onNote,
                    onSend: onSend, onSoon: onSoon, reopenChat: reopenChat
                )
                .nudgeFadesUnderGlass()
            }
            .overlayPreferenceValue(PillInFront.Key.self) { pill in
                GeometryReader { page in
                    if let pill { inFront(pill, at: page[pill.place]) }
                }
                .animation(pill == nil ? NudgeMotion.pillOut : NudgeMotion.pillIn, value: pill?.id)
            }
            .overlayPreferenceValue(TabTipTarget.Key.self) { targets in
                if let target = targets[chrome.tab] { tip(target, on: chrome.tab) }
            }
            .environment(chrome)
            .nudgeDrawer(isOpen: $chrome.drawerOpen, edgeSwipe: !chrome.boxOpen && !chrome.searchOpen && !chrome.staged)
        { drawer }
    }

    /// The tab's tip over everything, once what it lights up is in view with the list at its top.
    private func tip(_ target: TabTipTarget, on tab: TabBar.Tab) -> some View {
        GeometryReader { safe in
            GeometryReader { page in
                let place = page[target.place]
                // A tall row at the largest text runs under the tabs: only what shows is lit.
                let bottom =
                    tab == .notes
                    ? place.maxY : page.size.height - safe.safeAreaInsets.bottom - NudgeChrome.bottomHeight
                let lit = CGRect(
                    x: place.minX, y: place.minY, width: place.width, height: min(place.maxY, bottom) - place.minY)
                let done = { withAnimation(NudgeMotion.settle) { onTipDone(tab) } }
                ZStack {
                    if bottom - place.minY >= 44, chrome.listScroll[tab] ?? 0 <= 1 {
                        TabTip(target.title, line: target.line, lit: lit, corner: target.corner) {
                            done()
                            target.action()
                        } onDone: {
                            done()
                        }
                        .onAppear { AccessibilityNotification.ScreenChanged().post() }
                        .transition(.opacity)
                    }
                }
            }
            .ignoresSafeArea()
        }
        .transition(.opacity)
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

    /// Today's pill over the tray, where the page has it. As the tray closes it fades over the page's own, so the tray
    /// never cuts across it on its way down.
    private func inFront(_ pill: PillInFront, at place: CGRect) -> some View {
        ZStack {
            if pill.shows { pill.view.transition(.asymmetric(insertion: .identity, removal: .opacity)) }
        }
        .animation(pill.shows ? nil : NudgeMotion.settle, value: pill.shows)
        .frame(width: place.width, height: place.height)
        .allowsHitTesting(pill.shows)
        .offset(x: place.minX, y: place.minY)
        .nudgeFadesUnderGlass()
        .id(pill.id)
        .transition(reduceMotion ? .opacity : .offset(y: -NudgeSpace.s).combined(with: .opacity))
    }

    /// Over the page while the reminders tray or empty search is open: a tap, or the end of a drag, anywhere on it only
    /// closes what's open, by the same morph as its own close, as with an iOS popover; the bubble or row under the
    /// finger doesn't act (spec 009, "A tap outside"). The bottom stays above it, so its buttons still work, and the
    /// pills are left out of it, so Undo works and the tray stays (Tim, 2026-12-21).
    @ViewBuilder private var outside: some View {
        if chrome.closesOnTapOutside {
            GeometryReader { page in
                Color.clear.contentShape(
                    TapOutsideArea(
                        toasts: chrome.toasts.values.flatMap(\.self), origin: page.frame(in: .global).origin))
            }
            .ignoresSafeArea()
            .gesture(DragGesture(minimumDistance: 0).onEnded { _ in closeOutside() })
            .accessibilityElement()
            .accessibilityLabel("Close")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { closeOutside() }
        }
    }

    private func closeOutside() {
        withAnimation(NudgeMotion.chrome(reduceMotion: reduceMotion)) { chrome.tappedOutside() }
    }
}
