import NudgeUI
import SwiftUI

/// The bottom of every tab (spec 009), one glass group so its pieces morph into each other: one tab bar for every tab;
/// above it on Today the action bar's pill and the reminders button with the make chips over them, the reminders tray
/// rising from the button; on the
/// other tabs Nudge's orb and search, or all in one row once the list has condensed. The box and search ride up on the
/// keyboard; the rest stays at the bottom.
struct BottomChrome: View {
    @Bindable var chrome: ChromeState
    /// The mic's listening; nil in the samples, where the mic does nothing.
    let speaking: Speaking?
    /// The reminders button's number; nil hides it (until Today has loaded).
    let remindersLeft: Int?
    /// Today's reminders tray, rising from the button.
    let tray: AnyView
    /// "＋ Promise": the new-promise card.
    let onPromise: () -> Void
    /// "＋ Reminder": the reminder card.
    let onReminder: () -> Void
    /// "＋ Note": today's page in Notes, ready to type.
    let onNote: () -> Void
    /// Send: the words go to the chat, which grows out of the box (spec 010). The box stays open under the chat with the
    /// words, keeping the keyboard until the chat's own box takes it; closing the chat empties and closes it.
    let onSend: (String) -> Void
    /// A short line in the pill: what isn't built yet, or why the words weren't sent.
    let onSoon: (String) -> Void
    /// Tapping the action bar: opens today's chat and answers true when it has anything in it (spec 010, "One running
    /// chat"); false opens the box.
    var reopenChat: () -> Bool = { false }
    @Namespace private var glass
    @FocusState private var typing: Bool
    /// The page's height with nothing docked, and the room above the keyboard last time it was up: the box grows to
    /// half of that room (Tim, 2026-12-15), or half the page while no keyboard has come up (a hardware keyboard).
    @State private var page: CGFloat?
    @State private var aboveKeyboard: CGFloat?
    /// Search's field has the keyboard, kept in step with `chrome.searchTyping` so a tap outside can put it away.
    @FocusState private var searching: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var onToday: Bool { chrome.tab == .today }
    /// Only a list condenses its bottom.
    private var condensed: Bool { chrome.condensed && !onToday }
    private var docked: Bool { chrome.boxOpen || chrome.searchOpen }

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            if chrome.boxOpen {
                box
            } else if chrome.searchOpen {
                DockedSearchField(searchPrompt, text: $chrome.searchText, focused: $searching) {
                    withAnimation(motion) { chrome.closeSearch() }
                }
                .glassEffectID("search", in: glass)
                .padding(.horizontal, NudgeSpace.xs)
            } else {
                bottom
            }
        }
        .nudgeChromeShadow(onSoftPage: !onToday)
        // A tray row's details bubble, over the tray and outside its glass. A tap on it reaches the tray, which closes it.
        .overlayPreferenceValue(TrayPeek.Key.self) { peek in
            GeometryReader { bottom in
                if let peek {
                    ReminderDetailsPeek(details: peek.details)
                        .padding(.leading, peek.leading)
                        .offset(x: bottom[peek.row].minX, y: bottom[peek.row].maxY + NudgeSpace.s)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .topLeading)))
                }
            }
            .animation(NudgeMotion.settle, value: peek?.details)
        }
        .padding(.horizontal, docked ? NudgeChrome.keyboardInset : NudgeChrome.side)
        .padding(.bottom, docked ? NudgeChrome.keyboardInset : 0)
        // All the room the frame gives, the pieces at its bottom, so the box knows how far it may grow. The empty room
        // above them takes no taps.
        .frame(maxHeight: .infinity, alignment: .bottom)
        // Docked, the height only counts once the keyboard is up: before it rises it's still the whole page, and a box
        // reopened with long words would open tall, then shrink.
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: { height in
            if !docked {
                page = height
            } else if let page, height < page - 150 {
                aboveKeyboard = height
            }
        }
        // Only the box, search and the tray while its words change ride on the keyboard.
        .ignoresSafeArea(.keyboard, edges: docked || chrome.trayTyping ? [] : .bottom)
        .animation(motion, value: chrome.boxOpen)
        .animation(motion, value: chrome.searchOpen)
        .animation(motion, value: chrome.condensed)
        .animation(motion, value: chrome.trayOpen)
        .animation(motion, value: chrome.trayTyping)
        .animation(NudgeMotion.Hold.stageFade, value: chrome.staged)
        .onChange(of: chrome.boxOpen) { _, open in typing = open }
        .onChange(of: searching) { _, now in chrome.searchTyping = now }
        .onChange(of: chrome.searchTyping) { _, now in searching = now }
        .sensoryFeedback(.selection, trigger: chrome.tab)
    }

    private var motion: Animation { NudgeMotion.chrome(reduceMotion: reduceMotion) }

    private var searchPrompt: String {
        chrome.tab == .comingUp ? "Search coming up" : "Search friends"
    }

    /// The action bar's pill or orb: today's chat where you left it, or the box when there's none.
    private func tapBar() {
        if !reopenChat() { openBox() }
    }

    private func openBox() {
        withAnimation(motion) {
            chrome.trayOpen = false
            chrome.boxOpen = true
        }
    }

    /// What isn't built yet says so. The box and the reminders tray close first, keeping what was typed, so neither
    /// hides the words (from CodeRabbit; the tray from /code-review on #501).
    private func soon(_ words: String) {
        withAnimation(motion) {
            chrome.boxOpen = false
            chrome.trayOpen = false
        }
        onSoon(words)
    }

    /// Send: the chat grows out of the box with the words; the box empties as the chat closes. Over 2,000 characters
    /// they stay in the box and a line says so (spec 010, decision 9).
    private func send() {
        let text = chrome.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard ChatCalls.length(text) <= ChatCalls.longest else {
            return soon(ChatWords.tooLong(ChatCalls.length(text)))
        }
        onSend(text)
    }

    /// The bottom when nothing is docked on the keyboard. One `TabBar` for every tab, never rebuilt on a tab change, so
    /// its pill slides to and from Today as it does between the lists, and the capsule itself stays put; only its tint
    /// follows the page. Only the row above it changes, its pieces morphing into each other: the action bar's pill and
    /// the orb, the reminders button and search.
    private var bottom: some View {
        VStack(spacing: NudgeChrome.gap) {
            if onToday && chrome.trayOpen {
                tray
                    .glassEffectID("reminders", in: glass)
                    // Rises from above the button and sinks back down as it fades, as in the motion prototype. Scaled
                    // into the button's corner, the glass slid sideways off the screen as it closed (Tim, 2026-12-21).
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
            // Changing a reminder's words, the tray sits straight on the keyboard (board "Exploring · quick reminders").
            if !(onToday && chrome.trayTyping) {
                VStack(spacing: NudgeChrome.gap) {
                    if onToday {
                        todayRow
                    } else {
                        listRow
                    }
                    // Condensed, the capsule becomes the circle in the list's row: one glass, the same ID.
                    if !condensed {
                        TabBar(selection: chrome.tabBinding, onSoftPage: !onToday).glassEffectID("tabs", in: glass)
                            .onGeometryChange(for: CGFloat.self) {
                                $0.size.height
                            } action: {
                                chrome.tabsHeight = $0
                            }
                    }
                }
            }
        }
        // Clear of the More and Done bar iOS floats over the keyboard.
        .padding(.bottom, chrome.trayTyping ? NudgeChrome.keyboardBar : 0)
    }

    /// Today's row: the make chips (`specs/014-quick-promise`), then the action bar's pill and the reminders button.
    @ViewBuilder private var todayRow: some View {
        // A held bubble's stage takes the row's space, chips included (spec F6). Glass ignores opacity, so the row goes
        // and its space stays, keeping the tabs where they are.
        if chrome.staged {
            Color.clear.frame(height: chrome.rowHeight)
        } else {
            VStack(alignment: .leading, spacing: NudgeChrome.gap) {
                makeChips
                HStack(spacing: NudgeChrome.gap) {
                    ActionBar(onType: tapBar, onSpeak: speak)
                        .glassEffectID("entry", in: glass)
                        .onGeometryChange(for: CGRect.self) {
                            $0.frame(in: .global)
                        } action: {
                            chrome.barFrame = $0
                        }
                    RemindersButton(left: remindersLeft, open: chrome.trayOpen) {
                        withAnimation(motion) { chrome.trayOpen.toggle() }
                    }
                    // Search's glass: going to a list, the button becomes the search button.
                    .glassEffectID("search", in: glass)
                }
            }
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                chrome.rowHeight = $0
            }
        }
    }

    /// A list's row: Nudge's orb and search at the right, and once the list has condensed, the tabs' circle at the left.
    private var listRow: some View {
        HStack(spacing: NudgeChrome.gap) {
            if condensed {
                TabCircle(tab: chrome.tab) { withAnimation(motion) { chrome.condensed = false } }
                    .glassEffectID("tabs", in: glass)
            }
            Spacer(minLength: 0)
            ActionOrb(action: tapBar).glassEffectID("entry", in: glass)
                .onGeometryChange(for: CGRect.self) {
                    $0.frame(in: .global)
                } action: {
                    chrome.barFrame = $0
                }
            // Notes has no search yet (spec 015's search comes later), so its button would search friends.
            if chrome.tab != .notes {
                SearchButton { withAnimation(motion) { chrome.searchOpen = true } }.glassEffectID("search", in: glass)
            }
        }
    }

    private var box: some View {
        VStack(alignment: .leading, spacing: NudgeChrome.keyboardInset) {
            makeChips
            if let speaking, speaking.listeningIn == .today {
                ListeningBar(
                    levels: speaking.levels, elapsed: speaking.elapsed, onSoftPage: !onToday,
                    cancel: { Task { await speaking.cancel() } }, finish: { Task { await speaking.finish() } }
                )
                .glassEffectID("entry", in: glass)
            } else {
                ActionBox(
                    text: $chrome.draft, listening: false, onSoftPage: !onToday, typing: $typing, onSpeak: speak,
                    onSend: send, tallest: (aboveKeyboard ?? page).map { $0 / 2 }
                )
                .glassEffectID("entry", in: glass)
                // The keyboard comes up with the box, and again after ✓ to change or send the words. Focus set as it
                // opens can land before the field exists, so it's set again once the box is on screen.
                .onAppear { typing = true }
            }
        }
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .global)
        } action: {
            chrome.boxFrame = $0
        }
        // Putting the box away while talking, or while the mic starts, throws the recording away.
        .onDisappear { if let speaking { Task { await speaking.cancel(in: .today) } } }
    }

    /// The mic, on the action bar or in the box (spec 010, "Speaking"): the keyboard goes, and the box opens as the
    /// listening bar once the microphone is on. After ✓ the words go in the box.
    private func speak() {
        guard let speaking else { return }
        typing = false
        let into = Speaking.Box(get: { chrome.draft }, set: { chrome.draft = $0 }, say: onSoon)
        Task {
            await speaking.start(in: .today, into: into)
            if speaking.listeningIn == .today { openBox() }
        }
    }

    /// "＋ Promise", "＋ Reminder" and "＋ Note", with the same glass IDs wherever they show, so they move with the box.
    private var makeChips: some View {
        MakeChips(
            onSoftPage: !onToday, glass: glass,
            // The card opens over the reminders tray, which is still open when it closes (Tim, 2026-12-21).
            onPromise: {
                withAnimation(motion) { chrome.boxOpen = false }
                onPromise()
            },
            onReminder: {
                withAnimation(motion) { chrome.boxOpen = false }
                onReminder()
            },
            onNote: {
                withAnimation(motion) {
                    chrome.boxOpen = false
                    chrome.trayOpen = false
                }
                onNote()
            }
        )
    }
}
