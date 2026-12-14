import SwiftUI

// MARK: The app's chrome on every page (Liquid Glass): your photo opens the drawer, the bell drops today's
// reminders, search on the lists, one bottom row (tabs) with the Nudge entry floating above its middle.

/// Two ways to reach Nudge, to compare on the phone (switch in the drawer, under Prototype).
enum EntryVariant: String, CaseIterable {
    case pill = "Pill"
    case orb = "Orb"
}

enum InputMode { case typing, voice }

@Observable final class ChromeModel {
    var tab: AppTab = .today
    var drawerOpen = false
    var bellOpen = false
    var searchOpen = false
    var searchText = ""
    var input: InputMode?
    var draft = ""
    var variant: EntryVariant = .pill
    /// The pill shrinks to an orb while a list scrolls.
    var compact = false
    /// The orb's "Tap to type · hold to talk" shows once, until it's used.
    var orbHintSeen = false
    /// A bubble is held or celebrating on Today: the Nudge entry steps aside.
    var staged = false
    var showTuning = false
    var reminders = Reminder.week

    var todayReminders: [Reminder] { Reminder.sorted(reminders.filter { $0.day == 0 }) }
    var bellCount: Int { todayReminders.filter { !$0.done }.count }

    func select(_ next: AppTab) {
        guard next != tab else { return }
        searchOpen = false
        searchText = ""
        bellOpen = false
        tab = next
    }

    func toggleDone(_ r: Reminder) {
        guard let i = reminders.firstIndex(where: { $0.id == r.id }) else { return }
        reminders[i].done.toggle()
    }
}

/// One spring for the chrome, or a plain fade with Reduce Motion.
func chromeAnimation(_ reduceMotion: Bool) -> Animation {
    reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.82)
}

// MARK: Header pieces

/// The menu: a plain three-line glyph, no glass behind it; opens the drawer.
struct MenuButton: View {
    @Environment(ChromeModel.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(chromeAnimation(reduceMotion)) { chrome.drawerOpen = true }
        } label: {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(height: 44)
                .contentShape(Rectangle().inset(by: -8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Menu")
    }
}

extension Palette {
    /// The header's small line: a darker blue than the label, so it reads at a glance.
    static let eyebrow = Color(red: 0.12, green: 0.27, blue: 0.55)
}

/// The bell with today's open reminders as a count; drops the reminders sheet.
struct BellButton: View {
    @Environment(ChromeModel.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(chromeAnimation(reduceMotion)) { chrome.bellOpen.toggle() }
        } label: {
            Image(systemName: chrome.bellOpen ? "bell.fill" : "bell")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: 42, height: 42)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Circle())
        .overlay(alignment: .topTrailing) {
            if chrome.bellCount > 0 {
                Text("\(chrome.bellCount)")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                    .frame(minWidth: 18, minHeight: 18)
                    .background(Circle().fill(Palette.maroon))
                    .offset(x: 3, y: -3)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .accessibilityLabel("Reminders, \(chrome.bellCount) left today")
    }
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
                .padding(.horizontal, 14)
                .frame(height: 42)
                .glassEffect(.regular.interactive(), in: Capsule())
                .glassEffectID("search", in: glass)
                .onAppear { focused = true }
            } else {
                Button {
                    withAnimation(chromeAnimation(reduceMotion)) { chrome.searchOpen = true }
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 42, height: 42)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Circle())
                .glassEffectID("search", in: glass)
                .accessibilityLabel("Search")
            }
        }
    }
}

/// The header's first row on every page: the menu and the small line on the left; the page's chips, search and the
/// bell on the right. The big title sits alone on the row below, at the page margin.
struct HeaderTopRow<Leading: View, Trailing: View>: View {
    let eyebrow: String
    var eyebrowColor: Color = Palette.eyebrow
    var search = false
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    @Environment(ChromeModel.self) private var chrome

    var body: some View {
        HStack(spacing: 10) {
            MenuButton()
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
            BellButton()
        }
        .frame(height: 44)
    }
}

extension HeaderTopRow where Leading == EmptyView, Trailing == EmptyView {
    init(eyebrow: String, eyebrowColor: Color = Palette.eyebrow, search: Bool = false) {
        self.init(eyebrow: eyebrow, eyebrowColor: eyebrowColor, search: search, leading: { EmptyView() }, trailing: { EmptyView() })
    }
}

