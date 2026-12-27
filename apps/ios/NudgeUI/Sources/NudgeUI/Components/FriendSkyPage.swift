import SwiftUI

/// A friend's page (spec 003, "A friend's page"): their face in a big glass circle under a sky, their name large behind
/// it, and a sheet of everything about them. Swiping up brings the sheet over the sky and the name between the two
/// buttons; with the sheet at the top, their small photo joins it there. Let go halfway, it settles on the nearer end.
///
/// The sky's words keep their size at larger text sizes; the sheet's grow.
public struct FriendSkyPage<More: View, Sheet: View>: View {
    let friend: SkyFriend
    let back: () -> Void
    let more: More
    let sheet: Sheet
    @State private var scroll = SkyScroll()

    /// - Parameters:
    ///   - first: what you call them, large in the sky ("Leo").
    ///   - last: the rest of their name, small under the circle; nil when there's none.
    ///   - initialsName: first and last name, for the initials when there's no photo.
    ///   - photo: their contact photo, or nil for their initials.
    ///   - more: the ⋯ button at the top right.
    ///   - sheet: everything on the sheet, top to bottom.
    public init(
        first: String, last: String?, initialsName: String, photo: Image?, back: @escaping () -> Void,
        @ViewBuilder more: () -> More, @ViewBuilder sheet: () -> Sheet
    ) {
        friend = SkyFriend(first: first, last: last, initialsName: initialsName, photo: photo)
        self.back = back
        self.more = more()
        self.sheet = sheet()
    }

    public var body: some View {
        GeometryReader { outer in
            let top = outer.safeAreaInsets.top
            ZStack(alignment: .top) {
                SkyBehind(friend: friend, scroll: scroll, top: top)
                ScrollView {
                    FriendSheetSurface { sheet }
                        // Long enough to go all the way up to the small face and name, even with little on it.
                        .frame(minHeight: outer.size.height - (SkySpot.open - SkySpot.done), alignment: .top)
                        .padding(.top, top + SkySpot.open)
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(SkySettle())
                .onScrollGeometryChange(for: CGFloat.self) {
                    // Past the bar nothing in the sky changes any more.
                    min(max($0.contentOffset.y + $0.contentInsets.top, 0), SkySpot.done)
                } action: { _, now in
                    scroll.y = now
                }
                SkyBar(friend: friend, scroll: scroll, top: top, back: back, more: more)
            }
            .ignoresSafeArea(edges: .top)
        }
        .background(NudgeColor.softPage)
    }
}

/// Who the page is about.
struct SkyFriend {
    let first: String
    let last: String?
    let initialsName: String
    let photo: Image?
}

/// How far the page is scrolled. Only the sky and the bar read it, so the sheet isn't drawn again as it moves.
@MainActor @Observable final class SkyScroll {
    var y: CGFloat
    init(_ y: CGFloat = 0) { self.y = y }

    /// 0 with the sheet down, 1 once the name is between the buttons.
    var rise: CGFloat { min(y / SkySpot.travel, 1) }
    /// 0 until the sheet reaches the buttons, 1 once it's under them.
    var under: CGFloat { min(max((y - (SkySpot.done - 50)) / 50, 0), 1) }
}

/// Where things sit, in points under the clock's safe area (the approved mock-up, on a 402 by 874 screen).
enum SkySpot {
    /// The sheet's top edge, down and up.
    static let open: CGFloat = 358
    static let up: CGFloat = 258
    static let travel = open - up
    /// How far the picture is lifted, so its clouds show over the sheet's edge.
    static let sky: CGFloat = -64
    /// How far the page scrolls until the sheet is under the buttons and nothing else changes.
    static let done = open - 38
    /// How far from the top of the screen a part scrolled to stops: under the clock and the buttons.
    static let stop: CGFloat = 128
    /// The circle: its size, and its top with the sheet down and up.
    static let circle: CGFloat = 150
    static let circleTop: (CGFloat, CGFloat) = (148, 74)
    /// The big name's top, and the middle of the small one, level with the buttons.
    static let nameTop: CGFloat = 62
    static let barMiddle: CGFloat = 24
    /// How wide the name may be, large and small.
    static let nameWide: CGFloat = 236
    static let nameNarrow: CGFloat = 190
    static let drawn: CGFloat = 100
    static let largest: CGFloat = 0.92
    static let smallest: CGFloat = 0.21
    static let face: CGFloat = 36
}

extension View {
    /// A part of the sheet that `ScrollViewReader` can scroll to with `anchor: .top`: it stops under the two buttons,
    /// not behind them.
    public func friendPageStop(_ id: some Hashable) -> some View {
        background { Color.clear.id(id).padding(.top, -SkySpot.stop) }
    }
}

/// The sheet stops at one end of its rise, never in between.
struct SkySettle: ScrollTargetBehavior {
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        target.rect.origin.y = Self.settled(target.rect.minY)
    }

    static func settled(_ y: CGFloat) -> CGFloat {
        guard y > 0, y < SkySpot.travel else { return y }
        return y < SkySpot.travel / 2 ? 0 : SkySpot.travel
    }
}

