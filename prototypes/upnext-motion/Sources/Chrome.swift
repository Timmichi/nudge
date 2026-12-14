import SwiftUI

// MARK: The app's chrome on every page (Liquid Glass): the menu opens the drawer, search on the lists, and at the
// bottom one glass group: Today's reminders peek, the "Tell Nudge…" pill, and the tabs.

enum InputMode { case typing, voice }

/// Two looks for the header's first row, to compare on the phone (switch in the drawer, under Prototype).
enum HeaderStyle: String, CaseIterable {
    case separate = "Separate"
    case oneBar = "One bar"
}

/// What Today's board does when the tray completes or deletes a reminder (its haptics, sounds and undo).
struct TrayActions {
    var complete: (Reminder, Bool) -> Void = { _, _ in }
    var delete: (Reminder) -> Void = { _ in }
    var threshold: () -> Void = {}
}

@Observable final class ChromeModel {
    var tab: AppTab = .today
    var drawerOpen = false
    var searchOpen = false
    var searchText = ""
    var input: InputMode?
    var draft = ""
    /// The pill shrinks to a small orb while a list scrolls.
    var compact = false
    /// A bubble is held or celebrating on Today: the bottom steps aside.
    var staged = false
    var showTuning = false
    var reminders = Reminder.week
    var trayOpen = false
    /// The day Today's board shows; the tray holds that day's reminders.
    var trayDay = 0
    var editingReminder: Reminder?
    var editingIsNew = false
    var newPromise = false
    var headerStyle: HeaderStyle = .separate
    /// In the one-bar look, the row's pieces sit in one shared glass capsule rather than each in its own.
    var oneBar: Bool { headerStyle == .oneBar }
    @ObservationIgnored var trayActions = TrayActions()

    var trayReminders: [Reminder] { Reminder.sorted(reminders.filter { $0.day == trayDay }) }

    func select(_ next: AppTab) {
        guard next != tab else { return }
        searchOpen = false
        searchText = ""
        trayOpen = false
        tab = next
    }
}

/// One spring for the chrome, or a plain fade with Reduce Motion.
func chromeAnimation(_ reduceMotion: Bool) -> Animation {
    reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.82)
}

// MARK: Header pieces

/// The menu: three lines in a glass circle, the same glass as Today's chips; opens the drawer.
struct MenuButton: View {
    @Environment(ChromeModel.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(chromeAnimation(reduceMotion)) { chrome.drawerOpen = true }
        } label: {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: 38, height: 38)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(chrome.oneBar ? .identity : .regular.interactive(), in: Circle())
        .accessibilityLabel("Menu")
    }
}

extension Palette {
    /// The header's small line: a darker blue than the label, so it reads at a glance.
    static let eyebrow = Color(red: 0.12, green: 0.27, blue: 0.55)
}

/// A glass circle that grows into a search field (the two morph as one piece of glass).
struct SearchControl: View {
    @Environment(ChromeModel.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var chrome = chrome
        GlassEffectContainer(spacing: 8) {
            if chrome.searchOpen {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.inkSoft)
                    TextField("Search", text: $chrome.searchText)
                        .font(.system(size: 16))
                        .focused($focused)
                        .submitLabel(.search)
                    Button {
                        withAnimation(chromeAnimation(reduceMotion)) { chrome.searchOpen = false; chrome.searchText = "" }
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 17)).foregroundStyle(Palette.inkSoft)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, chrome.oneBar ? 8 : 14)
                .frame(height: 38)
                .glassEffect(chrome.oneBar ? .identity : .regular.interactive(), in: Capsule())
                .glassEffectID("search", in: glass)
                .onAppear { focused = true }
            } else {
                Button {
                    withAnimation(chromeAnimation(reduceMotion)) { chrome.searchOpen = true }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 38, height: 38)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(chrome.oneBar ? .identity : .regular.interactive(), in: Circle())
                .glassEffectID("search", in: glass)
                .accessibilityLabel("Search")
            }
        }
    }
}

/// The header's first row on every page: the menu and the small line on the left; the page's chips or search on
/// the right. The big title sits alone on the row below, at the page margin.
struct HeaderTopRow<Leading: View, Trailing: View>: View {
    let eyebrow: String
    var eyebrowColor: Color = Palette.eyebrow
    var search = false
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    @Environment(ChromeModel.self) private var chrome

    var body: some View {
        if chrome.oneBar {
            // One long piece of glass: the menu, the small line and the right-hand items all inside it.
            HStack(spacing: 8) {
                MenuButton()
                divider
                row
            }
            .padding(.horizontal, 4)
            .frame(height: 46)
            .glassEffect(.regular.interactive(), in: Capsule())
            .frame(height: 44)
        } else {
            HStack(spacing: 10) {
                MenuButton()
                row
            }
            .frame(height: 44)
        }
    }

