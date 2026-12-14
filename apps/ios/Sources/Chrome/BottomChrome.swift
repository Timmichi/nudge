import NudgeUI
import SwiftUI

/// The bottom of every tab (spec 009), one glass group so its pieces morph into each other: on Today the action bar's
/// pill and the reminders button over the tabs; on the other tabs Nudge's orb and search over the tabs, or all in one
/// row once the list has condensed. The box and search ride up on the keyboard; the rest stays at the bottom.
struct BottomChrome: View {
    @Bindable var chrome: ChromeState
    /// The reminders button's number; nil hides it (until F11).
    let remindersLeft: Int?
    let onReminders: () -> Void
    /// "＋ Promise": the new-promise card.
    let onPromise: () -> Void
    /// What isn't built yet says so (sending and talking until F9, reminders until F11).
    let onSoon: (String) -> Void
    @Namespace private var glass
    @FocusState private var typing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var onToday: Bool { chrome.tab == .today }
    private var docked: Bool { chrome.boxOpen || chrome.searchOpen }

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            if chrome.boxOpen {
                box
            } else if chrome.searchOpen {
                DockedSearchField(searchPrompt, text: $chrome.searchText) {
                    withAnimation(motion) { chrome.closeSearch() }
                }
                .glassEffectID("search", in: glass)
                .padding(.horizontal, NudgeSpace.xs)
            } else if onToday {
                today
            } else {
                list
            }
        }
        .nudgeChromeShadow(onSoftPage: !onToday)
        .padding(.horizontal, docked ? NudgeChrome.keyboardInset : NudgeChrome.side)
        .padding(.bottom, docked ? NudgeChrome.keyboardInset : 0)
        // Only the box and search ride on the keyboard.
        .ignoresSafeArea(.keyboard, edges: docked ? [] : .bottom)
        .animation(motion, value: chrome.boxOpen)
        .animation(motion, value: chrome.searchOpen)
        .animation(motion, value: chrome.condensed)
        .onChange(of: chrome.boxOpen) { _, open in typing = open }
        .sensoryFeedback(.selection, trigger: chrome.tab)
    }

    private var motion: Animation { NudgeMotion.chrome(reduceMotion: reduceMotion) }

    private var searchPrompt: String {
        chrome.tab == .comingUp ? "Search coming up" : "Search friends"
    }

    private func openBox() {
        withAnimation(motion) { chrome.boxOpen = true }
    }

    /// What isn't built yet says so. The box closes first, keeping what was typed, so its frost never hides the words
    /// (from CodeRabbit).
    private func soon(_ words: String) {
        withAnimation(motion) { chrome.boxOpen = false }
        onSoon(words)
    }

    private var today: some View {
        VStack(spacing: NudgeChrome.gap) {
            HStack(spacing: NudgeChrome.gap) {
                ActionBar(onType: openBox, onSpeak: { soon("Talking to Nudge is coming soon") })
                    .glassEffectID("entry", in: glass)
                RemindersButton(left: remindersLeft, action: onReminders)
                    .glassEffectID("reminders", in: glass)
            }
            TabBar(selection: chrome.tabBinding).glassEffectID("tabs", in: glass)
        }
    }

    @ViewBuilder private var list: some View {
        if chrome.condensed {
            HStack(spacing: NudgeChrome.gap) {
                TabCircle(tab: chrome.tab) { withAnimation(motion) { chrome.condensed = false } }
                    .glassEffectID("tabs", in: glass)
                Spacer(minLength: 0)
                orbAndSearch
            }
        } else {
            VStack(spacing: NudgeChrome.gap) {
                HStack(spacing: NudgeChrome.gap) {
                    Spacer(minLength: 0)
                    orbAndSearch
                }
                TabBar(selection: chrome.tabBinding, onSoftPage: true).glassEffectID("tabs", in: glass)
            }
        }
    }

    @ViewBuilder private var orbAndSearch: some View {
        ActionOrb(action: openBox).glassEffectID("entry", in: glass)
        SearchButton { withAnimation(motion) { chrome.searchOpen = true } }.glassEffectID("search", in: glass)
    }

    private var box: some View {
        ActionBox(
            text: $chrome.draft, listening: false, onSoftPage: !onToday, typing: $typing,
            onPromise: {
                withAnimation(motion) { chrome.boxOpen = false }
                onPromise()
            },
            onReminder: { soon("Reminders are coming soon") },
            onSpeak: { soon("Talking to Nudge is coming soon") },
            onSend: { soon("Telling Nudge is coming soon") }
        )
        .glassEffectID("entry", in: glass)
        // The keyboard comes up with the box. Focus set as it opens can land before the field exists, so it's set again
        // once the box is on screen.
        .onAppear { typing = true }
    }
}
