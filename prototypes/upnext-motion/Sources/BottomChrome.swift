import SwiftUI

// MARK: Bottom: the tab capsule (its sliding pill and the page change are the tab switch Tim likes; keep them as they are)

struct TabCapsule: View {
    @Environment(ChromeModel.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { item in
                Button {
                    withAnimation(chromeAnimation(reduceMotion)) { chrome.select(item) }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.icon).font(.system(size: 18, weight: item == chrome.tab ? .semibold : .regular))
                        Text(item.title).font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(item == chrome.tab ? Palette.maroon : Palette.ink)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background {
                        if item == chrome.tab {
                            Capsule().fill(Palette.ink.opacity(0.07))
                                .matchedGeometryEffect(id: "selected", in: pill)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item == chrome.tab ? .isSelected : [])
            }
        }
        .padding(5)
        .frame(height: BottomChrome.tabsHeight)
        .chromeGlass(Capsule(), onWhite: chrome.tab != .today, frost: chrome.frost)
    }
}

/// Nudge's own small mark.
struct NudgeMark: View {
    var size: CGFloat = 18

    var body: some View {
        Image(systemName: "sparkle")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(Palette.maroon)
    }
}

// MARK: Bottom: one glass group (reminders, the pill, the tabs), the input on the keyboard, or the chat sheet

