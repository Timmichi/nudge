import SwiftUI

// MARK: The app's chrome on every page (Liquid Glass): the menu opens the drawer (or swipe in from the left edge),
// search on the lists, and at the bottom one glass group: the reminders, the "Tell Nudge…" pill and the tabs.

enum InputMode { case typing, voice }

// Looks to compare on the phone, switched in the drawer under Prototype.

/// What shares the bottom row with the "Tell Nudge…" pill.
enum BottomStyle: String, CaseIterable {
    /// A slim reminders strip above the pill (Today only).
    case strip = "Strip"
    /// The pill on the left, a reminders button on the right.
    case right = "Right"
    /// Search on the left, the pill (with Nudge's mark) in the middle, reminders on the right.
    case notion = "Notion"
}

enum TypingStyle: String, CaseIterable {
    /// The field docks on the keyboard over the page.
    case docked = "Docked"
    /// The pill grows into a near-full-height chat sheet.
    case chat = "Chat"
}

enum Frost: String, CaseIterable {
    case light = "Light"
    /// A strong white layer in the glass, so what's underneath barely shows.
    case heavy = "Heavy"
}

/// The background of Friends, Coming up and Notes (Today keeps its sky).
enum PageLook: String, CaseIterable {
    case soft = "Soft"
    case drift = "Drift"
    case white = "White"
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
    /// Condense off: the pill shrinks to a small orb while a list scrolls.
    var compact = false
    /// Condense on: scrolled down a list, the tabs shrink to one circle and the bottom becomes one row.
    var condensed = false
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
    @ObservationIgnored var trayActions = TrayActions()
    var pageWidth: CGFloat = 402

    var bottomStyle: BottomStyle = .strip
    var condenseOnScroll = true
    var typingStyle: TypingStyle = .docked
    var frost: Frost = .light
    var pageLook: PageLook = .soft

    var trayReminders: [Reminder] { Reminder.sorted(reminders.filter { $0.day == trayDay }) }
    var trayLeft: Int { trayReminders.filter { !$0.done }.count }
    /// In the Notion-style row, search lives at the bottom; otherwise in the header.
    var searchAtBottom: Bool { bottomStyle == .notion }
    var chatOpen: Bool { input != nil && typingStyle == .chat }

    func select(_ next: AppTab) {
        guard next != tab else { return }
        closeSearch()
        trayOpen = false
        condensed = false
        tab = next
    }

    func closeSearch() {
        searchOpen = false
        searchText = ""
    }
}

/// One spring for the chrome, or a plain fade with Reduce Motion.
func chromeAnimation(_ reduceMotion: Bool) -> Animation {
    reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.82)
}

// MARK: The chrome's glass

extension View {
    /// The chrome's glass. Over a white page it gets a light grey tint and a rim so it reads against the page (the way
    /// Notion's buttons do); heavy frost fills it with white so what's behind barely shows.
    func chromeGlass<S: Shape>(_ shape: S, onWhite: Bool, frost: Frost = .light, interactive: Bool = true) -> some View {
        var glass = Glass.regular
        switch (frost, onWhite) {
        case (.light, false): break
        case (.light, true): glass = glass.tint(Color(white: 0.5).opacity(0.12))
        case (.heavy, false): glass = glass.tint(.white.opacity(0.8))
        case (.heavy, true): glass = glass.tint(Color(white: 0.97).opacity(0.92))
        }
        return glassEffect(interactive ? glass.interactive() : glass, in: shape)
            .overlay(shape.stroke(Color.black.opacity(onWhite ? 0.08 : 0), lineWidth: 0.75).allowsHitTesting(false))
    }
}

// MARK: Header pieces (44 pt, the height of Today's streak and star chips)

/// The menu: three lines in a glass circle; opens the drawer.
struct MenuButton: View {
    @Environment(ChromeModel.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(chromeAnimation(reduceMotion)) { chrome.drawerOpen = true }
        } label: {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .chromeGlass(Circle(), onWhite: chrome.tab != .today)
        .accessibilityLabel("Menu")
    }
}

extension Palette {
    /// The header's small line: a darker blue than the label, so it reads at a glance.
    static let eyebrow = Color(red: 0.12, green: 0.27, blue: 0.55)
    /// Friends, Coming up and Notes: a cool off-white, not pure white.
    static let page = Color(red: 0.961, green: 0.969, blue: 0.980)
    static let sky = Color(red: 0.61, green: 0.78, blue: 0.95)
}

struct SearchButton: View {
    @Environment(ChromeModel.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var size: CGFloat = 44

    var body: some View {
        Button {
            withAnimation(chromeAnimation(reduceMotion)) { chrome.trayOpen = false; chrome.searchOpen = true }
        } label: {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .chromeGlass(Circle(), onWhite: chrome.tab != .today, frost: chrome.frost)
        .accessibilityLabel("Search")
    }
}

/// A roomy search field with Cancel (Netflix-style): in the header, or docked on the keyboard in the Notion row.
struct SearchField: View {
    @Environment(ChromeModel.self) private var chrome
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var chrome = chrome
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.inkSoft)
                TextField(placeholder, text: $chrome.searchText)
                    .font(.system(size: 17))
                    .foregroundStyle(Palette.ink)
                    .focused($focused)
                    .submitLabel(.search)
                if !chrome.searchText.isEmpty {
                    Button { chrome.searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 17)).foregroundStyle(Palette.inkSoft)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear")
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .chromeGlass(Capsule(), onWhite: true, frost: .heavy)
            Button("Cancel") {
                focused = false
                withAnimation(chromeAnimation(reduceMotion)) { chrome.closeSearch() }
            }
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(Palette.ink)
        }
        .onAppear { focused = true }
    }

    private var placeholder: String {
        switch chrome.tab {
        case .friends: "Search friends"
        case .comingUp: "Search what's coming up"
        case .notes: "Search notes"
        case .today: "Search"
        }
    }
}

