import SwiftUI

/// One thing on Today (spec F3; the Bubble card approved 2026-11-28, its look 2026-12-06, left-aligned 2026-12-13):
/// glass, the person chip first, then a small line, the title and the stars, all on one left edge, sized to its words,
/// with the stamp that says what kind it is on its edge. No rings, and no face on the edge.
public struct Bubble: Identifiable, Sendable {
    public enum Kind: Sendable, Equatable {
        case promise
        /// A nudge from Nudge's rhythm for this friend.
        case rhythm
        /// A nudge from something Nudge noticed.
        case justInTime
        /// A birthday nudge the week before (spec F5b): a nudge like any other, with a cake on its stamp.
        case birthday
        /// A birthday nudge on the birthday itself (`birthdayToday`): a soap bubble's rainbow film and a rainbow cake on
        /// a white stamp. It shows no small line on top; VoiceOver still reads it.
        case birthdayToday
    }

    /// Who it's for, shown in the chip.
    public struct Person: Sendable {
        /// First and last name ("Sam Kim"), for the initials when there's no photo.
        public let name: String
        /// What the chip calls them: the friend's short name ("Sam", or "Sam K." when two share a first name). When
        /// nil, the first word of `name`.
        public let shortName: String?
        /// Their contact photo; nil shows their initials.
        public let photo: Image?
        public init(name: String, shortName: String? = nil, photo: Image? = nil) {
            self.name = name
            self.shortName = shortName
            self.photo = photo
        }

        /// "Sam Lee" is Sam, unless a short name is given.
        var calledBy: String { shortName ?? name.split(separator: " ").first.map(String.init) ?? name }
    }

    public let id: String
    public let kind: Kind
    /// The small line ("Promise · Today, 6 PM").
    public let eyebrow: String
    /// What to do, never the friend's name: the chip shows who.
    public let title: String
    /// The line under the title, at most 2 lines ("Ask about the new job", "Turns 30").
    public let subline: String?
    public let stars: Int
    /// Who it's for, in the promise's order: one for a nudge, up to 5 on a promise.
    public let people: [Person]
    /// A promise whose Remind me is on: a small bell after its small line ("Promise · 7 PM 🔔"; spec F11, Q33).
    public let reminds: Bool
    /// A promise Nudge is asking about, not made yet: "Promise?" on an empty white ring. Turned off, it fills in where it
    /// is, at the same size (Tim, 2026-12-22; board `one-job-each-v2`).
    public var asking = false
    /// A friend who's due, or anything late ("Due today", "1 day late"): takes the small line's place, in maroon (spec
    /// 008; board "Today's bubbles, at their longest", approved 2026-12-26). The bell goes with the small line.
    public var label: String?
    /// The line under the title is what Nudge says ("Ask about the new job"), so the little alien stands beside it. Off
    /// for your own words.
    public var nudgeSays = false
    /// The stars depend on what you end up doing, so they read "up to 40".
    public var starsUpTo = false

    /// A nudge you can leave alone: it's signed "from (Nudge) · optional" in place of the small line.
    public var isOptional: Bool { kind == .justInTime }

    public init(
        id: String, kind: Kind, eyebrow: String, title: String, subline: String? = nil, stars: Int, people: [Person],
        reminds: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.eyebrow = eyebrow
        self.title = title
        self.subline = subline
        self.stars = stars
        self.people = people
        self.reminds = reminds
    }

    /// A bubble for one friend.
    public init(
        id: String, kind: Kind, eyebrow: String, title: String, subline: String? = nil, stars: Int, person: Person,
        reminds: Bool = false
    ) {
        self.init(
            id: id, kind: kind, eyebrow: eyebrow, title: title, subline: subline, stars: stars,
            people: [person], reminds: reminds)
    }
}

/// The chip with the room a name gets. It's a view of its own so that the room stops growing where the bubble's text
/// does: read by `BubbleView` itself, it would follow the phone's text size past that cap.
private struct BubbleChip: View {
    let people: [Bubble.Person]
    /// Room for a name of about 15 letters.
    @ScaledMetric(relativeTo: .caption) private var width: CGFloat = 145

