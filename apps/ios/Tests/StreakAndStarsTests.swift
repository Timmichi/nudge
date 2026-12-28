import NudgeUI
import SwiftUI
import Testing
import UIKit

@testable import Nudge
@testable import NudgeUI

/// The streak and stars page (Tim, 2026-12-23; `specs/008-stars-streak`, items 6 and 7): Today's pill, which opens it,
/// two tiles, and what's behind the picked one under them. All are read and pressed as VoiceOver does it.
@MainActor struct StreakAndStarsTests {
    // Main spec, "Today": "stars of 10,000 or more show as '12.4k'". Break: a rounded-up number ("1000k" at 999,999),
    // or thousands from 1,000 on.
    @Test(arguments: [
        (999, "999"), (1000, "1000"), (9999, "9999"), (10_000, "10k"), (12_400, "12.4k"), (999_999, "999.9k"),
    ])
    func fromTenThousandTheStarsAreInThousands(stars: Int, shown: String) {
        #expect(StarCount.shown(stars) == shown)
    }

    // Break: with no streak the pill opening nothing, as before; or an empty Today saying 0 stars to someone whose last
    // friend is gone.
    @Test(arguments: [(false, 0, "12400 stars"), (true, 0, "12400 stars"), (true, 41, "41 day flame, 12400 stars")])
    func thePillOpensThePage(hasFriends: Bool, streak: Int, says: String) async throws {
        let store = TodayStore(api: api(Self.today(hasFriends: hasFriends, streak: streak)))
        await store.load()
        let screen = TodayScreen(
            store: store, photos: ContactPhotos(), refresh: 0, flameScreens: FlameScreens(account: "ana"))
        try await VoiceOver.onScreen(screen) { view in
            let pill = try await VoiceOver.find(says, in: view)
            #expect(pill.accessibilityHint == "Opens your streak and stars")
            #expect(pill.accessibilityActivate())
        }
        // One button to VoiceOver, so it opens on the flame, or on the stars while there's no flame.
        guard case .streak(streak == 0 ? .stars : .streak) = store.sheet else {
            Issue.record("The pill should open the page, not \(String(describing: store.sheet))")
            return
        }
    }

    // specs/004-today, "The API". Break: the 100 promised to someone who already had them and then deleted their last
    // friend, or not mentioned to someone new.
    @Test(arguments: [(0, " Your first friend gives you 100 stars."), (100, "")])
    func theEmptyTodayPromisesThe100OnlyBeforeYouHaveThem(stars: Int, promise: String) async throws {
        let store = TodayStore(api: api(Self.today(hasFriends: false, streak: 0, stars: stars)))
        await store.load()
        let screen = TodayScreen(
            store: store, photos: ContactPhotos(), refresh: 0, flameScreens: FlameScreens(account: "ana"))
        try await VoiceOver.onScreen(screen) { view in
            _ = try await VoiceOver.find(
                "Add a friend and Nudge tells you when it's time to catch up.\(promise)", in: view)
        }
    }

    // Break: a tap that leaves the old side there, VoiceOver reading the side nobody sees, or not saying which tile is
    // picked.
    @Test func aTapOnATileSwapsWhatsUnderThem() async throws {
        try await VoiceOver.onScreen(page(streakSide: 100, starsSide: 100)) { view in
            let stars = try await VoiceOver.find("12400 stars", in: view)
            let streak = try await VoiceOver.find("41 day flame", in: view)
            #expect(streak.accessibilityTraits.isSuperset(of: [.button, .selected]))
            #expect(stars.accessibilityTraits.contains(.button) && !stars.accessibilityTraits.contains(.selected))
            #expect(VoiceOver.read(in: view) == ["41 day flame", "12400 stars", "Streak side"])
            #expect(stars.accessibilityActivate())
            _ = try await VoiceOver.find("Stars side", in: view)
            #expect(VoiceOver.read(in: view) == ["41 day flame", "12400 stars", "Stars side"])
            #expect(try await VoiceOver.find("12400 stars", in: view).accessibilityTraits.contains(.selected))
        }
    }