/// The header's first row on every page: the menu and the small line on the left; the page's chips or search on
/// the right. Searching, the row becomes the search field. The big title sits alone on the row below.
struct HeaderTopRow<Leading: View, Trailing: View>: View {
    let eyebrow: String
    var eyebrowColor: Color = Palette.eyebrow
    var search = false
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing
    @Environment(ChromeModel.self) private var chrome

    var body: some View {
        HStack(spacing: 10) {
            if search && chrome.searchOpen && !chrome.searchAtBottom {
                SearchField().transition(.opacity)
            } else {
                MenuButton()
                leading
                Text(eyebrow)
                    .font(.system(size: 13.5, weight: .bold)).kerning(1.1)
                    .foregroundStyle(eyebrowColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.numericText())
                Spacer(minLength: 4)
                trailing
                if search && !chrome.searchAtBottom { SearchButton() }
            }
        }
        .frame(height: 46)
    }
}

extension HeaderTopRow where Leading == EmptyView, Trailing == EmptyView {
    init(eyebrow: String, eyebrowColor: Color = Palette.eyebrow, search: Bool = false) {
        self.init(eyebrow: eyebrow, eyebrowColor: eyebrowColor, search: search, leading: { EmptyView() }, trailing: { EmptyView() })
    }
}

// MARK: The pages' background (Friends, Coming up, Notes)

struct PageBackground: View {
    let look: PageLook
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch look {
        case .white: Color.white
        case .soft: soft
        case .drift: soft.overlay { drift }
        }
    }

    /// A cool off-white with a faint wash of Today's sky over the top quarter, so the pages feel related to Today.
    private var soft: some View {
        Palette.page.overlay(alignment: .top) {
            LinearGradient(colors: [Palette.sky.opacity(0.08), Palette.sky.opacity(0)], startPoint: .top, endPoint: .bottom)
                .containerRelativeFrame(.vertical) { h, _ in h * 0.25 }
        }
    }

    /// Today's big faint bubbles, very faint, drifting slowly (still with Reduce Motion).
    private var drift: some View {
        GeometryReader { geo in
            TimelineView(.animation(paused: reduceMotion)) { ctx in
                let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
                let spots: [(x: Double, y: Double, d: Double)] = [(0.85, 0.08, 340), (0.05, 0.3, 300), (0.9, 0.55, 320), (0.15, 0.82, 260)]
                ZStack {
                    ForEach(spots.indices, id: \.self) { i in
                        let s = spots[i]
                        let phase = t / 60 * 2 * .pi + Double(i) * 1.7
                        Circle()
                            .fill(Palette.sky.opacity(0.07))
                            .overlay(Circle().stroke(Palette.sky.opacity(0.2), lineWidth: 1))
                            .frame(width: s.d, height: s.d)
                            .position(x: geo.size.width * s.x + 18 * cos(phase), y: geo.size.height * s.y + 14 * sin(phase))
                    }
                }
            }
        }
    }
}

extension View {
    /// A white card on the page, with a soft edge.
    func pageCard(radius: CGFloat = 18) -> some View {
        background(.white, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Palette.ink.opacity(0.06), lineWidth: 1))
            .shadow(color: .black.opacity(0.035), radius: 8, y: 2)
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
        ScrollView {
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
                .padding(.top, 22)

                VStack(alignment: .leading, spacing: 10) {
                    Text("PROTOTYPE").font(.system(size: 11, weight: .bold)).kerning(1.1).foregroundStyle(Palette.inkSoft)
                    choice("Bottom row", $chrome.bottomStyle)
                    choice("Condense on scroll", Binding(get: { chrome.condenseOnScroll ? "On" : "Off" },
                                                         set: { chrome.condenseOnScroll = $0 == "On"; chrome.condensed = false }),
                           options: ["On", "Off"])
                    choice("Typing", $chrome.typingStyle)
                    choice("Frost", $chrome.frost)
                    choice("Page", $chrome.pageLook)
                }
                .padding(.top, 26)
                .padding(.bottom, 24)
            }
            .padding(.horizontal, 24)
            .padding(.top, 30)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 300, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.white.ignoresSafeArea())
    }

    private func choice<V: Hashable & RawRepresentable & CaseIterable>(_ title: String, _ value: Binding<V>) -> some View
    where V.RawValue == String, V.AllCases: RandomAccessCollection {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
            Picker(title, selection: value) {
                ForEach(Array(V.allCases), id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }

    private func choice(_ title: String, _ value: Binding<String>, options: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink)
            Picker(title, selection: value) {
                ForEach(options, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.segmented)
        }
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
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(soon)
    }
}
