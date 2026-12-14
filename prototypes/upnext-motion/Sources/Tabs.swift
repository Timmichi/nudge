import SwiftUI

// MARK: Tabs: Today, Coming up, Friends, Notes over one shared, slowly drifting backdrop

enum AppTab: CaseIterable {
    case today, comingUp, friends, notes

    var title: String {
        switch self {
        case .today: "Today"
        case .comingUp: "Coming up"
        case .friends: "Friends"
        case .notes: "Notes"
        }
    }

    var icon: String {
        switch self {
        case .today: "sparkles"
        case .comingUp: "calendar"
        case .friends: "person.2"
        case .notes: "square.and.pencil"
        }
    }
}

/// The backdrop lives above the tab switch, so changing tabs never restarts it: its bubbles keep drifting through
/// the switch. Today stays mounted (hidden, not rebuilt) so its board keeps its state.
struct RootView: View {
    let resetTuning: () -> Void
    @State private var tab: AppTab = .today
    /// Animated on its own, so the sky cross-fades while the pages themselves swap in one frame, as in the app.
    @State private var sky = true

    var body: some View {
        ZStack {
            DriftingBackdrop(sky: sky)
            UpNextView(resetTuning: resetTuning, tab: tab, onTab: select)
                .opacity(tab == .today ? 1 : 0)
                .allowsHitTesting(tab == .today)
            if tab != .today {
                ListPage(tab: tab, onTab: select)
            }
        }
        .sensoryFeedback(.selection, trigger: tab)
    }

    private func select(_ next: AppTab) {
        guard next != tab else { return }
        tab = next
        withAnimation(.easeInOut(duration: 0.35)) { sky = next == .today }
    }
}

/// One layer behind the whole screen, never clipped (F3). Big faint bubbles drifting on a slow loop (one turn a minute, a few dozen points), on every tab. On Today they sit
/// on the blue sky in white; on the plain pages the sky fades to white and they turn a light blue-grey, fainter.
/// Reduce Motion: they stay put.
struct DriftingBackdrop: View {
    let sky: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.white
                LinearGradient(
                    colors: [Color(red: 0.61, green: 0.78, blue: 0.95), Color(red: 0.84, green: 0.91, blue: 0.97), .white],
                    startPoint: .top, endPoint: .bottom)
                    .opacity(sky ? 1 : 0)
                TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { ctx in
                    let time = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
                    ZStack {
                        ForEach(Self.circles.indices, id: \.self) { i in
                            let c = Self.circles[i]
                            let drift = Self.drift(c, time)
                            ZStack {
                                Circle()
                                    .fill(.white.opacity(0.12))
                                    .overlay(Circle().stroke(.white.opacity(0.45), lineWidth: 1))
                                    .opacity(sky ? 1 : 0)
                                Circle()
                                    .fill(Color(red: 0.86, green: 0.91, blue: 0.97).opacity(0.22))
                                    .overlay(Circle().stroke(Color(red: 0.64, green: 0.72, blue: 0.84).opacity(0.35), lineWidth: 1))
                                    .opacity(sky ? 0 : 1)
                            }
                            .frame(width: c.size, height: c.size)
                            .position(x: geo.size.width * c.x + drift.width, y: geo.size.height * c.y + drift.height)
                        }
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private struct Drifter {
        let x: Double, y: Double, size: Double
        /// How far it wanders each way, in points, and where in the minute it starts.
        let reach: Double, phase: Double
    }

    private static let loop: Double = 60

    private static let circles: [Drifter] = [
        Drifter(x: 0.85, y: 0.08, size: 340, reach: 34, phase: 0.0),
        Drifter(x: 0.05, y: 0.30, size: 300, reach: 40, phase: 0.27),
        Drifter(x: 0.90, y: 0.55, size: 320, reach: 30, phase: 0.55),
        Drifter(x: 0.15, y: 0.82, size: 260, reach: 38, phase: 0.8),
    ]

    /// A slow ellipse: x and y on the same one-minute loop, a quarter turn apart.
    private static func drift(_ c: Drifter, _ time: Double) -> CGSize {
        let a = (time / loop + c.phase) * 2 * .pi
        return CGSize(width: c.reach * sin(a), height: c.reach * 0.7 * cos(a))
    }
}

// MARK: Page header: the eyebrow, the big title and the settings button in the same place on every page

struct PageHeader: View {
    let eyebrow: String
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(eyebrow)
                .font(.system(size: 12, weight: .bold)).kerning(1.2)
                .foregroundStyle(Palette.label)
                .frame(height: 22)
            HStack {
                Text(title)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.ink)
                Spacer(minLength: 4)
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 42, height: 42)
                    .glassEffect(.regular.interactive(), in: Circle())
            }
        }
        .padding(.horizontal, 22)
    }
}

// MARK: The plain pages (stubs, enough rows to scroll)

struct ListPage: View {
    let tab: AppTab
    let onTab: (AppTab) -> Void

