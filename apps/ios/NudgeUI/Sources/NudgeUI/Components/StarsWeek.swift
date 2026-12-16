import SwiftUI

/// The stars sheet's week (frame `Sheet/stars`): "This week" and "770 of 800", over a quiet bar filling toward the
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
                        Image(systemName: row.systemImage).font(NudgeFont.label).foregroundStyle(NudgeColor.inkSoft)
                            .frame(width: 22).accessibilityHidden(true)
                        Text(row.title).font(NudgeFont.text).foregroundStyle(NudgeColor.ink)
                        Spacer(minLength: NudgeSpace.s)
                        RainbowStar(size: 14, relativeTo: .subheadline)
                        Text("\(row.stars)").font(NudgeFont.label).foregroundStyle(NudgeColor.ink).monospacedDigit()
                    }
                    .padding(.vertical, 10)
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

/// A sheet's big number with its art beside it: the streak sheet's flame and "41", the stars sheet's star and "410";
/// a quiet line under it when there's more to say ("days you showed up").
public struct SheetCount<Art: View>: View {
    let number: String
    let caption: String?
    let label: String
    let art: Art

    /// - Parameter label: what VoiceOver says ("41 days you showed up").
    public init(_ number: String, caption: String? = nil, label: String, @ViewBuilder art: () -> Art) {
        self.number = number
        self.caption = caption
        self.label = label
        self.art = art()
    }

    public var body: some View {
        VStack(spacing: NudgeSpace.xs) {
            HStack(spacing: NudgeSpace.m) {
                art
                Text(number).font(NudgeFont.display(52, relativeTo: .largeTitle)).foregroundStyle(NudgeColor.ink)
                    .contentTransition(.numericText())
            }
            if let caption { Text(caption).font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft) }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

/// The stars sheet's parts in their states, for previews and the gallery: early in the week, near the limit and full;
/// then the values.
struct StarsSheetStates: View {
    var body: some View {
        VStack(spacing: NudgeSpace.m) {
            SheetCount("410", label: "410 stars") { RainbowStar(size: 30, relativeTo: .largeTitle) }
            StarsWeek(week: 120, limit: 800)
            StarsWeek(week: 770, limit: 800)
            StarsWeek(week: 800, limit: 800)
            StarValues(
                "Stars for each",
                rows: [
                    .init(systemImage: "message", title: "Text", stars: 10),
                    .init(systemImage: "heart", title: "Think of them", stars: 20),
                    .init(systemImage: "phone", title: "Call", stars: 40),
                    .init(systemImage: "gamecontroller", title: "Play", stars: 40),
                    .init(systemImage: "gift", title: "Give", stars: 40),
                    .init(systemImage: "hand.raised", title: "Help", stars: 80),
                    .init(systemImage: "cup.and.saucer", title: "Meet up", stars: 80),
                    .init(systemImage: "person", title: "A promise to yourself", stars: 10),
                ])
        }
    }
}

#Preview("Stars sheet parts") {
    ScrollView { StarsSheetStates().padding(NudgeSpace.l) }.background(NudgeColor.sky)
}

#Preview("Stars sheet parts, dark") {
    ScrollView { StarsSheetStates().padding(NudgeSpace.l) }.background(NudgeColor.sky).preferredColorScheme(.dark)
}
