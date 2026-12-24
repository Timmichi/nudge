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
    @Test(arguments: [(false, 0, "12400 stars"), (true, 0, "12400 stars"), (true, 41, "41 day streak, 12400 stars")])
    func thePillOpensThePage(hasFriends: Bool, streak: Int, says: String) async throws {
        let store = TodayStore(api: api(Self.today(hasFriends: hasFriends, streak: streak)))
        await store.load()
        try await onScreen(TodayScreen(store: store, photos: ContactPhotos(), refresh: 0, pips: { _ in nil })) { view in
            let pill = try await find(says, in: view)
            #expect(pill.accessibilityHint == "Opens your streak and stars")
            #expect(pill.accessibilityActivate())
        }
        guard case .streak = store.sheet else {
            Issue.record("The pill should open the page, not \(String(describing: store.sheet))")
            return
        }
    }

    // Break: a tap that leaves the old side there, VoiceOver reading the side nobody sees, or not saying which tile is
    // picked.
    @Test func aTapOnATileSwapsWhatsUnderThem() async throws {
        try await onScreen(page(streakSide: 100, starsSide: 100)) { view in
            let stars = try await find("12400 stars", in: view)
            let streak = try await find("41 day streak", in: view)
            #expect(streak.accessibilityTraits.isSuperset(of: [.button, .selected]))
            #expect(stars.accessibilityTraits.contains(.button) && !stars.accessibilityTraits.contains(.selected))
            #expect(read(in: view) == ["41 day streak", "12400 stars", "Streak side"])
            #expect(stars.accessibilityActivate())
            _ = try await find("Stars side", in: view)
            #expect(read(in: view) == ["41 day streak", "12400 stars", "Stars side"])
            #expect(try await find("12400 stars", in: view).accessibilityTraits.contains(.selected))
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
        try await onScreen(sheet(Self.streakAndStars)) { view in
            #expect(try await find("41 day streak", in: view).accessibilityTraits.contains(.selected))
            #expect(read(in: view).contains("In all, 212 days"))
            #expect(try await find("12400 stars", in: view).accessibilityActivate())
            _ = try await find("This week, 320 of 800 stars", in: view)
            #expect(read(in: view).contains("Meet up, 80 stars") && !read(in: view).contains("In all, 212 days"))
        }
    }

    // Break: a page with a 0 for the stars when only the streak could be read.
    @Test func whenHalfOfItCantBeReadThePageSaysSo() async throws {
        let streakOnly = #"{"days":41,"best":41,"daysShowedUp":212,"nextMilestone":50,"month":[]}"#
        try await onScreen(sheet(streakOnly)) { view in
            _ = try await find("Couldn’t load your streak and stars. Close this and try again.", in: view)
        }
    }

    /// GET /v1/streak and GET /v1/stars in one answer, since the page asks for both at once.
    static let streakAndStars =
        #"{"days":41,"best":41,"daysShowedUp":212,"nextMilestone":50,"month":[],"total":12400,"week":320,"#
        + #""weekLimit":800,"values":{"text":10,"call":40,"think_of_them":20,"play":40,"give":40,"help":80,"#
        + #""meet_up":80},"yourself":10}"#

    private func sheet(_ json: String) -> some View {
        let api = api(json)
        return TodaySheetView(
            sheet: .streak, store: TodayStore(api: api), photos: ContactPhotos(), friends: FriendsStore(api: api))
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
        try await onScreen(screen) { _ in try await Task.sleep(for: .milliseconds(300)) }
        return (rows, page)
    }

    private func page(opensOn: StreakStarsSide = .streak, streakSide: Double, starsSide: Double) -> some View {
        StreakStarsPage(streak: 41, stars: 12_400, opensOn: opensOn) {
            Text("Streak side").frame(height: streakSide)
        } starsSide: {
            Text("Stars side").frame(height: starsSide)
        }
    }

    /// Shows `screen` in the test host's own scene, read by VoiceOver, while `check` runs.
    private func onScreen(_ screen: some View, _ check: (UIView) async throws -> Void) async throws {
        try Self.readScreens(true)
        defer { try? Self.readScreens(false) }
        let host = UIHostingController(rootView: screen)
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await check(host.view)
    }

    /// Waits for what VoiceOver reads as `label`.
    private func find(_ label: String, in view: UIView) async throws -> NSObject {
        var found: NSObject?
        for _ in 0..<50 where found == nil {
            found = Self.elements(in: view).first { $0.accessibilityLabel == label }
            if found == nil { try await Task.sleep(for: .milliseconds(100)) }
        }
        return try #require(found, "VoiceOver should read \(label)")
    }

    /// Everything VoiceOver reads in `view`, in order.
    private func read(in view: UIView) -> [String] { Self.elements(in: view).compactMap(\.accessibilityLabel) }

    /// SwiftUI describes a screen to VoiceOver only while something reads it. This is the switch UI tests turn on; iOS
    /// has no public one.
    private static func readScreens(_ on: Bool) throws {
        let library = try #require(dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW))
        let turn = try #require(dlsym(library, "_AXSSetAutomationEnabled"))
        unsafeBitCast(turn, to: (@convention(c) (Int32) -> Void).self)(on ? 1 : 0)
    }

    /// Everything VoiceOver can stop on inside `object`.
    private static func elements(in object: NSObject) -> [NSObject] {
        if object.isAccessibilityElement { return [object] }
        let inside = (object.accessibilityElements as? [NSObject]) ?? []
        return (inside.isEmpty ? (object as? UIView)?.subviews ?? [] : inside).flatMap(elements)
    }

    private static func today(hasFriends: Bool, streak: Int) -> String {
        #"{"hasFriends":\#(hasFriends),"rerollsPaused":false,"days":[{"date":"2026-12-08","name":"Tue","#
            + #""bubbles":[],"friends":[],"done":0,"total":0}],"stars":{"total":12400,"week":0},"#
            + #""streak":{"days":\#(streak),"state":"going","monthRing":false,"wentUp":null,"lost":null},"#
            + #""toSettle":null}"#
    }
}
