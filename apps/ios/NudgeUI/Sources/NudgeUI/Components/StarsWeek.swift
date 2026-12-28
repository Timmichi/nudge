import SwiftUI

/// The week's stars, on the page's stars side: "This week" and "770 of 800", over a quiet bar filling toward the
/// week's limit. The screen gives the numbers.
public struct StarsWeek: View {
    let week: Int
    let limit: Int

    public init(week: Int, limit: Int) {
        self.week = max(0, week)
        self.limit = max(1, limit)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            HStack {
                Text("This week").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                Spacer(minLength: NudgeSpace.s)
                Text("\(week) of \(limit)").font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
            }
            GeometryReader { proxy in
                Capsule().fill(NudgeColor.line)
                    .overlay(alignment: .leading) {
                        Capsule().fill(NudgeColor.gold)
                            .frame(width: proxy.size.width * min(1, Double(week) / Double(limit)))
                    }
            }
            .frame(height: 8)
        }
        .padding(14)
        .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.row))
        .overlay(RoundedRectangle(cornerRadius: NudgeRadius.row).strokeBorder(NudgeColor.line))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("This week, \(week) of \(limit) stars")
    }
}

/// What each kind is worth, the one place every value is listed (main spec F7, "Where stars show"): a quiet label,
/// then one row per kind, its icon and name, and the star with its number. No worked examples (Tim, 2026-12-15).
public struct StarValues: View {
    public struct Row: Sendable {
        let systemImage: String
        let title: String
        let stars: Int
        public init(systemImage: String, title: String, stars: Int) {
            self.systemImage = systemImage
            self.title = title
            self.stars = stars
        }
    }

    let label: String
    let rows: [Row]
    @Environment(\.dynamicTypeSize) private var textSize

    public init(_ label: String, rows: [Row]) {
        self.label = label
        self.rows = rows
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            Text(label).eyebrow(.section).foregroundStyle(NudgeColor.inkSoft).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    HStack(spacing: NudgeSpace.m) {
                        // No bigger than its column, or at large text it covers the word and leaves the card.
                        Image(systemName: row.systemImage).font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                            .frame(width: 22).accessibilityHidden(true)
                        Text(row.title).font(NudgeFont.text).foregroundStyle(NudgeColor.ink)
                        Spacer(minLength: NudgeSpace.s)
                        RainbowStar(size: 17, relativeTo: .subheadline)
                        Text("\(row.stars)").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                            .monospacedDigit()
                    }
                    .padding(.vertical, 10)
                    // On the streak and stars page the list fills the height the two sides share. At large text the
                    // streak's side is so much taller that the rows would drift apart.
                    .frame(maxHeight: textSize > .xLarge ? nil : .infinity)
                    .overlay(alignment: .top) {
                        if index > 0 { Rectangle().fill(NudgeColor.line).frame(height: 1) }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(row.title), \(row.stars) stars")
                }
            }
            .padding(.horizontal, 14)
            .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.row))
            .overlay(RoundedRectangle(cornerRadius: NudgeRadius.row).strokeBorder(NudgeColor.line))
        }
    }
}

/// The stars side's week in its states, for previews and the gallery: early on, near the limit and full. The page
/// itself is `StreakSheetStates(.stars)`.
struct StarsSheetStates: View {
    static let rows: [StarValues.Row] = [
        .init(systemImage: "message", title: "Text", stars: 10),
        .init(systemImage: "heart", title: "Think of them", stars: 20),
        .init(systemImage: "phone", title: "Call", stars: 40),
        .init(systemImage: "gamecontroller", title: "Play", stars: 40),
        .init(systemImage: "gift", title: "Give", stars: 40),
        .init(systemImage: "hand.raised", title: "Help", stars: 80),
        .init(systemImage: "cup.and.saucer", title: "Meet up", stars: 80),
    ]

    var body: some View {
        VStack(spacing: NudgeSpace.m) {
            StarsWeek(week: 120, limit: 800)
            StarsWeek(week: 770, limit: 800)
            StarsWeek(week: 800, limit: 800)
        }
    }
}

/// The stars side with the smaller stars (spec 008; board "Tap the stars"): 400 a week, what each kind is worth, and 10
/// more for a kept promise.
public struct StarsPageStates: View {
    public enum Part {
        case page, underTiles
        /// You've just added your first friend and earned nothing else: the 100 to start, and what they're for.
        case start, startUnderTiles
    }

    let part: Part

    public init(_ part: Part = .page) { self.part = part }

    private static let rows: [StarValues.Row] = [
        .init(systemImage: "message", title: "Text", stars: 10),
        .init(systemImage: "heart", title: "Think of them", stars: 10),
        .init(systemImage: "phone", title: "Call", stars: 20),
        .init(systemImage: "gamecontroller", title: "Play", stars: 20),
        .init(systemImage: "gift", title: "Give", stars: 40),
        .init(systemImage: "hand.raised", title: "Help", stars: 40),
        .init(systemImage: "cup.and.saucer", title: "Meet up", stars: 40),
    ]

    public var body: some View {
        switch part {
        case .page:
            StreakStarsPage(streak: 22, stars: 340, flame: .going, opensOn: .stars) {
                EmptyView()
            } starsSide: {
                starsSide
            }
        case .start:
            // The flame starts with your first catch-up, so there's none yet.
            StreakStarsPage(streak: 0, stars: 100, opensOn: .stars) {
                EmptyView()
            } starsSide: {
                starsSide
            }
        case .underTiles, .startUnderTiles:
            VStack(spacing: NudgeSpace.m) { starsSide }
        }
    }

    @ViewBuilder private var starsSide: some View {
        if part == .start || part == .startUnderTiles {
            StarsWeek(week: 0, limit: 400)
            RuleCard(
                "100 stars to start", words: "For adding your first friend.", systemImage: "person.badge.plus")
        } else {
            StarsWeek(week: 240, limit: 400)
        }
        StarValues("Stars for each", rows: Self.rows)
        RuleCard(
            promise: "Keep a promise: 10 more",
            words: "When you promised it on an earlier day. The biggest thing you do for a friend each day is what "
                + "counts.")
    }
}

#Preview("Stars page, 400 a week") { ScrollView { StarsPageStates().padding(NudgeSpace.l) }.nudgeSoftPage() }

#Preview("Stars page, 400 a week, dark") {
    ScrollView { StarsPageStates().padding(NudgeSpace.l) }.nudgeSoftPage().preferredColorScheme(.dark)
}

#Preview("Stars page, large text") {
    ScrollView { StarsPageStates().padding(NudgeSpace.l) }.nudgeSoftPage().dynamicTypeSize(.accessibility2)
}

#Preview("Stars page, just started") {
    ScrollView { StarsPageStates(.start).padding(NudgeSpace.l) }.nudgeSoftPage()
}

#Preview("Stars sheet parts") {
    ScrollView { StarsSheetStates().padding(NudgeSpace.l) }.background(NudgeColor.sky)
}

#Preview("Stars sheet parts, dark") {
    ScrollView { StarsSheetStates().padding(NudgeSpace.l) }.background(NudgeColor.sky).preferredColorScheme(.dark)
}