    var body: some View {
        PersonChip(people).layoutValue(key: CircleFit.LeastOffer.self, value: width)
    }
}

/// Draws a `Bubble` as big as its words need: at least `margin` between every line and the edge, with the
/// wrapping that gives the smallest circle. The stamp sits on the edge, its centre on
/// the circle at 45° top right, inside the reported size, so layouts can space bubbles by their frames.
public struct BubbleView: View {
    let bubble: Bubble
    @Environment(\.colorScheme) private var scheme

    /// The least room between the words and the edge, on screen.
    public static let margin: CGFloat = 14 * drawn
    /// The whole bubble is drawn at this much of its size, so four fit across Today's row with a fifth coming in (Tim,
    /// 2026-12-28).
    private static let drawn: CGFloat = 0.88

    public init(_ bubble: Bubble) {
        self.bubble = bubble
    }

    private var tint: Color {
        switch bubble.kind {
        case .promise: NudgeColor.maroon
        case .rhythm, .justInTime, .birthday, .birthdayToday: NudgeColor.blue
        }
    }

    /// The small line on top and the line under the title: maroon on a promise, blue only on a nudge (2026-12-07).
    private var lines: Color { bubble.kind == .promise ? NudgeColor.maroon : NudgeColor.blueText }

    /// What VoiceOver says: everything the bubble shows, the person first.
    private var accessibilityText: String {
        if bubble.asking { return "Not promised yet: \(bubble.title)" }
        let person = bubble.people.isEmpty ? "" : bubble.people.map(\.name).joined(separator: ", ") + ", "
        let bell = bubble.reminds ? ", reminder on" : ""
        // On a nudge the label says all the small line did; a promise is still called one.
        let label = bubble.label.map { "\($0), " } ?? ""
        let eyebrow =
            bubble.isOptional
            ? "From Nudge, optional, "
            : bubble.eyebrow.isEmpty || bubble.label != nil && bubble.kind != .promise
                ? "" : "\(bubble.eyebrow)\(bell), "
        let subline = bubble.subline.map { $0.isEmpty ? "" : ", \(bubble.nudgeSays ? "Nudge says: " : "")\($0)" } ?? ""
        let stars = bubble.stars > 0 ? ", \(bubble.starsUpTo ? "up to " : "")\(bubble.stars) stars" : ""
        return "\(person)\(label)\(eyebrow)\(bubble.title)\(subline)\(stars)"
    }

    public var body: some View {
        Shrunk(by: Self.drawn) { full.scaleEffect(Self.drawn) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)
    }

