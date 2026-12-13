import SwiftUI

/// The top of Today: the date, the title and the chips (the Header component).
public struct TodayHeader: View {
    let date: String
    let streak: Int
    let stars: Int
    let onTitle: () -> Void
    let onSettings: () -> Void

    /// - Parameters:
    ///   - onTitle: tapping "Today" (opens Coming up).
    ///   - onSettings: tapping the gear.
    public init(
        date: String, streak: Int, stars: Int, onTitle: @escaping () -> Void = {},
        onSettings: @escaping () -> Void = {}
    ) {
        self.date = date
        self.streak = streak
        self.stars = stars
        self.onTitle = onTitle
        self.onSettings = onSettings
    }

    public var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(date).eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                Button(action: onTitle) {
                    Text("Today").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: NudgeSpace.s)
            HStack(spacing: NudgeSpace.s) {
                Chip(
                    systemImage: "flame.fill", tint: NudgeColor.coral, text: "\(streak)", label: "\(streak) day streak")
                Chip(systemImage: "star.fill", tint: NudgeColor.gold, text: "\(stars)", label: "\(stars) stars")
                    .anchorPreference(key: StarsChipAnchor.self, value: .bounds) { $0 }
                Chip(systemImage: "gearshape", label: "Settings", action: onSettings)
            }
        }
        .padding(.horizontal, NudgeSpace.page)
    }
}

/// Where the header's stars chip is, so a screen can send stars flying into it (the done moment). Changes nothing
/// about how the header looks.
public struct StarsChipAnchor: PreferenceKey {
    public static var defaultValue: Anchor<CGRect>? { nil }
    public static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

/// One day in the strip.
public struct StripDay: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let faces: [StripFace]
    public init(id: String, name: String, faces: [StripFace]) {
        self.id = id
        self.name = name
        self.faces = faces
    }
}

/// The day strip (approved 2026-11-28; photo circles 2026-12-06): today as a wide dark card with its photo
/// circles and done / total ("Nothing today" when empty), then the next days.
public struct DayStrip: View {
    let todayFaces: [StripFace]
    let done: Int
    let total: Int
    let days: [StripDay]

    public init(todayFaces: [StripFace], done: Int, total: Int, days: [StripDay]) {
        self.todayFaces = todayFaces
        self.done = done
        self.total = total
        self.days = days
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: NudgeSpace.s) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Today").font(NudgeFont.body(16, .bold, relativeTo: .callout)).foregroundStyle(.white)
                        Spacer(minLength: NudgeSpace.m)
                        Text("\(done) / \(total)").font(NudgeFont.body(13, .heavy, relativeTo: .footnote))
                            .foregroundStyle(NudgeColor.nightCount)
                    }
                    if todayFaces.isEmpty {
                        Text("Nothing today").font(NudgeFont.caption).foregroundStyle(.white.opacity(0.75))
                    } else {
                        FaceStack(todayFaces, size: 26)
                    }
                }
                .padding(.horizontal, NudgeSpace.m).padding(.vertical, 10)
                .frame(minWidth: 184)
                .background(
                    LinearGradient(
                        colors: [NudgeColor.night, NudgeColor.nightDeep], startPoint: .top, endPoint: .bottom),
                    in: RoundedRectangle(cornerRadius: NudgeRadius.card)
                )
                .overlay(RoundedRectangle(cornerRadius: NudgeRadius.card).strokeBorder(NudgeColor.nightRim))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    todayFaces.isEmpty
                        ? "Today, nothing today" : "Today, \(done) of \(total) done, \(Self.friends(todayFaces.count))")
                ForEach(days) { day in
                    VStack(spacing: 6) {
                        Text(day.name).font(NudgeFont.body(13, .heavy, relativeTo: .footnote))
                            .foregroundStyle(NudgeColor.ink)
                        FaceStack(day.faces, size: 22, limit: 2)
                    }
                    .frame(minWidth: 62, minHeight: 64)
                    .padding(.horizontal, 4)
                    .nudgeGlass(.chip, in: RoundedRectangle(cornerRadius: NudgeRadius.card))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(day.name), \(Self.friends(day.faces.count))")
                }
            }
            .padding(.horizontal, NudgeSpace.m).padding(.vertical, 10)
        }
        // The glass shadows reach past the strip; don't cut them off.
        .scrollClipDisabled()
    }

    private static func friends(_ count: Int) -> String {
        count == 1 ? "1 friend" : "\(count) friends"
    }
}

/// The reminders tray, folded: the count and what's in it. Tapping it opens the tray.
public struct ReminderTray: View {
    let title: String
    let detail: String
    let onOpen: () -> Void

    public init(title: String, detail: String, onOpen: @escaping () -> Void = {}) {
        self.title = title
        self.detail = detail
        self.onOpen = onOpen
    }