/// The sky, the big name and the circle, behind the sheet.
struct SkyBehind: View {
    let friend: SkyFriend
    let scroll: SkyScroll
    let top: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let rise = scroll.rise
        ZStack(alignment: .top) {
            Color.clear
                .overlay(alignment: .top) {
                    Image("friend-sky", bundle: .module).resizable().scaledToFill()
                        .offset(y: SkySpot.sky - (reduceMotion ? 0 : 36 * rise))
                }
                .clipped()
            // Over the page's width, never part of it: drawn at its largest, a long name is wider than the screen.
            Color.clear.overlay(alignment: .top) { name(rise) }
            circle.offset(y: top + mix(SkySpot.circleTop.0, SkySpot.circleTop.1, rise))
            if let last = friend.last {
                Text(last).font(NudgeFont.displayFixed(24)).foregroundStyle(NudgeColor.skyName)
                    .shadow(color: NudgeColor.skyNameShadow, radius: 6, y: 2)
                    .lineLimit(1).minimumScaleFactor(0.4).padding(.horizontal, NudgeSpace.page)
                    .opacity(1 - min(rise * 2.2, 1))
                    .offset(y: top + SkySpot.circleTop.0 + SkySpot.circle + 12)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityHidden(true)
    }

    /// Large in the sky, then up between the buttons as it gets smaller and turns to ink. The bar's own name takes over
    /// once it's there. With Reduce Motion it only fades.
    private func name(_ rise: CGFloat) -> some View {
        let near = min(max((rise - 0.78) / 0.14, 0), 1)
        let eased = reduceMotion ? 0 : rise * rise * (3 - 2 * rise)
        let top = top
        return Text(friend.first).font(NudgeFont.displayFixed(SkySpot.drawn)).tracking(-3)
            .foregroundStyle(NudgeColor.skyName.mix(with: NudgeColor.ink, by: reduceMotion ? 0 : near))
            .shadow(color: NudgeColor.skyNameShadow.opacity(1 - near), radius: 9, y: 4)
            .lineLimit(1).fixedSize()
            .visualEffect { words, space in
                let wide = max(space.size.width, 1)
                let big = min(SkySpot.largest, SkySpot.nameWide / wide)
                let small = min(SkySpot.smallest, SkySpot.nameNarrow / wide)
                let size = big * pow(small / big, eased)
                let middle = SkySpot.nameTop + space.size.height * 0.4 * big
                return words.scaleEffect(size)
                    .offset(y: top + middle + (SkySpot.barMiddle - middle) * eased - space.size.height / 2)
            }
            .opacity(rise >= 1 ? 0 : reduceMotion ? 1 - rise : 1)
    }

    @ViewBuilder private var circle: some View {
        if let photo = friend.photo {
            photo.resizable().scaledToFill().frame(width: SkySpot.circle, height: SkySpot.circle).clipShape(Circle())
                .overlay(Circle().strokeBorder(NudgeColor.onFill.opacity(0.85), lineWidth: 3))
                .shadow(color: NudgeColor.softShadow, radius: 13, y: 10)
        } else {
            Text(GhostFace.initials(of: friend.initialsName)).font(NudgeFont.displayFixed(64))
                .foregroundStyle(NudgeColor.ink).lineLimit(1).minimumScaleFactor(0.5).padding(NudgeSpace.l)
                .frame(width: SkySpot.circle, height: SkySpot.circle)
                .nudgeGlass(.bubble, in: Circle())
        }
    }
}

/// The two buttons, always there, and what joins them: the small name, then the small photo beside it.
struct SkyBar<More: View>: View {
    let friend: SkyFriend
    let scroll: SkyScroll
    let top: CGFloat
    let back: () -> Void
    let more: More
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let under = scroll.under
        HStack(spacing: 0) {
            Chip(systemImage: "chevron.left", label: "Friends", action: back)
            HStack(spacing: 7) {
                // Makes room beside the name as it fades in.
                FriendFace(name: friend.initialsName, photo: friend.photo, size: SkySpot.face)
                    .opacity(under).frame(width: SkySpot.face * under, alignment: .trailing)
                Text(friend.first).font(NudgeFont.displayFixed(SkySpot.drawn * SkySpot.smallest)).tracking(-0.63)
                    .foregroundStyle(NudgeColor.ink).lineLimit(1).minimumScaleFactor(0.5)
                    .padding(.trailing, 7 * (1 - under))
            }
            .opacity(scroll.rise >= 1 ? 1 : reduceMotion ? scroll.rise : 0)
            // The name as wide as the sky's own when it arrives, and clear of both buttons.
            .frame(maxWidth: SkySpot.nameNarrow + 14 + (SkySpot.face - 7) * under)
            .frame(maxWidth: .infinity)
            more
        }
        .padding(.horizontal, NudgeSpace.page).padding(.top, top + 3).padding(.bottom, NudgeSpace.s)
        .background { EdgeFrost(strength: under) }
        .overlay {
            // VoiceOver reads who the page is about here, wherever the name is drawn.
            Color.clear.frame(width: SkySpot.nameNarrow, height: 44).allowsHitTesting(false)
                .accessibilityElement().accessibilityAddTraits(.isHeader)
                .accessibilityLabel([friend.first, friend.last].compactMap(\.self).joined(separator: " "))
        }
    }
}