    private var full: some View {
        // One child per line, so the circle can fit each line where it sits: short lines near the top and bottom need
        // less room than a full-width one in the middle.
        CircleFit(margin: Self.margin / Self.drawn) {
            if !bubble.people.isEmpty {
                // A very long name ends in "…" instead of widening the bubble. Tapping the bubble shows all of it.
                BubbleChip(people: bubble.people)
            }
            // On the birthday itself the look says it, so the small line goes (each fact said once, 2026-12-12).
            // One Nudge is still asking about keeps its "Promise?".
            if let label = bubble.label, !bubble.asking {
                BubbleEyebrow(text: label, reminds: false).foregroundStyle(NudgeColor.maroon).nudgeFadesUnderGlass()
            } else if bubble.isOptional {
                FromNudge().nudgeFadesUnderGlass()
            } else if bubble.kind != .birthdayToday, !bubble.eyebrow.isEmpty {
                BubbleEyebrow(text: bubble.eyebrow, reminds: bubble.reminds)
                    // Past the line's end, so taking it away moves nothing.
                    .overlay(alignment: .trailing) {
                        Text("?").eyebrow(.bubble).fixedSize().alignmentGuide(.trailing) { $0[.leading] }
                            .opacity(bubble.asking ? 1 : 0)
                    }
                    .foregroundStyle(lines)
                    .nudgeFadesUnderGlass()
            }
            // No line limit: a title is at most 40 characters (PR #127), and the circle grows to show all of it, each
            // word whole.
            WholeWords(bubble.title).font(NudgeFont.bubbleTitleStandard).foregroundStyle(NudgeColor.ink)
                .opacity(bubble.asking ? 0.8 : 1)
                .nudgeFadesUnderGlass()
            if let subline = bubble.subline {
                if bubble.nudgeSays {
                    NudgeSays(subline).nudgeFadesUnderGlass()
                } else if bubble.kind == .rhythm {
                    // Your own words: Nudge's line without the alien, and never in blue, which means "from Nudge".
                    WholeWords(subline).font(NudgeFont.body(12.5, .semibold, relativeTo: .caption2)).lineLimit(2)
                        .foregroundStyle(NudgeColor.inkSoft)
                        .nudgeFadesUnderGlass()
                } else {
                    WholeWords(subline).font(NudgeFont.body(10, .heavy, relativeTo: .caption2)).lineLimit(2)
                        .foregroundStyle(lines)
                        .nudgeFadesUnderGlass()
                }
            }
            // A bubble that would add nothing shows no number at all, never "★ 0" (Tim, 2026-12-15).
            if bubble.stars > 0 {
                HStack(spacing: NudgeCount.bubbleGap) {
                    RainbowStar(size: 13, relativeTo: .caption)
                    Text(bubble.starsUpTo ? "up to \(bubble.stars)" : "\(bubble.stars)").foregroundStyle(
                        NudgeColor.maroon)
                }
                .font(NudgeFont.body(13, .bold, relativeTo: .caption))
                // Keeps its room while asking, so the bubble fills in at the size it has.
                .opacity(bubble.asking ? 0 : 1)
                .nudgeFadesUnderGlass()
            }
        }
        .multilineTextAlignment(.leading)
        .background { glass.opacity(bubble.asking ? 0 : 1) }
        .background {
            Circle().strokeBorder(.white.opacity(scheme == .dark ? 0.6 : 1), lineWidth: 2)
                .opacity(bubble.asking ? 1 : 0)
        }
        .overlay {
            GeometryReader { geo in
                // On the circle at 45° top right: half over the edge.
                let r = geo.size.width / 2
                // What comes from Nudge is signed inside instead.
                if bubble.kind != .rhythm && bubble.kind != .justInTime {
                    Stamp(kind: bubble.kind, tint: tint).position(x: r + r * 0.7071, y: r - r * 0.7071)
                }
            }
            .opacity(bubble.asking ? 0 : 1)
        }
        .animation(NudgeMotion.settle, value: bubble.asking)
        // Text grows with Dynamic Type up to a point; beyond it the bubble would crowd the board.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var glass: some View {
        Color.clear
            .background {
                if bubble.kind == .birthdayToday { SoapFilm() }
            }
            .nudgeGlass(.bubble, in: Circle())
            .allowsHitTesting(false)
    }
}

/// Takes up `by` of its content's size, for content drawn that much smaller.
private struct Shrunk: Layout {
    let by: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews[0].sizeThatFits(.unspecified)
        return CGSize(width: size.width * by, height: size.height * by)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: .unspecified)
    }
}

/// A bubble's small line ("PROMISE · 7 PM"), and after it a small bell when the promise's Remind me is on (spec F11,
/// Q33). In the line's own colour.
struct BubbleEyebrow: View {
    let text: String
    let reminds: Bool

    var body: some View {
        HStack(spacing: 3) {
            Text(text).eyebrow(.bubble).fixedSize()
            if reminds { Image(systemName: "bell.fill").font(EyebrowStyle.bubble.font) }
        }
    }
}

/// Lays a bubble's lines out in a circle, one under the other on a shared left edge (2026-12-13: centring each line
/// made short titles float in the middle). Tries a few widths for the lines that wrap and a few places for that edge
/// (short lines leave room on the right, so the words sit a little right of centre), and keeps the one giving the
/// smallest circle that leaves `margin` between every line's corners and the edge.
struct CircleFit: Layout {
    let margin: CGFloat
    var spacing: CGFloat = 5
    /// Widths the lines may wrap to.
    private static let widths: [CGFloat] = [96, 112, 128, 144, 160]

    /// The least width a line is offered, however narrow the others wrap: a name isn't cut because a short title is
    /// narrow.
    struct LeastOffer: LayoutValueKey { static let defaultValue: CGFloat = 0 }