// MARK: Bottom: the tab capsule, and the Nudge entry floating above its middle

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
        .frame(height: 64)
        .glassEffect(.regular.interactive(), in: Capsule())
    }
}

/// The rim of the orb: the only rainbow on it.
private let rainbowRim = AngularGradient(
    colors: [Color(red: 1, green: 0.45, blue: 0.55), Color(red: 1, green: 0.75, blue: 0.3), Color(red: 0.45, green: 0.85, blue: 0.55),
             Color(red: 0.35, green: 0.65, blue: 1), Color(red: 0.7, green: 0.5, blue: 1), Color(red: 1, green: 0.45, blue: 0.55)],
    center: .center)

/// The bottom of every page: the Nudge entry above the tab capsule, or the full input with the keyboard. They are one
/// glass container, so the pill or orb morphs into the input and back.
struct BottomChrome: View {
    @Environment(ChromeModel.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass
    @FocusState private var typing: Bool
    @State private var showOrbHint = false

    var body: some View {
        GlassEffectContainer(spacing: 14) {
            VStack(spacing: 10) {
                if let mode = chrome.input {
                    inputBar(mode)
                } else {
                    if !chrome.staged { entry.transition(.opacity) }
                    TabCapsule()
                        .glassEffectID("tabs", in: glass)
                }
            }
        }
        // The orb's rainbow rim, drawn over the container: the container draws its glass above anything inside it.
        .overlay(alignment: .bottom) {
            if chrome.variant == .orb && chrome.input == nil && !chrome.staged {
                Capsule().strokeBorder(rainbowRim, lineWidth: 2.5)
                    .frame(width: 84, height: 62)
                    .padding(.bottom, 64 + 10)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 16)
        .animation(chromeAnimation(reduceMotion), value: chrome.input)
        .animation(chromeAnimation(reduceMotion), value: chrome.compact)
        .animation(chromeAnimation(reduceMotion), value: chrome.variant)
        .animation(.easeOut(duration: 0.25), value: chrome.staged)
        .onChange(of: chrome.input) { _, mode in typing = mode == .typing }
    }

    private func open(_ mode: InputMode) {
        chrome.orbHintSeen = true
        withAnimation(chromeAnimation(reduceMotion)) { chrome.input = mode }
    }

    private func close() {
        typing = false
        withAnimation(chromeAnimation(reduceMotion)) { chrome.input = nil; chrome.draft = "" }
    }

    @ViewBuilder private var entry: some View {
        switch chrome.variant {
        case .pill: pill
        case .orb: orb
        }
    }

    // V1: "Tell Nudge…" and a mic, in a glass pill; tap the words to type, the mic to talk. A small orb while a list scrolls.
    @ViewBuilder private var pill: some View {
        if chrome.compact {
            Button { open(.typing) } label: {
                Image(systemName: "character.cursor.ibeam")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: Circle())
            .glassEffectID("entry", in: glass)
            .accessibilityLabel("Tell Nudge")
        } else {
            HStack(spacing: 0) {
                Button { open(.typing) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "character.cursor.ibeam").font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Palette.inkSoft)
                        Text("Tell Nudge…").font(.system(size: 16)).foregroundStyle(Palette.inkSoft)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 18)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Type to Nudge")
                Button { open(.voice) } label: {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Palette.maroon)
                        .frame(width: 42, height: 42)
                        .background(Circle().fill(Palette.maroon.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .padding(.trailing, 5)
                .accessibilityLabel("Talk to Nudge")
            }
            .frame(width: 250, height: 52)
            .glassEffect(.regular.interactive(), in: Capsule())
            .glassEffectID("entry", in: glass)
        }
    }

    // V2: a clear glass orb, rainbow only on its rim: the left half types, the right half talks; hold anywhere to talk.
    private var orb: some View {
        ZStack {
            HStack(spacing: 0) {
                Button { open(.typing) } label: {
                    Image(systemName: "keyboard").font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Type to Nudge")
                Rectangle().fill(Palette.ink.opacity(0.15)).frame(width: 1, height: 26)
                Button { open(.voice) } label: {
                    Image(systemName: "mic.fill").font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Talk to Nudge")
            }
            .foregroundStyle(Palette.ink)
            .frame(width: 84, height: 62)
            .glassEffect(.clear.interactive(), in: Capsule())
            .glassEffectID("entry", in: glass)
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in open(.voice) })
        }
        // The one-time hint sits beside the orb, so it never covers Today's own hint line above.
        .overlay(alignment: .leading) {
            if showOrbHint && !chrome.orbHintSeen {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Tap to type")
                    Text("Hold to talk")
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
                .fixedSize()
                // Past the orb's width, and further than the container's merge distance, so the two stay apart.
                .offset(x: 84 + 18)
                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
                .allowsHitTesting(false)
            }
        }
        .task(id: chrome.variant) {
            guard chrome.variant == .orb, !chrome.orbHintSeen else { return }
            withAnimation(.easeOut(duration: 0.3)) { showOrbHint = true }
            try? await Task.sleep(for: .seconds(5))
            withAnimation(.easeIn(duration: 0.4)) { showOrbHint = false }
        }
    }

    // The full input: + makes a promise, the field, and the mic (or, talking, a listening line and stop).
    private func inputBar(_ mode: InputMode) -> some View {
        @Bindable var chrome = chrome
        return HStack(spacing: 10) {
            Button {} label: {
                Image(systemName: "plus").font(.system(size: 18, weight: .semibold)).foregroundStyle(Palette.ink)
                    .frame(width: 48, height: 48)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: Circle())
            .glassEffectID("plus", in: glass)
            .accessibilityLabel("Make a promise")

            HStack(spacing: 8) {
                if mode == .voice {
                    ListeningBars(still: reduceMotion)
                    Text("Listening…").font(.system(size: 16)).foregroundStyle(Palette.inkSoft)
                    Spacer(minLength: 0)
                    Button { close() } label: {
                        Image(systemName: "stop.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 38, height: 38).background(Circle().fill(Palette.maroon))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Stop")
                } else {
                    TextField("Tell Nudge anything…", text: $chrome.draft, axis: .vertical)
                        .font(.system(size: 16))
                        .lineLimit(1...4)
                        .focused($typing)
                        .submitLabel(.send)
                        .onSubmit { close() }
                    Button { chrome.draft.isEmpty ? withAnimation(chromeAnimation(reduceMotion)) { chrome.input = .voice } : close() } label: {
                        Image(systemName: chrome.draft.isEmpty ? "mic.fill" : "arrow.up")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(chrome.draft.isEmpty ? Palette.maroon : .white)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(chrome.draft.isEmpty ? Palette.maroon.opacity(0.12) : Palette.maroon))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(chrome.draft.isEmpty ? "Talk instead" : "Send")
                }
            }
            .padding(.leading, 16).padding(.trailing, 5)
            .frame(minHeight: 48)
            .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 24))
            .glassEffectID("entry", in: glass)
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

// MARK: The bell's sheet: today's reminders, tick to complete

struct BellSheet: View {
    @Environment(ChromeModel.self) private var chrome

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Today's reminders").font(.system(size: 17, weight: .bold)).foregroundStyle(Palette.ink)
                Spacer()
                Text(chrome.bellCount == 0 ? "All done" : "\(chrome.bellCount) left")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.inkSoft)
                    .contentTransition(.numericText())
            }
            .padding(.bottom, 6)
            if chrome.todayReminders.isEmpty {
                Text("Nothing to remember today.").font(.system(size: 15)).foregroundStyle(Palette.inkSoft)
            }
            ForEach(chrome.todayReminders) { r in
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { chrome.toggleDone(r) }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: r.done ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22))
                            .foregroundStyle(r.done ? Palette.maroon : Palette.inkSoft.opacity(0.6))
                            .contentTransition(.symbolEffect(.replace))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.title).font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(r.done ? Palette.inkSoft : Palette.ink)
                                .strikethrough(r.done, color: Palette.inkSoft)
                            Text(r.time).font(.system(size: 13)).foregroundStyle(Palette.inkSoft)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(r.title), \(r.time)\(r.done ? ", done" : "")")
            }
        }
        .padding(18)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 30))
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
                Label("\(t.streakDays) days", systemImage: "flame.fill")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.ink)
                    .labelStyle(TintedIconLabel(tint: Palette.flame))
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
                Text("PROTOTYPE · NUDGE ENTRY").font(.system(size: 11, weight: .bold)).kerning(1.1).foregroundStyle(Palette.inkSoft)
                Picker("Nudge entry", selection: $chrome.variant) {
                    ForEach(EntryVariant.allCases, id: \.self) { Text($0.rawValue).tag($0) }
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

private struct TintedIconLabel: LabelStyle {
    let tint: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.foregroundStyle(tint)
            configuration.title
        }
    }
}
