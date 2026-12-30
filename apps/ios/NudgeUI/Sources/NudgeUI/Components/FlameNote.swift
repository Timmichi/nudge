import SwiftUI

/// What something does to your flame, beside a small flame, before you save it (spec 008): what it costs beside a grey
/// one ("This puts out your 22-day flame, and Mom shows Drifting."), or what it brings back beside a lit one ("That's
/// on time. Your flame goes to 23.").
public struct FlameNote: View {
    let words: String
    let days: Int?
    @Environment(\.colorScheme) private var scheme

    /// - Parameter days: the flame's days once it's saved, for its colour; nil when it costs you the flame.
    public init(_ words: String, days: Int? = nil) {
        self.words = words
        self.days = days
    }

    private var tint: Color { days == nil ? NudgeColor.maroon.opacity(0.1) : NudgeColor.gold.opacity(0.18) }

    public var body: some View {
        HStack(spacing: NudgeSpace.m) {
            StreakFlame(days: days ?? 0, size: 22, grey: days == nil)
            Text(words).font(NudgeFont.body(15, .semibold, relativeTo: .body)).foregroundStyle(NudgeColor.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(
            scheme == .dark ? NudgeColor.field : tint, in: RoundedRectangle(cornerRadius: NudgeRadius.field)
        )
        .accessibilityElement(children: .combine)
    }
}

/// Over Today's + Promise, + Reminder and + Note on the last day before a late friend puts the flame out (board "The
/// last day"): that it's the last day, and what is enough.
public struct LastDayCard: View {
    let title: String
    let words: String

    public init(_ title: String, words: String) {
        self.title = title
        self.words = words
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(NudgeFont.body(15, .bold, relativeTo: .body)).foregroundStyle(NudgeColor.ink)
            Text(words).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, NudgeSpace.l).padding(.vertical, NudgeSpace.m)
        .nudgeCard(radius: NudgeRadius.row)
        .accessibilityElement(children: .combine)
    }
}

/// The last day's card and both notes, for the gallery and the pictures, with a long name in each.
public struct FlameNoteStates: View {
    public init() {}

    public var body: some View {
        VStack(spacing: NudgeSpace.m) {
            LastDayCard("Today is the last day to save your flame.", words: "Anything you do for Leo counts.")
            LastDayCard(
                "Today is the last day to save your flame.",
                words: "Do something for Christopher-James and Maximiliana-Alexandrina. Anything counts.")
            FlameNote("That’s on time. Your flame goes to 23.", days: 23)
            FlameNote("That’s on time. Your flame goes to 365.", days: 365)
            FlameNote("This puts out your 22-day flame, and Christopher-James shows Drifting.")
        }
    }
}

#Preview("Flame notes") { FlameNoteStates().padding().nudgeSky() }
#Preview("Flame notes, dark") { FlameNoteStates().padding().nudgeSky().preferredColorScheme(.dark) }
