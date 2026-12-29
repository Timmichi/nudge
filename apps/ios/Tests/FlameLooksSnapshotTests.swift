import NudgeUI
import SwiftUI
import Testing

/// The parts drawn for due days, the paused flame and the smaller stars (spec 008; board "Flame rules, every step").
extension NudgeUISnapshotTests {
    /// Break: a tag losing its colour or words, the pips back beside it, a late line turning red, or a long name pushing
    /// its tag off the row.
    @Test(arguments: [ColorScheme.light, .dark])
    func friendTag(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(FriendTagStates(), named: "friend-tag-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: a tag still beside the name where there's no room, or "On a break" cut short.
    @Test func friendTagLargeText() async throws {
        try await assertSnapshot(
            FriendTagStates(.two), named: "friend-tag-large-text", .light, typeSize: .accessibility2)
    }

    /// Break: the maroon line gone, a stamp back on a nudge, the alien missing beside what Nudge says or drawn beside your
    /// own words, "optional" gone, or lines that don't share one left edge.
    @Test(arguments: [ColorScheme.light, .dark])
    func todayBubbles(_ scheme: ColorScheme) async throws {
        let mode = scheme == .dark ? "dark" : "light"
        try await assertSnapshot(TodayBubbleStates(), named: "today-bubbles-\(mode)", scheme)
        try await assertSnapshot(TodayBubbleStates(.late), named: "today-bubbles-late-\(mode)", scheme)
        try await assertSnapshot(TodayBubbleStates(.long), named: "today-bubbles-long-\(mode)", scheme)
        try await assertSnapshot(TodayBubbleStates(.longOptional), named: "today-bubbles-long-optional-\(mode)", scheme)
    }

    /// Break: the picture of the glass that Today's bubbles wear stops looking like the glass itself (its rim, its
    /// shadow or its size). The same approved pictures, drawn that way.
    @Test(arguments: [ColorScheme.light, .dark])
    func todayBubblesWearingAPicture(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            TodayBubbleStates().environment(\.nudgeGlassAsPicture, true),
            named: "today-bubbles-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: words touching the glass or cut short at the largest size the bubbles grow to.
    @Test func todayBubblesLargeText() async throws {
        try await assertSnapshot(
            TodayBubbleStates(.long), named: "today-bubbles-large-text", .light, typeSize: .xLarge)
        try await assertSnapshot(
            TodayBubbleStates(.longOptional), named: "today-bubbles-large-text-optional", .light, typeSize: .xLarge)
    }

    /// Break: "Congratulate" split across two lines, or a word too long for any bubble split without a hyphen.
    @Test(arguments: [DynamicTypeSize.large, .xLarge])
    func todayBubblesLongWords(_ size: DynamicTypeSize) async throws {
        try await assertSnapshot(
            TodayBubbleStates(.longWords), named: "today-bubbles-long-words\(size == .xLarge ? "-large-text" : "")",
            .light,
            typeSize: size)
    }

    /// Break: a paused flame grey or as bright as a healthy one, day 2 looking like day 1, its number gone, or no grey flame
    /// and 0 once it's out. The glass isn't drawn here (the system's), so only the flames, the stars and the numbers are.
    @Test(arguments: [ColorScheme.light, .dark])
    func flamePills(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            FlameStates(.pills), named: "flame-pills-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: the drawer's flame bright while Today's is low, or gone once the flame is out.
    @Test(arguments: [ColorScheme.light, .dark])
    func flameInTheDrawer(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            FlameStates(.menu), named: "flame-drawer-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: "days, paused" gone, the pause marks missing or their ring, dates on days it grew, or nobody named.
    @Test(arguments: [ColorScheme.light, .dark])
    func flamePaused(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            FlameStates(.paused), named: "flame-paused-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: the flame on its last day no lower or paler than on the first late one.
    @Test(arguments: [ColorScheme.light, .dark])
    func flameLastDay(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            FlameStates(.lastDay), named: "flame-last-day-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// The flame's full screens, each drawn small to keep its picture under 200 KB; the same in dark mode. Break: words over
    /// the buttons with several names, the low flame missing, or the halo not lit once it's saved.
    @Test(arguments: ["going-out", "going-out-long", "saved", "out"])
    func flameScreen(_ name: String) async throws {
        let screens: [String: FlameScreen] = [
            "going-out": .goingOutSample, "going-out-long": .longSample, "saved": .savedSample, "out": .outSample,
        ]
        let small = 0.4
        try await assertSnapshot(
            try #require(screens[name]).frame(width: 402, height: 874).scaleEffect(small)
                .frame(width: 402 * small, height: 874 * small), named: "flame-screen-\(name)", .light)
    }

    /// Break: words over the buttons on a small phone, or, with the longest name there can be, the title over the flame and
    /// the button's words touching its edge.
    @Test(arguments: ["small-phone", "small-phone-long-name"])
    func flameScreenSmallPhone(_ name: String) async throws {
        let small = 0.4
        let longest = "Maximiliana-Alexandrina Konstantinopolitana Featherstonehaug"
        let screen =
            name == "small-phone"
            ? FlameScreen.longSample
            : FlameScreen(
                .goingOut(days: 1_204), line: "Catch up with \(longest) today and it stays at 1,204.",
                button: "Catch up with \(longest)", arrived: true)
        try await assertSnapshot(
            screen.frame(width: 375, height: 667).scaleEffect(small)
                .frame(width: 375 * small, height: 667 * small), named: "flame-screen-\(name)", .light,
            typeSize: .accessibility2)
    }

    /// Break: a day it was out losing its ×, or the 0 back in place of "Out".
    @Test(arguments: [ColorScheme.light, .dark])
    func flameOut(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            FlameStates(.out), named: "flame-out-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: two names or a long one cut short, in the words or on the button.
    @Test func flameOutWithMoreToSay() async throws {
        try await assertSnapshot(FlameStates(.outForTwo), named: "flame-out-for-two", .light)
        try await assertSnapshot(FlameStates(.outLongName), named: "flame-out-long-name", .light)
        try await assertSnapshot(
            FlameStates(.out), named: "flame-out-large-text", .light, typeSize: .accessibility2)
    }

    /// Break: an empty button left behind when there's nobody to catch up with.
    @Test func flameOutNobodyLate() async throws {
        try await assertSnapshot(FlameStates(.outNobodyLate), named: "flame-out-nobody-late", .light)
    }

    /// Break: the month's name and its key running into each other, or a tile's words cut.
    @Test func flamePausedLargeText() async throws {
        try await assertSnapshot(
            FlameStates(.paused), named: "flame-paused-large-text", .light, typeSize: .accessibility2)
    }

    /// Break: a kind missing or worth its old stars, the bar measured against 800, or the promise's 10 more gone.
    @Test(arguments: [ColorScheme.light, .dark])
    func starsPage(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(StarsPageStates(), named: "stars-page-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: a kind's name running into its stars, or the promise's words cut.
    @Test func starsPageLargeText() async throws {
        try await assertSnapshot(
            StarsPageStates(.underTiles), named: "stars-page-large-text", .light, typeSize: .accessibility2)
    }

    /// Break: the 100 to start with no word of what they're for, or the card anywhere but under "This week".
    @Test(arguments: [ColorScheme.light, .dark])
    func starsToStart(_ scheme: ColorScheme) async throws {
        try await assertSnapshot(
            StarsPageStates(.start), named: "stars-to-start-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Break: the card's words cut short.
    @Test func starsToStartLargeText() async throws {
        try await assertSnapshot(
            StarsPageStates(.startUnderTiles), named: "stars-to-start-large-text", .light, typeSize: .accessibility2)
    }
}
