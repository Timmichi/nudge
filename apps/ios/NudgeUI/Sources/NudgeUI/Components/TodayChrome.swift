import SwiftUI

/// The top of Today: the date, the title and the chips (the Header component).
public struct TodayHeader: View {
    let date: String
    let streak: Int
    let stars: Int

    public init(date: String, streak: Int, stars: Int) {
        self.date = date
        self.streak = streak
        self.stars = stars
    }

    public var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(date).eyebrow(.page).foregroundStyle(NudgeColor.blueText)
                Text("Today").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
            }
            Spacer(minLength: NudgeSpace.s)
            HStack(spacing: NudgeSpace.s) {
                Chip(systemImage: "flame.fill", tint: NudgeColor.coral, text: "\(streak)")
                Chip(systemImage: "star.fill", tint: NudgeColor.gold, text: "\(stars)")
                Chip(systemImage: "gearshape")
            }
        }
        .padding(.horizontal, NudgeSpace.page)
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

/// The day strip (approved 2026-11-28): today as a wide dark card with its faces and done / total, then the next days.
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
                            .foregroundStyle(NudgeColor.gold)
                    }
                    FaceStack(todayFaces, size: 26)
                }
                .padding(.horizontal, NudgeSpace.m).padding(.vertical, 10)
                .frame(width: 184)
                .background(Color(light: 0x1C2742, dark: 0x26324F), in: RoundedRectangle(cornerRadius: 22))
                ForEach(days) { day in
                    VStack(spacing: 6) {
                        Text(day.name).font(NudgeFont.body(13, .heavy, relativeTo: .footnote))
                            .foregroundStyle(NudgeColor.ink)
                        FaceStack(day.faces, size: 22, limit: 2)
                    }
                    .frame(minWidth: 62, minHeight: 64)
                    .padding(.horizontal, 4)
                    .nudgeGlass(.chip, in: RoundedRectangle(cornerRadius: 22))
                }
            }
            .padding(.horizontal, NudgeSpace.m).padding(.vertical, 10)
        }
    }
}

/// The reminders tray, folded: the count and what's in it.
public struct ReminderTray: View {
    let title: String
    let detail: String

    public init(title: String, detail: String) {
        self.title = title
        self.detail = detail
    }

    public var body: some View {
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
        .nudgeGlass(.chip, in: RoundedRectangle(cornerRadius: 24))
    }
}

/// The action bar: + and "Tell Nudge anything…" with the mic.
public struct ActionBar: View {
    public init() {}

    public var body: some View {
        HStack(spacing: NudgeSpace.s) {
            Image(systemName: "plus").font(NudgeFont.chip).foregroundStyle(NudgeColor.ink)
                .frame(width: 52, height: 52).nudgeGlass(.chip, in: Circle())
                .accessibilityLabel("Add")
            HStack {
                Text("Tell Nudge anything…").font(NudgeFont.body(16, .regular, relativeTo: .body))
                    .foregroundStyle(NudgeColor.inkSoft)
                Spacer()
                Image(systemName: "mic.fill").foregroundStyle(NudgeColor.maroon)
                    .frame(width: 38, height: 38).background(NudgeColor.maroon.opacity(0.12), in: Circle())
                    .accessibilityLabel("Speak")
            }
            .padding(.leading, NudgeSpace.l).padding(.trailing, 7).frame(minHeight: 52)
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

    public init(selection: Binding<Tab>) { _selection = selection }

    public var body: some View {
        HStack {
            ForEach(Tab.allCases, id: \.self) { tab in
                Button {
                    selection = tab
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.systemImage).font(.system(size: 20, weight: .medium))
                        Text(tab.rawValue).font(NudgeFont.tab).fontWeight(selection == tab ? .heavy : .semibold)
                    }
                    .foregroundStyle(selection == tab ? NudgeColor.maroon : NudgeColor.ink)
                    .frame(maxWidth: .infinity, minHeight: 58)
                }
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .padding(.horizontal, NudgeSpace.s)
        .nudgeGlass(.chip, in: Capsule())
    }
}