    struct Fit {
        var width: CGFloat = 0
        var sizes: [CGSize] = []
        /// The words' left edge, from the centre.
        var left: CGFloat = 0
        var diameter: CGFloat = 0
    }

    private func fit(_ lines: Subviews, width: CGFloat) -> Fit {
        let sizes = lines.map { $0.sizeThatFits(Self.offer(width, to: $0)) }
        let height = sizes.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, sizes.count - 1))
        let widest = sizes.map(\.width).max() ?? 0
        var best = Fit()
        // From centred on the widest line, moving right in 2 pt steps.
        for step in 0...16 {
            let left = -widest / 2 + CGFloat(step) * 2
            var top = -height / 2
            var radius: CGFloat = 0
            for size in sizes {
                // The line's corner farthest from the centre.
                let far = max(abs(top), abs(top + size.height))
                let side = max(abs(left), abs(left + size.width))
                radius = max(radius, (side * side + far * far).squareRoot())
                top += size.height + spacing
            }
            let fit = Fit(width: width, sizes: sizes, left: left, diameter: 2 * (radius + margin))
            if best.diameter == 0 || fit.diameter < best.diameter { best = fit }
        }
        return best
    }

    private static func offer(_ width: CGFloat, to line: LayoutSubview) -> ProposedViewSize {
        ProposedViewSize(width: max(width, line[LeastOffer.self]), height: nil)
    }

    func makeCache(subviews: Subviews) -> Fit {
        Self.widths.map { fit(subviews, width: $0) }.min { $0.diameter < $1.diameter } ?? Fit()
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Fit) -> CGSize {
        CGSize(width: cache.diameter, height: cache.diameter)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Fit) {
        let height = cache.sizes.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, cache.sizes.count - 1))
        var y = bounds.midY - height / 2
        for (line, size) in zip(subviews, cache.sizes) {
            line.place(
                at: CGPoint(x: bounds.midX + cache.left, y: y), anchor: .topLeading,
                proposal: Self.offer(cache.width, to: line))
            y += size.height + spacing
        }
    }
}