struct BottomChrome: View {
    @Environment(ChromeModel.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass
    @FocusState private var typing: Bool

    static let tabsHeight: CGFloat = 64
    static let rowHeight: CGFloat = 50
    static let peekHeight: CGFloat = 32
    static let stripPillWidth: CGFloat = 280
    static let remindersWidth: CGFloat = 66
    static let gap: CGFloat = 8

    /// What Today keeps clear at the bottom for this group.
    static func todayHeight(_ style: BottomStyle) -> CGFloat {
        (style == .strip ? peekHeight + gap : 0) + rowHeight + gap + tabsHeight
    }

    /// The iOS 26 keyboard's own side inset: the docked input lines up with its edges, and sits the same distance above it.
    private let keyboardInset: CGFloat = 8

    private var onWhite: Bool { chrome.tab != .today }
    private var condensed: Bool { chrome.condensed && chrome.condenseOnScroll }
    private var showsReminders: Bool { chrome.bottomStyle != .strip }
    private var showsSearch: Bool { chrome.bottomStyle == .notion && chrome.tab != .today }
    private var showsPeek: Bool { chrome.bottomStyle == .strip && chrome.tab == .today && !chrome.compact && !chrome.staged }
    /// Searching from the header: the keyboard covers the bottom, which stays put; the pill steps aside.
    private var headerSearching: Bool { chrome.searchOpen && !chrome.searchAtBottom }
    private var showsRow: Bool { !chrome.staged && !headerSearching }
    private var followsKeyboard: Bool { chrome.input != nil || (chrome.searchOpen && chrome.searchAtBottom) }

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            if chrome.chatOpen {
                NudgeChat(glass: glass)
            } else if let mode = chrome.input {
                input(mode)
            } else if chrome.searchOpen && chrome.searchAtBottom {
                SearchField().padding(.horizontal, 4)
            } else {
                stack
            }
        }
        .shadow(color: .black.opacity(chrome.chatOpen ? 0 : onWhite ? 0.1 : 0.05), radius: 14, y: 4)
        .padding(.horizontal, chrome.chatOpen ? 0 : followsKeyboard ? keyboardInset : 16)
        .padding(.bottom, chrome.chatOpen ? 0 : followsKeyboard ? keyboardInset : 0)
        // The bottom stays at the bottom under the keyboard (searching in the header); only the input rides on it.
        .ignoresSafeArea(.keyboard, edges: followsKeyboard ? [] : .bottom)
        .animation(chromeAnimation(reduceMotion), value: chrome.input)
        .animation(chromeAnimation(reduceMotion), value: chrome.compact)
        .animation(chromeAnimation(reduceMotion), value: chrome.condensed)
        .animation(chromeAnimation(reduceMotion), value: chrome.trayOpen)
        .animation(chromeAnimation(reduceMotion), value: chrome.searchOpen)
        .animation(chromeAnimation(reduceMotion), value: chrome.bottomStyle)
        .animation(.easeOut(duration: 0.25), value: chrome.staged)
        .onChange(of: chrome.input) { _, mode in typing = mode == .typing && chrome.typingStyle == .docked }
    }

    private func open(_ mode: InputMode) {
        withAnimation(chromeAnimation(reduceMotion)) { chrome.trayOpen = false; chrome.input = mode }
    }

    // MARK: The group

    private var stack: some View {
        VStack(spacing: Self.gap) {
            if chrome.trayOpen {
                tray(peek: false).transition(.opacity.combined(with: .move(edge: .bottom)))
            } else if showsPeek && !condensed {
                tray(peek: true).transition(.opacity)
            }
            if condensed {
                // Scrolled down a list: the tabs shrink to the selected tab's circle and the rest slide over beside it.
                HStack(spacing: Self.gap) {
                    tabCircle
                    if showsRow { rowItems(pillWidth: condensedPillWidth, full: condensedPillWidth) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                if showsRow {
                    rowItems(pillWidth: expandedPillWidth, full: fullPillWidth)
                        .frame(maxWidth: .infinity, alignment: chrome.bottomStyle == .strip ? .center : .leading)
                }
                TabCapsule()
                    .glassEffectID("tabs", in: glass)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// The row's width, from the page's (measuring the row itself would feed back into the pill's width).
    private var rowWidth: CGFloat { chrome.pageWidth - 32 }

    private var sideWidth: CGFloat {
        (showsSearch ? Self.rowHeight + Self.gap : 0) + (showsReminders ? Self.remindersWidth + Self.gap : 0)
    }

    private var fullPillWidth: CGFloat {
        chrome.bottomStyle == .strip ? Self.stripPillWidth : max(rowWidth - sideWidth, 120)
    }

    private var expandedPillWidth: CGFloat { chrome.compact ? Self.rowHeight : fullPillWidth }
    private var condensedPillWidth: CGFloat { max(rowWidth - sideWidth - Self.rowHeight - Self.gap, 100) }

    private func rowItems(pillWidth: CGFloat, full: CGFloat) -> some View {
        HStack(spacing: Self.gap) {
            if showsSearch {
                SearchButton(size: Self.rowHeight)
                    .glassEffectID("search", in: glass)
            }
            pill(width: pillWidth, full: full)
            if showsReminders { remindersButton }
        }
    }

    private var tabCircle: some View {
        Button {
            withAnimation(chromeAnimation(reduceMotion)) { chrome.condensed = false }
        } label: {
            Image(systemName: chrome.tab.icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Palette.maroon)
                .frame(width: Self.rowHeight, height: Self.rowHeight)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .chromeGlass(Circle(), onWhite: onWhite, frost: chrome.frost)
        .glassEffectID("tabs", in: glass)
        .accessibilityLabel("Show tabs")
    }

    /// "Tell Nudge…" and a mic: tap the words to type, the mic to talk. It narrows to a small orb as one piece of glass:
    /// the words fade first, then the width follows the spring.
    private func pill(width: CGFloat, full: CGFloat) -> some View {
        let small = width <= Self.rowHeight + 0.5
        let mark = chrome.bottomStyle == .notion
        return ZStack(alignment: .leading) {
            HStack(spacing: 0) {
                Button { open(.typing) } label: {
                    HStack(spacing: 8) {
                        if mark { NudgeMark(size: 17) }
                        Text("Tell Nudge…").font(.system(size: 16)).foregroundStyle(Palette.inkSoft)
                            .lineLimit(1).fixedSize()
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, mark ? 16 : 20)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Type to Nudge")
                Button { open(.voice) } label: {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Palette.maroon)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Palette.maroon.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .padding(.trailing, 5)
                .accessibilityLabel("Talk to Nudge")
            }
            .frame(width: max(full, width))
            .opacity(small ? 0 : 1)
            .animation(small ? .easeOut(duration: 0.12) : .easeIn(duration: 0.18).delay(0.14), value: small)
            .allowsHitTesting(!small)

            Button { open(.typing) } label: {
                NudgeMark(size: 19).frame(width: Self.rowHeight, height: Self.rowHeight)
            }
            .buttonStyle(.plain)
            .opacity(small ? 1 : 0)
            .animation(.easeInOut(duration: 0.18), value: small)
            .allowsHitTesting(small)
            .accessibilityLabel("Tell Nudge")
        }
        .frame(width: width, height: Self.rowHeight, alignment: .leading)
        .clipShape(Capsule())
        .chromeGlass(Capsule(), onWhite: onWhite, frost: chrome.frost)
        .glassEffectID("entry", in: glass)
    }

    /// Today's reminders: the count beside a checklist. Tap or swipe up and the tray rises from it.
    private var remindersButton: some View {
        Button {
            withAnimation(chromeAnimation(reduceMotion)) { chrome.trayOpen.toggle() }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "checklist").font(.system(size: 16, weight: .semibold))
                Text("\(chrome.trayLeft)").font(.system(size: 16, weight: .bold))
                    .contentTransition(.numericText())
            }
            .foregroundStyle(chrome.trayOpen ? Palette.maroon : Palette.ink)
            .frame(width: Self.remindersWidth, height: Self.rowHeight)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .chromeGlass(Capsule(), onWhite: onWhite, frost: chrome.frost)
        .glassEffectID("reminders", in: glass)
        .simultaneousGesture(DragGesture(minimumDistance: 10).onEnded { v in
            if v.translation.height < -20 { withAnimation(chromeAnimation(reduceMotion)) { chrome.trayOpen = true } }
        })
        .accessibilityLabel("Reminders, \(chrome.trayLeft) left")
    }

    private func tray(peek: Bool) -> some View {
        @Bindable var chrome = chrome
        return ReminderTray(reminders: chrome.trayReminders, isToday: chrome.trayDay == 0, open: $chrome.trayOpen,
                            showsPeek: peek, peekWidth: Self.stripPillWidth, peekHeight: Self.peekHeight,
                            onWhite: onWhite, frost: chrome.frost,
                            onComplete: { chrome.trayActions.complete($0, $1) },
                            onDelete: { chrome.trayActions.delete($0) },
                            onOpen: { chrome.editingIsNew = false; chrome.editingReminder = $0 },
                            onAdd: { chrome.editingIsNew = true; chrome.editingReminder = Reminder(day: chrome.trayDay, title: "") },
                            onThreshold: { chrome.trayActions.threshold() })
            .glassEffectID("tray", in: glass)
    }

    // MARK: Docked typing: the input on the keyboard

    /// Manual entry above the field (no AI): one obvious tap to make a promise or a reminder. The field itself is
    /// telling Nudge.
    private func input(_ mode: InputMode) -> some View {
        VStack(alignment: .leading, spacing: keyboardInset) {
            HStack(spacing: 8) {
                makeChip("Promise") { close(); chrome.newPromiseSoon() }
                makeChip("Reminder") { close(); chrome.newReminderSoon() }
            }
            .padding(.leading, 4)
            field(mode)
        }
    }

    private func close() {
        typing = false
        withAnimation(chromeAnimation(reduceMotion)) { chrome.input = nil; chrome.draft = "" }
    }

    private func makeChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "plus").font(.system(size: 13, weight: .bold))
                Text(title).font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .chromeGlass(Capsule(), onWhite: onWhite, frost: .heavy)
        .glassEffectID("chip-\(title)", in: glass)
        .accessibilityLabel("New \(title.lowercased())")
    }

    /// One line that grows as the words wrap, up to five, then scrolls; send (or the mic, or stop) pinned to the
    /// bottom right. Glass with plenty of white, so the words stay crisp over whatever is behind.
    private func field(_ mode: InputMode) -> some View {
        @Bindable var chrome = chrome
        return HStack(alignment: .bottom, spacing: 8) {
            Group {
                if mode == .voice {
                    HStack(spacing: 8) {
                        ListeningBars(still: reduceMotion)
                        Text("Listening…").font(.system(size: 17)).foregroundStyle(Palette.inkSoft)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    TextField("Tell Nudge anything…", text: $chrome.draft, axis: .vertical)
                        .font(.system(size: 17))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1...5)
                        .focused($typing)
                }
            }
            .padding(.vertical, 10)
            .frame(minHeight: 36)
            SendButton(mode: mode, onClose: close)
                .padding(.bottom, 3)
        }
        .padding(.leading, 18).padding(.trailing, 4)
        .chromeGlass(RoundedRectangle(cornerRadius: 21), onWhite: onWhite, frost: .heavy)
        .glassEffectID("entry", in: glass)
    }
}

extension ChromeModel {
    /// After the input folds away, the hand-made promise sheet.
    func newPromiseSoon() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.3))
            newPromise = true
        }
    }

    /// After the input folds away, the reminder form.
    func newReminderSoon() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.3))
            editingIsNew = true
            editingReminder = Reminder(day: trayDay, title: "")
        }
    }
}