    var body: some View {
        VStack(spacing: 10) {
            PageHeader(eyebrow: eyebrow, title: tab.title)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch tab {
                    case .friends: friends
                    case .comingUp: comingUp
                    default: notes
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 24)
            }
            .scrollContentBackground(.hidden)
            BottomBar(showStrip: true, tab: tab, onTab: onTab) { EmptyView() }
        }
    }

    private var eyebrow: String {
        switch tab {
        case .friends: "\(Self.people.count) FRIENDS"
        case .comingUp: "NEXT 2 WEEKS"
        default: "\(Self.noteLines.count) NOTES"
        }
    }

    // Friends: who needs you first, then everyone else.
    private static let people: [(face: String?, name: String, line: String, pips: Int)] = [
        ("noah", "Noah", "Rhythm due Sat", 2), ("mom", "Mom", "Birthday in 6 days", 2),
        ("sam", "Sam", "Rhythm due Dec 2", 4), ("priya", "Priya", "Rhythm due Dec 3", 3),
        ("leo", "Leo", "Rhythm due Dec 4", 3), (nil, "Maya", "Rhythm due Dec 6", 3),
        (nil, "Rachel", "Rhythm due Dec 7", 4), (nil, "Jonah", "Rhythm due Dec 9", 5),
        (nil, "Ava", "Rhythm due Dec 11", 3), (nil, "Theo", "Rhythm due Dec 12", 4),
        (nil, "Grace", "Rhythm due Dec 14", 5), (nil, "Dad", "Rhythm due Dec 15", 4),
        (nil, "Lena", "Rhythm due Dec 18", 3), (nil, "Marcus", "Rhythm due Dec 20", 5),
    ]

    private var friends: some View {
        ForEach(Array(Self.people.enumerated()), id: \.offset) { i, p in
            if i == 0 { section("THIS WEEK · 2") }
            if i == 2 { section("EVERYONE ELSE") }
            HStack(spacing: 14) {
                face(p.face, p.name)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.ink)
                    Text(p.line).font(.system(size: 14)).foregroundStyle(Palette.inkSoft)
                }
                Spacer()
                HStack(spacing: 3) {
                    ForEach(0..<5, id: \.self) { k in
                        Capsule().fill(k < p.pips ? Palette.gold : Palette.ink.opacity(0.12)).frame(width: 12, height: 4)
                    }
                }
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.inkSoft)
            }
            .padding(.vertical, 10)
        }
    }

    // Coming up: promises and reminders by day, on white cards with a hairline edge.
    private static let days: [(day: String, items: [(title: String, line: String, promise: Bool)])] = [
        ("Sat, Nov 28", [("Help Mathias move his couch", "Promise · 2 PM", true), ("Chest day at the gym", "Reminder", false)]),
        ("Sun, Nov 29", [("Give Leo his book back", "Promise", true), ("Pray for Noah's interview", "Promise", true)]),
        ("Mon, Nov 30", [("Call Rachel", "Daily promise", true), ("Buy ingredients", "Reminder", false)]),
        ("Tue, Dec 1", [("Bring some soup to Noah", "Promise", true)]),
        ("Thu, Dec 3", [("Basketball with Sam", "Promise · 6 PM", true), ("Pick up Sam's jersey", "Reminder", false)]),
        ("Sat, Dec 5", [("Mom's birthday dinner", "Promise · 7 PM", true)]),
        ("Tue, Dec 8", [("Ask Priya how the offer went", "Promise", true)]),
    ]

    private var comingUp: some View {
        ForEach(Array(Self.days.enumerated()), id: \.offset) { _, d in
            Text(d.day).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                .padding(.top, 18).padding(.bottom, 8)
            VStack(spacing: 8) {
                ForEach(Array(d.items.enumerated()), id: \.offset) { _, item in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
                            Text(item.line).font(.system(size: 13)).foregroundStyle(Palette.inkSoft)
                        }
                        Spacer()
                        if item.promise {
                            Image("stamp-handshake").resizable().renderingMode(.template).scaledToFit()
                                .foregroundStyle(Palette.maroon).frame(width: 24, height: 24)
                        } else {
                            Image(systemName: "bell").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.inkSoft)
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(.white, in: RoundedRectangle(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Palette.ink.opacity(0.08), lineWidth: 1))
                }
            }
        }
    }

    // Notes: a stub.
    private static let noteLines = [
        "Noah starts the new job on Monday", "Mom wants the blue scarf, not the grey one", "Sam's jersey number is 23",
        "Priya's offer: hear back by Friday", "Leo's book: The Overstory", "Rachel's kids: Ella and Finn",
    ]

    private var notes: some View {
        ForEach(Self.noteLines, id: \.self) { line in
            Text(line).font(.system(size: 16)).foregroundStyle(Palette.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(.white, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(Palette.ink.opacity(0.08), lineWidth: 1))
                .padding(.top, 10)
        }
    }

    private func section(_ title: String) -> some View {
        Text(title).font(.system(size: 12, weight: .bold)).kerning(1.2).foregroundStyle(Palette.inkSoft)
            .padding(.top, 16).padding(.bottom, 4)
    }

    private func face(_ asset: String?, _ name: String) -> some View {
        Group {
            if let asset {
                Image("head-\(asset)").resizable().scaledToFill()
            } else {
                Text(name.prefix(1)).font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.inkSoft)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Palette.softBlue)
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(Circle())
        .overlay(Circle().stroke(Palette.ink.opacity(0.08), lineWidth: 1))
    }
}
