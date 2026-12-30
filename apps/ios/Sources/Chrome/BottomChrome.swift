import NudgeUI
import SwiftUI

/// The bottom of every tab (spec 009), one glass group so its pieces morph into each other: one tab bar for every tab;
/// above it on Today the action bar's pill and the reminders button, the reminders tray rising from the button; on the
/// other tabs Nudge's orb and search, or all in one row once the list has condensed. The box, with the suggestions over
/// it (spec 010, "The light open"), and search ride up on the keyboard; the rest stays at the bottom.
struct BottomChrome: View {
    @Bindable var chrome: ChromeState
    /// The mic's listening; nil in the samples, where the mic does nothing.
    let speaking: Speaking?
    /// The reminders button's number; nil hides it (until Today has loaded).
    let remindersLeft: Int?
    /// Today's reminders tray, rising from the button.
    let tray: AnyView
    /// What Nudge asks after a new reminder, in the make chips' place; nil when nothing is asked.
    let question: AnyView?
    /// Your friends, closest first, for the suggestions over the box and the list on @.
    let friends: [FriendItem]
    let photos: ContactPhotos
    /// "＋ Promise": the new-promise card.
    let onPromise: () -> Void
    /// "＋ Reminder": the reminder card.
    let onReminder: () -> Void
    /// "＋ Note" and Notes' New note button: a blank page, ready to type.
    let onNote: () -> Void
    /// Send: the words go to the chat, which grows out of the box (spec 010). The box stays open under the chat with the
    /// words, keeping the keyboard until the chat's own box takes it; closing the chat empties and closes it.
    let onSend: (MentionedText) -> Void
    /// A short line in the pill: what isn't built yet, or why the words weren't sent.
    let onSoon: (String) -> Void
    /// Tapping the action bar: opens today's chat and answers true when it has anything in it (spec 010, "One running
    /// chat"); false opens the box.
    var reopenChat: () -> Bool = { false }
    @Namespace private var glass
    @FocusState private var typing: Bool
    /// The box's height alone: the list on @ gets the room over it.
    @State private var boxHeight: CGFloat = 0
    /// The 3 suggestions over the box, picked again each time it opens.
    @State private var suggestions: [String] = []
    /// The page's height with nothing docked, and the room above the keyboard last time it was up: the box grows to
    /// half of that room (Tim, 2026-12-15), or half the page while no keyboard has come up (a hardware keyboard).
    @State private var page: CGFloat?
    @State private var aboveKeyboard: CGFloat?
    /// The bottom's lower edge on screen, and the keyboard's top (below the screen when it's down): the tray rides on
    /// the keyboard while a row's words change.
    @State private var bottomEdge: CGFloat = 0
    @State private var keyboardTop: CGFloat = .infinity
    /// The top of the small tray that changes a tray row's time or who, in the keyboard's place; below the screen
    /// when there's none.
    @State private var pickerTop: CGFloat = .infinity
    /// How far a row's details bubble hangs below the tray; 0 with none.
    @State private var peekHang: CGFloat = 0
    /// Today's row and the tabs, measured: the tray sits on them when it isn't riding on the keyboard.
    @State private var lowerHeight: CGFloat = 0
    /// The tray's height as drawn.
    @State private var trayHeight: CGFloat = 0
    /// The make chips' height, which a question keeps for them.
    @State private var chipsHeight: CGFloat = 36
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
        // Opening over Today the box is whole at once: morphing out of the pill, its glass hid the words for 0.4 seconds
        // (Tim, 2026-12-23, from the film). Closing, and the listening bar, still move.
        .transaction(value: chrome.boxOpen) {
            if onToday, chrome.boxOpen, speaking?.listeningIn != .today { $0.animation = nil }
        }
        .nudgeChromeShadow(onSoftPage: !onToday)
        // A tray row's details bubble, over the tray and outside its glass: a tap on its words changes them, a tap
        // anywhere else in the tray closes it.
        .overlayPreferenceValue(TrayPeek.Key.self) { peek in
            GeometryReader { bottom in
                if let peek {
                    let place = TrayPeek.place(row: bottom[peek.row], mark: bottom[peek.mark], width: bottom.size.width)
                    let wide = min(ReminderDetailsPeek.widest, bottom.size.width)
                    let trayBottom = peek.tray.map { bottom[$0].maxY } ?? bottom.size.height
                    ReminderDetailsPeek(words: peek.words, tailAt: place.tailAt)
                        .frame(width: wide, alignment: .leading)
                        // The bubble and the tray measured together, so lifting them both never changes it. Two places
                        // on screen, each read as it moved, sent the tray off the top as the keyboard rose.
                        .onGeometryChange(for: CGFloat.self) {
                            max(place.origin.y + $0.size.height - trayBottom, 0)
                        } action: { hang in
                            withAnimation(NudgeMotion.keyboard()) { peekHang = hang }
                        }
                        .onDisappear { peekHang = 0 }
                        .offset(x: place.origin.x, y: place.origin.y)
                        // Grows out of its tail.
                        .transition(
                            .opacity.combined(with: .scale(scale: 0.9, anchor: UnitPoint(x: place.tailAt / wide, y: 0)))
                        )
                }
            }
            .animation(NudgeMotion.settle, value: peek == nil)
        }
        .padding(.horizontal, docked ? NudgeChrome.keyboardInset : NudgeChrome.side)
        .padding(.bottom, docked ? NudgeChrome.keyboardInset : 0)
        // A tray row's time or who changing: its small tray in the keyboard's place, across the screen and down to its
        // edge, covering the row and tabs as the keyboard does.
        .overlayPreferenceValue(TrayPicker.Key.self, alignment: .bottom) { picker in
            if let picker, onToday {
                picker.view
                    .id(picker.id)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.frame(in: .global).minY
                    } action: { top in
                        withAnimation(NudgeMotion.keyboard()) { pickerTop = top }
                    }
                    .onDisappear { withAnimation(NudgeMotion.keyboard()) { pickerTop = .infinity } }
                    .ignoresSafeArea(.container, edges: .bottom)
                    .transition(.move(edge: .bottom))
            }
        }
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
        .onGeometryChange(for: CGFloat.self) {
            $0.frame(in: .global).maxY
        } action: {
            bottomEdge = $0
        }
        // The box and search ride on the keyboard. The tray rides on it too while its words change, lifted by hand
        // (`TrayRide`), so the row and tabs stay where they are for the keyboard to cover.
        .ignoresSafeArea(.keyboard, edges: docked ? [] : .bottom)
        // Fired as the keyboard comes, goes or changes size; gone, its frame is below the screen. The tray follows it
        // on the keyboard's own curve.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) {
            guard let frame = $0.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let time = $0.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double
            withAnimation(NudgeMotion.keyboard(time)) { keyboardTop = frame.minY }
        }
        .animation(motion, value: chrome.boxOpen)
        .animation(motion, value: chrome.searchOpen)
        .animation(motion, value: chrome.condensed)
        .animation(motion, value: chrome.trayOpen)
        .animation(motion, value: question == nil)
        .animation(NudgeMotion.keyboard(), value: chrome.trayTyping)
        .animation(NudgeMotion.Hold.stageFade, value: chrome.staged)
        .onChange(of: chrome.boxOpen) { _, open in
            typing = open && !chrome.boxWaits
            if open { suggestions = ChatWords.suggestions(friends: friends.map(\.firstName)) }
        }
        .onChange(of: chrome.boxWaits) { _, waits in if !waits, chrome.boxOpen { typing = true } }
        .onChange(of: coversPill) { _, now in chrome.trayCoversPill = now }
        .onChange(of: searching) { _, now in chrome.searchTyping = now }
        .onChange(of: chrome.searchTyping) { _, now in searching = now }
        .sensoryFeedback(.selection, trigger: chrome.tab)
    }

    private var motion: Animation { NudgeMotion.chrome(reduceMotion: reduceMotion) }

    private var searchPrompt: String {
        switch chrome.tab {
        case .comingUp: "Search coming up"
        case .notes: "Search notes"
        default: "Search friends"
        }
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
        onSend(chrome.words)
    }

    /// The bottom when nothing is docked on the keyboard. One `TabBar` for every tab, never rebuilt on a tab change, so
    /// its pill slides to and from Today as it does between the lists, and the capsule itself stays put; only its tint
    /// follows the page. Only the row above it changes, its pieces morphing into each other: the action bar's pill and
    /// the orb, the reminders button and search.
    private var bottom: some View {
        ZStack(alignment: .bottom) {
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
            .onGeometryChange(for: CGFloat.self) {
                $0.size.height
            } action: {
                lowerHeight = $0
            }
            // Under the keyboard while the tray rides on it.
            .accessibilityHidden(true, isEnabled: riding)
            if onToday && chrome.trayOpen {
                tray
                    .environment(\.reminderTrayReach, ride.reach)
                    .environment(\.reminderTrayMost, trayMost)
                    .onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        trayHeight = $0
                    }
                    .glassEffectID("reminders", in: glass)
                    .transformAnchorPreference(key: TrayPeek.Key.self, value: .bounds) { $0?.tray = $1 }
                    .padding(.bottom, ride.lift)
                    // Rises from above the button and sinks back down as it fades, as in the motion prototype. Scaled
                    // into the button's corner, the glass slid sideways off the screen as it closed (Tim, 2026-12-21).
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    /// A tray row is changing, and the tray rides on the keyboard (board "Exploring · quick reminders") or on the small
    /// tray that picks its time or who.
    private var riding: Bool { onToday && (chrome.trayTyping || pickerTop.isFinite) }

    private var ride: TrayRide {
        TrayRide(
            onRow: lowerHeight + NudgeChrome.gap, covered: riding ? bottomEdge - min(keyboardTop, pickerTop) : nil,
            // A details bubble being typed in, hanging below the tray, stays above the keyboard too.
            hanging: chrome.trayTyping ? peekHang : 0)
    }

    /// The tallest the tray may be: in its place on Today's row, up to 8 points under where a pill ends
    /// (specs/012-reminders, the four rows). It keeps to it while it rides, so its height never changes.
    private var trayMost: CGFloat? {
        chrome.pillFoot.map { bottomEdge - lowerHeight - NudgeChrome.gap - NudgeSpace.s - $0 }
    }

    /// Taller all the same: a row and a half doesn't fit under the pill. (A point to spare for rounding.)
    private var coversPill: Bool { !riding && trayMost.map { trayHeight > $0 + 1 } ?? false }

    /// Today's row: the make chips (`specs/014-quick-promise`), then the action bar's pill and the reminders button.
    @ViewBuilder private var todayRow: some View {
        // A held bubble's stage takes the row's space, chips included (spec F6). Glass ignores opacity, so the row goes
        // and its space stays, keeping the tabs where they are.
        if chrome.staged {
            Color.clear.frame(height: chrome.rowHeight)
        } else {
            VStack(alignment: .leading, spacing: NudgeChrome.gap) {
                if let question {
                    // Taller than the chips, it grows up from their place, so the row and the bubbles stay put.
                    Color.clear.frame(height: chipsHeight)
                        .overlay(alignment: .bottom) { question.fixedSize(horizontal: false, vertical: true) }
                        // Gone before the chips are back, so they don't rise through its fading pills.
                        .transition(
                            .asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: 0.1))))
                } else {
                    makeChips.onGeometryChange(for: CGFloat.self) {
                        $0.size.height
                    } action: {
                        chipsHeight = $0
                    }
                }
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

    /// A list's row: Nudge's orb and search at the right, then New note on Notes, and once the list has condensed, the tabs' circle at the left.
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
            SearchButton { withAnimation(motion) { chrome.searchOpen = true } }.glassEffectID("search", in: glass)
            if chrome.tab == .notes {
                NewNoteButton(action: onNote).growsNote(corner: NudgeChrome.rowHeight / 2)
                    .glassEffectID("new note", in: glass)
                    .tabTip(
                        .notes, "Keep what you learn", line: "A new job, a trip, a favorite cake.",
                        corner: NudgeChrome.rowHeight / 2, action: onNote)
            }
        }
    }

    private var box: some View {
        let room = aboveKeyboard ?? page
        return VStack(alignment: .leading, spacing: NudgeChrome.keyboardInset) {
            // Tapping one fills the box; it doesn't send. They go once you type your own words, which a tap would replace.
            SuggestionRow(chrome.draft.isEmpty || suggestions.contains(chrome.draft) ? suggestions : []) {
                chrome.draft = $0
            }
            // Across the screen, to its edges, as it scrolls.
            .padding(.horizontal, -NudgeChrome.keyboardInset)
            if typing,
                let listed = chrome.words.listed(at: chrome.cursor, among: friends, atMost: ChatCalls.friendsPicked)
            {
                MentionPicker(
                    words: $chrome.words, cursor: $chrome.cursor, listed: listed, friends: friends, photos: photos,
                    onSoftPage: !onToday, tallest: (room ?? .infinity) - boxHeight - 2 * NudgeChrome.keyboardInset)
            }
            if let speaking, speaking.listeningIn == .today {
                ListeningBar(
                    levels: speaking.levels, elapsed: speaking.elapsed, onSoftPage: !onToday,
                    cancel: { Task { await speaking.cancel() } }, finish: { Task { await speaking.finish() } }
                )
                .glassEffectID("entry", in: glass)
            } else {
                ActionBox(
                    text: $chrome.words.typed(cursor: $chrome.cursor), listening: false, onSoftPage: !onToday,
                    typing: $typing, onSpeak: speak, onSend: send, tallest: room.map { $0 / 2 },
                    names: chrome.words.marks.map(\.range), cursor: $chrome.cursor
                )
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    boxHeight = $0
                }
                .glassEffectID("entry", in: glass)
                // The keyboard comes up with the box, and again after ✓ to change or send the words. Focus set as it
                // opens can land before the field exists, so it's set again once the box is on screen.
                .onAppear { typing = !chrome.boxWaits }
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
        guard let speaking else { return tapBar() }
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

/// Where the reminders tray sits. On Today's row; while one of its rows changes, on the keyboard (whose frame counts the
/// bar iOS floats over it) or the small tray, in one move with it: the row and tabs stay put and the keyboard covers
/// them, so nothing is left floating on its own (Tim, 2026-12-22). A hardware keyboard covers less than the row, and the
/// tray stays on it.
struct TrayRide: Equatable {
    /// The tray's bottom, above the bottom's lower edge.
    let lift: CGFloat
    /// How far its glass goes on below that, behind what it rides on, so no sky or bubble shows between the two: its foot
    /// stays where it is on the row while its top rises. None while the row shows: it would cover it.
    let reach: CGFloat

    /// - Parameters:
    ///   - onRow: how high Today's row holds it.
    ///   - covered: how much of the bottom the keyboard or small tray covers; nil when neither is up for a row.
    ///   - hanging: how far a details bubble being typed in hangs below the tray.
    init(onRow: CGFloat, covered: CGFloat?, hanging: CGFloat) {
        guard let covered else {
            (lift, reach) = (onRow, 0)
            return
        }
        let above = covered + NudgeChrome.keyboardInset
        lift = max(onRow, above + hanging)
        // Large text makes the row almost as tall as the keyboard: then the foot goes lower, so the round corners of
        // both are behind it.
        reach = above > onRow ? lift - min(onRow, covered - 2 * NudgeRadius.card) : 0
    }
}