/// The field's trailing button: the mic while it's empty, send once there are words, stop while listening.
struct SendButton: View {
    let mode: InputMode
    let onClose: () -> Void
    @Environment(ChromeModel.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var talks: Bool { mode == .typing && chrome.draft.isEmpty }

    var body: some View {
        Button {
            if talks {
                withAnimation(chromeAnimation(reduceMotion)) { chrome.input = .voice }
            } else {
                onClose()
            }
        } label: {
            Image(systemName: mode == .voice ? "stop.fill" : talks ? "mic.fill" : "arrow.up")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(talks ? Palette.maroon : .white)
                .frame(width: 36, height: 36)
                .background(Circle().fill(talks ? Palette.maroon.opacity(0.12) : Palette.maroon))
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .animation(chromeAnimation(reduceMotion), value: talks)
        .accessibilityLabel(mode == .voice ? "Stop" : talks ? "Talk instead" : "Send")
    }
}

/// Voice: a few bars breathing while Nudge listens (still with Reduce Motion).
struct ListeningBars: View {
    let still: Bool

    var body: some View {
        TimelineView(.animation(paused: still)) { ctx in
            let t = still ? 0 : ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<5, id: \.self) { i in
                    Capsule().fill(Palette.maroon)
                        .frame(width: 3, height: 6 + 12 * abs(sin(t * 3 + Double(i) * 0.9)))
                }
            }
            .frame(height: 20)
        }
    }
}