    // Break: a page as tall as the side that shows, so a tap on a tile makes the sheet jump.
    @Test(arguments: [(100.0, 300.0), (300.0, 100.0)])
    func thePageIsAsTallAsItsTallerSide(streakSide: Double, starsSide: Double) {
        let height = { (side: StreakStarsSide, streakSide: Double, starsSide: Double) in
            UIHostingController(rootView: page(opensOn: side, streakSide: streakSide, starsSide: starsSide))
                .sizeThatFits(in: CGSize(width: 354, height: 10_000)).height
        }
        let tall = height(.streak, 300, 300)
        #expect(height(.streak, streakSide, starsSide) == tall)
        #expect(height(.stars, streakSide, starsSide) == tall)
    }

    // Break: a missed day's open card spreading the stars' rows to fill the taller page, or the page jumping as its
    // sides swap.
    @Test func anOpenDaysCardLeavesTheStarsRowsAsTheyAre() async throws {
        let closed = try await heights(missed: 0, opensOn: .stars)
        for missed in [1, 3] {
            let open = try await heights(missed: missed, opensOn: .stars)
            #expect(abs(open.rows - closed.rows) < 0.5, "\(missed) missed: \(open.rows), not \(closed.rows)")
            #expect(open.page > closed.page + 50)
            #expect(try await abs(heights(missed: missed, opensOn: .streak).page - open.page) < 0.5)
        }
    }

    // Break: at large text the stars' rows fill the streak side's height too, far apart from each other.
    @Test func atLargeTextTheStarsRowsKeepTheirOwnHeight() {
        let height = { (size: DynamicTypeSize) in
            let list = StarValues("Stars for each", rows: StarsSheetStates.rows).dynamicTypeSize(size)
            return UIHostingController(rootView: list).sizeThatFits(in: CGSize(width: 354, height: 2000)).height
        }
        // Rounded: each row ends on a whole pixel, and together they come to 2000.33.
        #expect(height(.large).rounded() == 2000)
        #expect(height(.xxxLarge) < 600)
    }