/// The sheet the page's parts lie on: rounded at the top with a grabber, and no end at the bottom.
struct FriendSheetSurface<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .padding(.top, 30)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(alignment: .top) {
                UnevenRoundedRectangle(topLeadingRadius: 34, topTrailingRadius: 34).fill(NudgeColor.softPage)
                    .shadow(color: NudgeColor.skyNameShadow.opacity(0.35), radius: 15, y: -10)
                    // Pulled up past its end, it's still the sheet and never the sky.
                    .padding(.bottom, -900)
            }
            .overlay(alignment: .top) {
                Capsule().fill(NudgeColor.ink.opacity(0.18)).frame(width: 38, height: 5).padding(.top, 9)
                    .accessibilityHidden(true)
            }
    }
}

private func mix(_ from: CGFloat, _ to: CGFloat, _ by: CGFloat) -> CGFloat { from + (to - from) * by }

/// Sample parts for the previews: the top of a friend's sheet.
struct FriendSkySample: View {
    let name: String
    let tag: FriendTag.State
    let line: String

    var body: some View {
        VStack(spacing: NudgeSpace.m) {
            HStack(spacing: 9) {
                FriendTag(tag)
                Text(line).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
            }
            .padding(.bottom, NudgeSpace.xs)
            FriendActionsStates()
            SettingsGroup { SettingsRow("Rhythm", value: "Every 2 weeks") {} }
            FriendNumbers(name: name, onTime: (13, 16), stars: 840)
        }
        .padding(.horizontal, NudgeSpace.l)
    }
}

/// One phone with the page stopped partway, as the swipe leaves it.
struct FriendSkyStill: View {
    let first: String
    let last: String?
    var photo: Image?
    var y: CGFloat = 0
    var tag = FriendTag.State.drifting
    var line = "1 day late"

    var body: some View {
        let friend = SkyFriend(
            first: first, last: last, initialsName: [first, last].compactMap(\.self).joined(separator: " "),
            photo: photo)
        ZStack(alignment: .top) {
            SkyBehind(friend: friend, scroll: SkyScroll(y), top: 62)
            FriendSheetSurface { FriendSkySample(name: first, tag: tag, line: line) }.padding(
                .top, 62 + SkySpot.open - y)
            SkyBar(
                friend: friend, scroll: SkyScroll(y), top: 62, back: {},
                more: Chip(systemImage: "ellipsis", label: "More about \(first)") {})
        }
        .frame(width: 402, height: 874, alignment: .top).clipped()
    }
}

/// Sheet down, halfway, up and at the top, with a photo and with initials, and a long name.
public struct FriendSkyStates: View {
    public enum Which: CaseIterable, Sendable { case photo, initials, longName }
    let which: Which

    public init(_ which: Which) { self.which = which }

    public var body: some View {
        let small = 0.2
        HStack(spacing: NudgeSpace.s) {
            ForEach([0, 50, SkySpot.travel, SkySpot.done], id: \.self) { y in
                phone(y).scaleEffect(small).frame(width: 402 * small, height: 874 * small)
            }
        }
    }

    @ViewBuilder private func phone(_ y: CGFloat) -> some View {
        switch which {
        case .photo: FriendSkyStill(first: "Leo", last: nil, photo: Image("head-leo", bundle: .module), y: y)
        case .initials:
            FriendSkyStill(first: "Mia", last: "Torres", y: y, tag: .caughtUp, line: "Due Sat, Jan 9")
        case .longName:
            FriendSkyStill(
                first: "Maximiliana-Alexandrina", last: "Montgomery-Whitfield", y: y, tag: .onBreak, line: "Until Jan 9"
            )
        }
    }
}

#Preview("A friend's page") {
    FriendSkyPage(
        first: "Leo", last: nil, initialsName: "Leo", photo: Image("head-leo", bundle: .module), back: {},
        more: { Chip(systemImage: "ellipsis", label: "More about Leo") {} },
        sheet: { FriendSkySample(name: "Leo", tag: .drifting, line: "1 day late") }
    )
}
#Preview("A friend's page, initials, dark") {
    FriendSkyPage(first: "Mia", last: "Torres", initialsName: "Mia Torres", photo: nil, back: {}) {
        Chip(systemImage: "ellipsis", label: "More about Mia") {}
    } sheet: {
        FriendSkySample(name: "Mia", tag: .caughtUp, line: "Due Sat, Jan 9")
    }
    .preferredColorScheme(.dark)
}
#Preview("A friend's page, every step") {
    ScrollView(.horizontal) { VStack { ForEach(FriendSkyStates.Which.allCases, id: \.self) { FriendSkyStates($0) } } }
}