    @ViewBuilder private var row: some View {
        if !(search && chrome.searchOpen) {
            leading
            Text(eyebrow)
                .font(.system(size: 13.5, weight: .bold)).kerning(1.1)
                .foregroundStyle(eyebrowColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .contentTransition(.numericText())
            Spacer(minLength: 4)
            trailing
        }
        if search { SearchControl() }
    }

    private var divider: some View {
        Rectangle().fill(Palette.ink.opacity(0.12)).frame(width: 1, height: 20)
    }
}

extension HeaderTopRow where Leading == EmptyView, Trailing == EmptyView {
    init(eyebrow: String, eyebrowColor: Color = Palette.eyebrow, search: Bool = false) {
        self.init(eyebrow: eyebrow, eyebrowColor: eyebrowColor, search: search, leading: { EmptyView() }, trailing: { EmptyView() })
    }
}

// MARK: Bottom: the tab capsule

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
        .glassEffect(.regular.interactive(), in: Capsule())
    }
}

// MARK: Bottom: one glass group (the reminders peek, the pill, the tabs), or the input docked on the keyboard

struct BottomChrome: View {
    @Environment(ChromeModel.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass
    @FocusState private var typing: Bool

    static let tabsHeight: CGFloat = 64
    static let pillHeight: CGFloat = 50
    static let peekHeight: CGFloat = 32
    static let entryWidth: CGFloat = 280
    /// The gap between the peek and the pill, and between the pill and the tabs.
    static let gap: CGFloat = 8
    /// What Today keeps clear at the bottom for this group.
    static let todayHeight: CGFloat = peekHeight + gap + pillHeight + gap + tabsHeight
    /// The iOS 26 keyboard's own side inset: the docked input lines up with its edges, and sits the same distance above it.
    private let keyboardInset: CGFloat = 8

    /// Today's reminders peek over the pill; never while a list scrolls, while typing, or on another page.
    private var showsTray: Bool { chrome.tab == .today && chrome.input == nil && !chrome.compact && !chrome.staged }

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            if let mode = chrome.input {
                input(mode)
            } else {
                VStack(spacing: Self.gap) {
                    if showsTray { tray.transition(.opacity.combined(with: .move(edge: .bottom))) }
                    if !chrome.staged { pill.transition(.opacity) }
                    TabCapsule()
                        .glassEffectID("tabs", in: glass)
                }
            }
        }
        .padding(.horizontal, chrome.input == nil ? 16 : keyboardInset)
        .padding(.bottom, chrome.input == nil ? 0 : keyboardInset)
        .animation(chromeAnimation(reduceMotion), value: chrome.input)
        .animation(chromeAnimation(reduceMotion), value: chrome.compact)
        .animation(chromeAnimation(reduceMotion), value: chrome.trayOpen)
        .animation(.easeOut(duration: 0.25), value: chrome.staged)
        .onChange(of: chrome.input) { _, mode in typing = mode == .typing }
    }

    private func open(_ mode: InputMode) {
        withAnimation(chromeAnimation(reduceMotion)) { chrome.trayOpen = false; chrome.input = mode }
    }

    private func close() {
        typing = false
        withAnimation(chromeAnimation(reduceMotion)) { chrome.input = nil; chrome.draft = "" }
    }

    private var tray: some View {
        @Bindable var chrome = chrome
        return ReminderTray(reminders: chrome.trayReminders, isToday: chrome.trayDay == 0, open: $chrome.trayOpen,
                            peekWidth: Self.entryWidth, peekHeight: Self.peekHeight,
                            onComplete: { chrome.trayActions.complete($0, $1) },
                            onDelete: { chrome.trayActions.delete($0) },
                            onOpen: { chrome.editingIsNew = false; chrome.editingReminder = $0 },
                            onAdd: { chrome.editingIsNew = true; chrome.editingReminder = Reminder(day: chrome.trayDay, title: "") },
                            onThreshold: { chrome.trayActions.threshold() })
            .glassEffectID("tray", in: glass)
    }

    // "Tell Nudge…" and a mic in a glass pill: tap the words to type, the mic to talk. A small orb while a list scrolls.
    @ViewBuilder private var pill: some View {
        if chrome.compact {
            Button { open(.typing) } label: {
                Image(systemName: "sparkle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Palette.maroon)
                    .frame(width: Self.pillHeight, height: Self.pillHeight)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: Circle())
            .glassEffectID("entry", in: glass)
            .accessibilityLabel("Tell Nudge")
        } else {
            HStack(spacing: 0) {
                Button { open(.typing) } label: {
                    Text("Tell Nudge…").font(.system(size: 16)).foregroundStyle(Palette.inkSoft)
                        .padding(.leading, 20)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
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
            .frame(width: Self.entryWidth, height: Self.pillHeight)
            .glassEffect(.regular.interactive(), in: Capsule())
            .glassEffectID("entry", in: glass)
        }
    }

    // MARK: The input, docked on the keyboard

    /// Manual entry above the field (no AI): one obvious tap to make a promise or a reminder. The field itself is
    /// telling Nudge.
    private func input(_ mode: InputMode) -> some View {
        VStack(alignment: .leading, spacing: keyboardInset) {
            HStack(spacing: 8) {
                chip("Promise") {
                    close()
                    after(0.3) { chrome.newPromise = true }
                }
                chip("Reminder") {
                    close()
                    after(0.3) { chrome.editingIsNew = true; chrome.editingReminder = Reminder(day: chrome.trayDay, title: "") }
                }
            }
            .padding(.leading, 4)
            field(mode)
        }
    }

    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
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
        .glassEffect(.regular.tint(.white.opacity(0.6)).interactive(), in: Capsule())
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

            Button(action: trailingAction(mode)) {
                Image(systemName: trailingIcon(mode))
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(mode == .typing && chrome.draft.isEmpty ? Palette.maroon : .white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(mode == .typing && chrome.draft.isEmpty ? Palette.maroon.opacity(0.12) : Palette.maroon))
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .padding(.bottom, 3)
            .accessibilityLabel(mode == .voice ? "Stop" : chrome.draft.isEmpty ? "Talk instead" : "Send")
        }
        .padding(.leading, 18).padding(.trailing, 4)
        .glassEffect(.regular.tint(.white.opacity(0.85)).interactive(), in: RoundedRectangle(cornerRadius: 21))
        .glassEffectID("entry", in: glass)
        .animation(chromeAnimation(reduceMotion), value: chrome.draft.isEmpty)
    }

    private func trailingIcon(_ mode: InputMode) -> String {
        mode == .voice ? "stop.fill" : chrome.draft.isEmpty ? "mic.fill" : "arrow.up"
    }

    private func trailingAction(_ mode: InputMode) -> () -> Void {
        if mode == .typing && chrome.draft.isEmpty {
            return { withAnimation(chromeAnimation(reduceMotion)) { chrome.input = .voice } }
        }
        return close
    }

    private func after(_ seconds: Double, _ work: @escaping () -> Void) {
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            work()
        }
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

// MARK: A promise made by hand (no AI): what, for whom, which day

struct NewPromiseSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var kind = "Only you"
    @State private var day = 0
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What you'll do", text: $title)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .focused($focused)
                }
                Section {
                    Picker("Who", selection: $kind) {
                        ForEach(["Only you", "For a friend", "With a friend"], id: \.self) { Text($0) }
                    }
                    Picker("Day", selection: $day) {
                        ForEach(Week.dates.indices, id: \.self) { d in
                            Text(d == 0 ? "Today" : d == 1 ? "Tomorrow" : "\(Week.names[d]) \(Week.dates[d])").tag(d)
                        }
                    }
                } footer: {
                    Text("A promise always has a day. Keeping it earns stars.")
                }
            }
            .navigationTitle("New promise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Promise") { dismiss() }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: The drawer: you, your streak and stars, then the rest of the app