    // Break: at the largest text the stars' icons outgrow their column, over the words and out past the card's edge.
    @Test func atTheLargestTextTheIconsStayOnTheCard() throws {
        let list = StarValues("Stars for each", rows: StarsSheetStates.rows).frame(width: 354).padding(.leading, 20)
        let image = try #require(ImageRenderer(content: list.dynamicTypeSize(.accessibility5)).cgImage)
        let (width, height) = (19, image.height)
        var besideTheCard = [UInt8](repeating: 0, count: width * height)
        try besideTheCard.withUnsafeMutableBytes { bytes in
            let context = try #require(
                CGContext(
                    data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: height))
        }
        #expect(besideTheCard.allSatisfy { $0 == 0 })
    }

    // Break: the page opening on the stars, or a side with the other's numbers.
    @Test func thePageOpensOnTheStreakWithTheStarsBehindTheirTile() async throws {
        try await VoiceOver.onScreen(sheet(Self.streakAndStars)) { view in
            #expect(try await VoiceOver.find("41 day flame", in: view).accessibilityTraits.contains(.selected))
            #expect(VoiceOver.read(in: view).contains("Longest flame, 41 days"))
            #expect(try await VoiceOver.find("12400 stars", in: view).accessibilityActivate())
            _ = try await VoiceOver.find("This week, 320 of 400 stars", in: view)
            let read = VoiceOver.read(in: view)
            #expect(read.contains("Meet up, 40 stars") && !read.contains("Longest flame, 41 days"))
        }
    }

    // Break: a tap on the pill's star opening the flame's side.
    @Test func thePageOpensOnTheStarsWhenTheStarWasTapped() async throws {
        try await VoiceOver.onScreen(sheet(Self.streakAndStars, opensOn: .stars)) { view in
            _ = try await VoiceOver.find("This week, 320 of 400 stars", in: view)
            #expect(try await VoiceOver.find("12400 stars", in: view).accessibilityTraits.contains(.selected))
            #expect(!VoiceOver.read(in: view).contains("Longest flame, 41 days"))
        }
    }

    // Spec 008, "Stars": the 100 to start count toward no week, and the page explains them until you earn anything else.
    // Break: the card staying once you've earned something (this week, or in one that's over), or showing before there's
    // a friend.
    @Test(arguments: [(100, 0, true), (110, 0, false), (110, 10, false), (100, 10, false), (0, 0, false)])
    func theStartIsExplainedUntilYouEarnMore(total: Int, week: Int, explained: Bool) {
        #expect(StarsRead.onlyTheStart(total: total, week: week) == explained)
    }

    // Break: the rule right and the page not asking it, or passing it the wrong numbers.
    @Test(arguments: [(100, 0, true), (110, 0, false)])
    func thePageSaysWhatTheFirst100AreFor(total: Int, week: Int, explained: Bool) async throws {
        let json = Self.streakAndStars.replacing(
            #""total":12400,"week":320"#, with: #""total":\#(total),"week":\#(week)"#)
        try await VoiceOver.onScreen(sheet(json, opensOn: .stars)) { view in
            _ = try await VoiceOver.find("This week, \(week) of 400 stars", in: view)
            let card = "100 stars to start, For adding your first friend."
            #expect(VoiceOver.read(in: view).contains(card) == explained)
        }
    }

    // Tim, 2026-12-26: "day flame", never "day streak". A new account's flame is "none" until the first catch-up,
    // which Today passes to the page as no flame.
    // Break: the tile saying "day streak" to someone with no flame yet.
    @Test func withNoFlameYetItsStillADayFlame() async throws {
        let store = TodayStore(api: api(Self.today(hasFriends: true, streak: 0, flame: "none")))
        await store.load()
        let board = try #require(store.board)
        #expect(board.streak == 0 && board.flame == nil)
        let json = Self.streakAndStars.replacing(#""days":41"#, with: #""days":0"#)
        try await VoiceOver.onScreen(sheet(json)) { view in
            _ = try await VoiceOver.find("0 day flame", in: view)
        }
    }

    // Break: the menu's flame still a "day streak" when Today comes without a flame.
    @Test func theMenusFlameIsADayFlameToo() async throws {
        try await VoiceOver.onScreen(FlameChip(streak: 41)) { view in
            #expect(VoiceOver.read(in: view) == ["41 day flame"])
        }
    }

    // Break: a page with a 0 for the stars when only the streak could be read.
    @Test func whenHalfOfItCantBeReadThePageSaysSo() async throws {
        let streakOnly = #"{"days":41,"best":41,"daysShowedUp":212,"nextMilestone":50,"month":[]}"#
        try await VoiceOver.onScreen(sheet(streakOnly)) { view in
            _ = try await VoiceOver.find("Couldn’t load your flame and stars. Close this and try again.", in: view)
        }
    }

    // Today is ringed in the month whatever its mark, and the flame's days mark today at once (spec 008, "The flame").
    // Break: VoiceOver saying "today" only on a day with no mark, so nothing tells it apart from the days before.
    @Test func voiceOverSaysWhichDayIsToday() async throws {
        let results: [StreakDay.Result] = [.grew, .paused, .out, .showedUp, .quiet, .missed, .notSettled]
        let days = results.enumerated().map { StreakDay(id: "\($0)", number: $0 + 20, result: $1, isToday: true) }
        let before = StreakDay(id: "before", number: 19, result: .grew)
        let month = StreakMonth(name: "December", weekdays: ["T"], leading: 0, days: [before] + days)
        try await VoiceOver.onScreen(month) { view in
            _ = try await VoiceOver.find("19, flame grew", in: view)
            let read = VoiceOver.read(in: view)
            for said in [
                "20, flame grew, today", "21, flame paused, today", "22, flame out, today", "23, showed up, today",
                "24, quiet day, today", "25, missed, today", "26, today",
            ] {
                #expect(read.contains(said), "\(said) is missing from \(read)")
            }
        }
    }

    /// GET /v1/streak and GET /v1/stars in one answer, since the page asks for both at once.
    static let streakAndStars =
        #"{"days":41,"best":41,"daysShowedUp":212,"nextMilestone":50,"month":[],"total":12400,"week":320,"#
        + #""weekLimit":400,"values":{"text":10,"call":20,"think_of_them":10,"play":20,"give":40,"help":40,"#
        + #""meet_up":40},"yourself":10}"#

    private func sheet(_ json: String, opensOn side: StreakStarsSide = .streak) -> some View {
        let api = api(json)
        return TodaySheetView(
            sheet: .streak(side), store: TodayStore(api: api), photos: ContactPhotos(), friends: FriendsStore(api: api))
    }

    private func api(_ json: String) -> Client {
        APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: StubTransport(json: json),
            accessToken: { realToken })
    }

    /// How tall the stars' rows and the whole page are, with this many things missed on the day whose card is open.
    private func heights(missed: Int, opensOn side: StreakStarsSide) async throws -> (rows: CGFloat, page: CGFloat) {
        var (rows, page) = (CGFloat(0), CGFloat(0))
        let left = (0..<missed).map { StreakDay.Left("Call Mom \($0)", "You didn’t answer it.") }
        let day = StreakDay(id: "17", number: 17, result: .missed, date: "Tue, Nov 17", left: left)
        let screen = StreakStarsPage(streak: 41, stars: 12_400, opensOn: side) {
            StreakMonth(name: "November", missed: nil, weekdays: ["T"], leading: 0, days: [day], showing: "17")
            Color.clear.frame(height: 400)
        } starsSide: {
            StarValues("Stars for each", rows: StarsSheetStates.rows)
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.height
                } action: {
                    rows = $0
                }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.height
        } action: {
            page = $0
        }
        try await VoiceOver.onScreen(screen) { _ in try await Task.sleep(for: .milliseconds(300)) }
        return (rows, page)
    }

    private func page(opensOn: StreakStarsSide = .streak, streakSide: Double, starsSide: Double) -> some View {
        StreakStarsPage(streak: 41, stars: 12_400, opensOn: opensOn) {
            Text("Streak side").frame(height: streakSide)
        } starsSide: {
            Text("Stars side").frame(height: starsSide)
        }
    }

    // Your only friend was late and you deleted them, so the flame went out. Break: the empty Today's pill without the
    // flame the menu shows, or opening on the stars.
    @Test func anEmptyTodayStillShowsTheFlameThatWentOut() async throws {
        let store = TodayStore(api: api(Self.today(hasFriends: false, streak: 0, flame: "out")))
        await store.load()
        let screen = TodayScreen(
            store: store, photos: ContactPhotos(), refresh: 0, flameScreens: FlameScreens(account: "ana"))
        try await VoiceOver.onScreen(screen) { view in
            let pill = try await VoiceOver.find("Your flame is out, 12400 stars", in: view)
            #expect(pill.accessibilityActivate())
        }
        guard case .streak(.streak) = store.sheet else {
            Issue.record("The pill should open the flame, not \(String(describing: store.sheet))")
            return
        }
    }

    private static func today(hasFriends: Bool, streak: Int, flame: String? = nil, stars: Int = 12_400) -> String {
        let flame = flame.map { #""flame":"\#($0)","late":[],"# } ?? ""
        return
            #"{"hasFriends":\#(hasFriends),"rerollsPaused":false,"days":[{"date":"2026-12-08","name":"Tue","#
            + #""bubbles":[],"friends":[],"done":0,"total":0}],"stars":{"total":\#(stars),"week":0},"#
            + #""streak":{\#(flame)"days":\#(streak),"state":"going","monthRing":false,"wentUp":null,"lost":null},"#
            + #""toSettle":null}"#
    }
}