/// A soap bubble's film for a birthday on its own day. In light, the decided frame's soft wash over the whole bubble, with
/// a violet glow inside its lower right edge and a lavender shadow; in dark, the rainbow round the rim, clear in the
/// middle so the words stay readable on the dark glass.
private struct SoapFilm: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if scheme == .dark {
                Circle()
                    .fill(AngularGradient(colors: NudgeColor.birthdayRainbow, center: .center, angle: .degrees(-30)))
                    .opacity(0.4)
                    // Clear in the middle, full at the rim: fractions of the circle, so every size of bubble looks the
                    // same.
                    .mask(
                        EllipticalGradient(
                            colors: [.clear, .clear, .black], center: .center, startRadiusFraction: 0,
                            endRadiusFraction: 0.5)
                    )
            } else {
                // Pink at the bottom (90°, measured clockwise from the right), as on the board.
                Circle()
                    .fill(
                        AngularGradient(colors: NudgeColor.birthdayFilm, center: .center, angle: .degrees(90))
                            .shadow(.inner(color: NudgeColor.birthdayGlow, radius: 8, x: -6, y: -9))
                    )
                    .shadow(color: NudgeColor.birthdayShadow, radius: 13, y: 12)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The small round mark on a bubble's rim: white on the kind's colour in light; in dark (Obsidian) the kind's colour on a
/// dark disc. A birthday on its own day has a rainbow cake on a plain white disc instead (the usual dark disc and rim in
/// dark), the same size, the cake drawn a little bigger (17 pt, not 13).
struct Stamp: View {
    let kind: Bubble.Kind
    let tint: Color
    @Environment(\.colorScheme) private var scheme

    private var disc: Color {
        if kind == .birthdayToday { return scheme == .dark ? Color(hex: 0x101116) : .white }
        return scheme == .dark ? Color(hex: 0x101116) : tint
    }

    var body: some View {
        Group {
            switch kind {
            case .promise: Image("stamp-handshake", bundle: .module).resizable().scaledToFit()
            case .rhythm: Image(systemName: "arrow.triangle.2.circlepath").resizable().scaledToFit()
            case .justInTime: Image(systemName: "calendar.badge.clock").resizable().scaledToFit()
            case .birthday: Image(systemName: "birthday.cake.fill").resizable().scaledToFit()
            // An outline cake, as the decided frame draws it.
            case .birthdayToday: Image(systemName: "birthday.cake").resizable().scaledToFit()
            }
        }
        .foregroundStyle(
            kind == .birthdayToday
                ? AnyShapeStyle(
                    LinearGradient(
                        colors: NudgeColor.birthdayCake, startPoint: .topLeading, endPoint: .bottomTrailing))
                : AnyShapeStyle(scheme == .dark ? tint : .white)
        )
        .frame(width: kind == .birthdayToday ? 17 : 13, height: kind == .birthdayToday ? 17 : 13)
        .frame(width: 26, height: 26)
        .background(disc, in: Circle())
        .overlay {
            // The white disc has no edge of its own: a rim on it would read as a border (2026-12-12). In dark the disc is
            // the usual dark one, which needs its rim to stand off the glass.
            if kind != .birthdayToday || scheme == .dark {
                Circle().strokeBorder(
                    scheme == .dark ? Color.white.opacity(0.15) : Color(hex: 0xFFFBF4),
                    lineWidth: scheme == .dark ? 1 : 1.5)
            }
        }
        .background {
            // Only the white disc needs lifting off the glass; the other stamps draw no shadow at all.
            if kind == .birthdayToday && scheme == .light {
                Circle().fill(.white).shadow(color: NudgeColor.softShadow.opacity(0.5), radius: 3, y: 1)
            }
        }
        .rotationEffect(.degrees(8))
        .accessibilityHidden(true)
    }
}

/// A friend's face on a white disc (a dark one in dark mode, with a black edge), or a plain placeholder when there's no
/// face.
public struct Face: View {
    let image: Image?
    let size: CGFloat

    /// The size of your own face at the top of Settings.
    public static let settingsSize: CGFloat = 60

    public init(image: Image?, size: CGFloat = 44) {
        self.image = image
        self.size = size
    }

    public var body: some View {
        Circle().fill(NudgeColor.paper)
            .overlay(Circle().strokeBorder(Color(light: 0xFFFFFF, dark: 0x08090C), lineWidth: 1))
            .frame(width: size, height: size)
            .overlay {
                if let image {
                    image.resizable().scaledToFill().frame(width: size * 0.76, height: size * 0.76).clipShape(Circle())
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "person.fill").foregroundStyle(NudgeColor.quiet).font(.system(size: size * 0.4))
                        .accessibilityHidden(true)
                }
            }
            .shadow(color: NudgeColor.ink.opacity(0.12), radius: 3, y: 2)
    }
}

/// Sample faces from the designs: made-up friends, for previews, the debug gallery and the first setup.
public enum SampleFace {
    public static func named(_ name: String) -> Image { Image("head-\(name)", bundle: .module) }
}

#Preview("Bubbles") {
    VStack(spacing: 24) {
        HStack(alignment: .top, spacing: 24) {
            BubbleView(
                Bubble(
                    id: "1", kind: .promise, eyebrow: "Promise · 6 PM", title: "Basketball", stars: 40,
                    people: [.init(name: "Sam Lee"), .init(name: "Priya Shah")]))
            BubbleView(
                Bubble(
                    id: "4", kind: .promise, eyebrow: "Promise · 7 AM", title: "Go for a run", stars: 80,
                    person: .init(name: "Noah")))
        }
        HStack(alignment: .top, spacing: 24) {
            BubbleView(
                Bubble(
                    id: "5", kind: .birthday, eyebrow: "Birthday · Dec 19", title: "Plan something special",
                    subline: "Turns 30", stars: 20, person: .init(name: "Mom")))
            BubbleView(
                Bubble(
                    id: "6", kind: .birthdayToday, eyebrow: "Birthday · today", title: "Text happy birthday",
                    stars: 10, person: .init(name: "Mom")))
        }
    }
    .padding(40)
    .background(NudgeColor.sky)
}