    public var body: some View {
        Button(action: onOpen) {
            HStack(spacing: NudgeSpace.m) {
                Image(systemName: "bell").font(NudgeFont.label).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(NudgeFont.label)
                    Text(detail).font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft).lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.up").font(NudgeFont.caption).accessibilityHidden(true)
            }
            .foregroundStyle(NudgeColor.ink)
            .padding(.horizontal, NudgeSpace.l).frame(minHeight: 54)
            .nudgeGlass(.chip, in: RoundedRectangle(cornerRadius: NudgeSpace.xxl))
        }
        .buttonStyle(.plain)
    }
}

/// The action bar: + and "Tell Nudge anything…" with the mic.
public struct ActionBar: View {
    let onAdd: () -> Void
    let onTell: () -> Void
    let onSpeak: () -> Void

    public init(
        onAdd: @escaping () -> Void = {}, onTell: @escaping () -> Void = {}, onSpeak: @escaping () -> Void = {}
    ) {
        self.onAdd = onAdd
        self.onTell = onTell
        self.onSpeak = onSpeak
    }

    public var body: some View {
        HStack(spacing: NudgeSpace.s) {
            Button(action: onAdd) {
                Image(systemName: "plus").font(NudgeFont.chip).foregroundStyle(NudgeColor.ink)
                    .frame(width: 52, height: 52).nudgeGlass(.chip, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add")
            HStack {
                Button(action: onTell) {
                    Text("Tell Nudge anything…").font(NudgeFont.body(16, .regular, relativeTo: .body))
                        .foregroundStyle(NudgeColor.inkSoft)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                Button(action: onSpeak) {
                    Image(systemName: "mic.fill").foregroundStyle(NudgeColor.maroon)
                        .frame(width: 44, height: 44).background(NudgeColor.maroon.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Speak")
            }
            .padding(.leading, NudgeSpace.l).padding(.trailing, 4).frame(minHeight: 52)
            .nudgeGlass(.chip, in: Capsule())
        }
    }
}

/// The four tabs: Today, Coming up, Friends, Notes.
public struct TabBar: View {
    public enum Tab: String, CaseIterable, Sendable {
        case today = "Today"
        case comingUp = "Coming up"
        case friends = "Friends"
        case notes = "Notes"

        var systemImage: String {
            switch self {
            case .today: "sparkles"
            case .comingUp: "calendar"
            case .friends: "person.2"
            case .notes: "square.and.pencil"
            }
        }
    }

    @Binding var selection: Tab
    @Environment(\.colorScheme) private var scheme

    public init(selection: Binding<Tab>) { _selection = selection }

    public var body: some View {
        HStack {
            ForEach(Tab.allCases, id: \.self) { tab in
                Button {
                    selection = tab
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.systemImage).font(.system(.title3, weight: .medium))
                        Text(tab.rawValue).font(NudgeFont.tab).fontWeight(selection == tab ? .heavy : .semibold)
                    }
                    .foregroundStyle(color(selected: selection == tab))
                    .frame(maxWidth: .infinity, minHeight: 58)
                    // Obsidian: the selected tab is white on a faint pill instead of berry.
                    .background {
                        if selection == tab && scheme == .dark {
                            Capsule().fill(.white.opacity(0.09)).padding(.vertical, 4)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .padding(.horizontal, NudgeSpace.s)
        .nudgeGlass(.chip, in: Capsule())
    }

    private func color(selected: Bool) -> Color {
        switch (selected, scheme == .dark) {
        case (true, false): NudgeColor.maroon
        case (true, true): NudgeColor.ink
        case (false, false): NudgeColor.ink
        case (false, true): NudgeColor.quiet
        }
    }
}

#Preview("Header") {
    TodayHeader(date: "Tue, Nov 24", streak: 41, stars: 45).padding(.vertical).background(NudgeColor.sky)
}

#Preview("Day strip, with photo circles and empty") {
    let face = { (name: String) in StripFace(name: name) }
    VStack {
        DayStrip(
            todayFaces: [StripFace(name: "Sam", count: 2), face("Noah"), face("Priya Shah")], done: 1, total: 4,
            days: [StripDay(id: "wed", name: "Wed", faces: [face("Leo")])])
        DayStrip(todayFaces: [], done: 0, total: 0, days: [StripDay(id: "wed", name: "Wed", faces: [])])
    }
    .background(NudgeColor.sky)
}

#Preview("Tray and action bar") {
    VStack {
        ReminderTray(title: "2 reminders today", detail: "Pick up Sam's jersey · Gym at 6 PM")
        ActionBar()
    }
    .padding().background(NudgeColor.sky)
}

#Preview("Tab bar, each tab") {
    VStack {
        ForEach(TabBar.Tab.allCases, id: \.self) { tab in TabBar(selection: .constant(tab)) }
    }
    .padding().background(NudgeColor.sky)
}
