import SwiftUI

// MARK: The app's chrome on every page (Liquid Glass): the menu opens the drawer (or swipe in from the left edge),
// and at the bottom one glass group: Nudge, the reminders (Today) or search (the lists), and the tabs.

enum InputMode { case typing, voice }

/// What the prototype's panels (tuning, streak moments) do on Today. The panels live in RootView and take no
/// inputs, so Today redrawing many times a second (its bubbles, flame and frame counter) never rebuilds them:
/// rebuilt mid-tap, a picker could lose the tap and snap back to the old value.
struct PanelActions {
    var scenario: (Scenario) -> Void = { _ in }
    var allClear: () -> Void = {}
    var streakDemo: (StreakDemo) -> Void = { _ in }
    var streakPlay: (StreakPlay) -> Void = { _ in }
    var resetTuning: () -> Void = {}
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
    @ObservationIgnored var panelActions = PanelActions()
    /// The streak going up, full screen over everything (RootView draws it), and where the chip is so the flame
    /// can fly out of it and back. When the flame lands back in the chip, Today takes the new number.
    var streakMoment: StreakMoment?
    var streakChipFrame: CGRect = .zero
    @ObservationIgnored var streakLanded: (StreakMoment) -> Void = { _ in }
    /// The streak panel (hold the streak chip, or the drawer's "Streak moments").
    var showStreakLab = false
    var pageWidth: CGFloat = 402
    /// The tab change to try (Tim, 2026-12-15). A: the small line and the big title both roll to the next tab's,
    /// Today included. B: only the small line rolls; the big title crossfades with its page. Launch with
    /// `-tabRoll B` to start on B.
    var titleRolls = UserDefaults.standard.string(forKey: "tabRoll") != "B"
    /// What Today's header says, so the list headers can say it while Today shows and roll from it.
    var todayLine = ""
    var todayTitle = "Today"

    /// The small line and the big title every header shows on a tab change: the tab showing's.
    var shownLine: String { tab == .today ? todayLine : ListPage.line(for: tab) }
    var shownTitle: String { tab == .today ? todayTitle : tab.title }


    var trayReminders: [Reminder] { Reminder.sorted(reminders.filter { $0.day == trayDay }) }
    var trayLeft: Int { trayReminders.filter { !$0.done }.count }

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
    /// The chrome's glass. Over a pale page it gets a light grey tint and a rim so it reads against the page (the way
    /// Notion's buttons do).
    func chromeGlass<S: Shape>(_ shape: S, onWhite: Bool, interactive: Bool = true) -> some View {
        let glass = onWhite ? Glass.regular.tint(Color(white: 0.5).opacity(0.12)) : Glass.regular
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

/// A roomy search field with Cancel (Netflix-style), docked on the keyboard: it searches the page you're on.
struct SearchField: View {
    /// The bottom group's glass: the search circle grows into this field.
    let glass: Namespace.ID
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
            .chromeGlass(Capsule(), onWhite: true)
            .glassEffectID("search", in: glass)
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
        case .comingUp: "Search promises"
        case .notes: "Search notes"
        case .today: "Search"
        }
    }
}

/// The header's first row on every page: the menu and the small line on the left; on Today, the streak and star
/// chips on the right. The big title sits alone on the row below.
struct HeaderTopRow<Leading: View, Trailing: View>: View {
    let eyebrow: String
    var eyebrowColor: Color = Palette.eyebrow
    @ViewBuilder var leading: Leading
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            MenuButton()
            leading
            Text(eyebrow).eyebrowStyle(eyebrowColor)
            Spacer(minLength: 4)
            trailing
        }
        .frame(height: 46)
    }
}

extension Text {
    /// The header's small line.
    func eyebrowStyle(_ color: Color = Palette.eyebrow) -> some View {
        font(.system(size: 13.5, weight: .bold)).kerning(1.1)
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .contentTransition(.numericText())
    }
}



// MARK: The pages' background (Friends, Coming up, Notes): a cool off-white with a faint wash of Today's sky over the
// top quarter, so the pages feel related to Today and the glass reads as glass

struct PageBackground: View {
    var body: some View {
        Palette.page.overlay(alignment: .top) {
            LinearGradient(colors: [Palette.sky.opacity(0.08), Palette.sky.opacity(0)], startPoint: .top, endPoint: .bottom)
                .containerRelativeFrame(.vertical) { h, _ in h * 0.25 }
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

                // Prototype only: which tab change to try.
                VStack(alignment: .leading, spacing: 8) {
                    Text("TAB CHANGE TO TRY").font(.system(size: 12, weight: .bold)).kerning(1.2)
                        .foregroundStyle(Palette.inkSoft)
                    Picker("Tab change", selection: Binding(get: { chrome.titleRolls }, set: { chrome.titleRolls = $0 })) {
                        Text("A · line + title").tag(true)
                        Text("B · line only").tag(false)
                    }
                    .pickerStyle(.segmented)
                    Text(chrome.titleRolls ? "The small line and the big title roll." : "Only the small line rolls; the title fades.")
                        .font(.system(size: 13)).foregroundStyle(Palette.inkSoft)
                }
                .padding(.top, 22)

                VStack(spacing: 2) {
                    row("person.badge.plus", "Invite a friend", soon: true) {}
                    row("questionmark.bubble", "Help and feedback") {}
                    // Prototype only: the streak moments to try (also: hold the streak chip).
                    row("flame", "Streak moments") {
                        withAnimation(chromeAnimation(reduceMotion)) { chrome.drawerOpen = false }
                        chrome.showStreakLab = true
                    }
                    row("gearshape", "Settings") {
                        withAnimation(chromeAnimation(reduceMotion)) { chrome.drawerOpen = false }
                        chrome.showTuning = true
                    }
                    row("person.crop.circle", "Account") {}
                }
                .padding(.top, 22)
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
