import SwiftUI

// MARK: The app's chrome on every page (Liquid Glass): the menu opens the drawer (or swipe in from the left edge),
// and at the bottom one glass group: Nudge, the reminders (Today) or search (the lists), and the tabs.

enum InputMode { case typing, voice }

// Looks to compare on the phone, switched in the drawer under Prototype.

/// Where Nudge and search sit on the list pages.
enum ListLayout: String, CaseIterable {
    /// A row above the tabs, right-aligned: Nudge's orb, then search.
    case twoRows = "Two rows"
    /// The tabs, Nudge's orb and search in one row.
    case oneRow = "One row"
}

enum Frost: String, CaseIterable {
    case light = "Light"
    /// A strong white layer in the glass, so what's underneath barely shows.
    case heavy = "Heavy"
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
    var pageWidth: CGFloat = 402

    var listLayout: ListLayout = .twoRows
    var condenseOnScroll = true
    var frost: Frost = .light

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
            .chromeGlass(Capsule(), onWhite: true, frost: chrome.frost)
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
                    choice("List pages", $chrome.listLayout)
                    choice("Condense on scroll", Binding(get: { chrome.condenseOnScroll ? "On" : "Off" },
                                                         set: { chrome.condenseOnScroll = $0 == "On"; chrome.condensed = false }),
                           options: ["On", "Off"])
                    choice("Frost", $chrome.frost)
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