struct Drawer: View {
    @Environment(ChromeModel.self) private var chrome
    @Environment(Tuning.self) private var t
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var chrome = chrome
        VStack(alignment: .leading, spacing: 0) {
            Text("JR")
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.ink)
                .frame(width: 72, height: 72)
                .glassEffect(.regular, in: Circle())
            Text("Jordan Rivera").font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(Palette.ink)
                .padding(.top, 14)
            Text(verbatim: "jordan@example.com").font(.system(size: 14)).foregroundStyle(Palette.inkSoft)
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "flame.fill").foregroundStyle(Palette.flame)
                    Text("\(t.streakDays) days")
                }
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
                .padding(.horizontal, 12).frame(height: 34)
                .glassEffect(.regular, in: Capsule())
                HStack(spacing: 6) {
                    Image("star").resizable().scaledToFit().frame(width: 16, height: 16)
                    Text("45 stars").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
                }
                .padding(.horizontal, 12).frame(height: 34)
                .glassEffect(.regular, in: Capsule())
            }
            .padding(.top, 16)

            VStack(spacing: 2) {
                row("person.badge.plus", "Invite a friend", soon: true) {}
                row("questionmark.bubble", "Help and feedback") {}
                row("gearshape", "Settings") {
                    withAnimation(chromeAnimation(reduceMotion)) { chrome.drawerOpen = false }
                    chrome.showTuning = true
                }
                row("person.crop.circle", "Account") {}
            }
            .padding(.top, 26)

            Spacer()

            VStack(alignment: .leading, spacing: 8) {
                Text("PROTOTYPE · HEADER").font(.system(size: 11, weight: .bold)).kerning(1.1).foregroundStyle(Palette.inkSoft)
                Picker("Header", selection: $chrome.headerStyle) {
                    ForEach(HeaderStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 24)
        .padding(.top, 70)
        .frame(width: 300, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.white.ignoresSafeArea())
    }

    private func row(_ icon: String, _ title: String, soon: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 17)).frame(width: 24).foregroundStyle(Palette.ink)
                Text(title).font(.system(size: 17, weight: .medium)).foregroundStyle(soon ? Palette.inkSoft : Palette.ink)
                if soon {
                    Text("Soon").font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.label)
                        .padding(.horizontal, 8).frame(height: 20)
                        .background(Capsule().fill(Palette.softBlue))
                }
                Spacer()
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(soon)
    }
}
