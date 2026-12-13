import SwiftUI

/// One thing on Today (spec F3; the motion prototype's layout, Tim 2026-12-13): glass with left-aligned words (a small
/// line, the title, the line under it and the stars), sized to its words, the stamp that says what kind it is on its
/// edge at the top right, and the friend's face on its edge at the bottom right. No rings.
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

    /// Who it's for: their face on the bubble's edge.
    public struct Person: Sendable {
        /// First and last name ("Sam Kim"), for the initials when there's no photo.
        public let name: String
        /// What sheets' person chip calls them (the bubble shows only the face): the friend's short name ("Sam", or "Sam K." when two share a first name). When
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
    /// The small line ("Promise · 6 PM", "Rhythm · due Fri").
    public let eyebrow: String
    /// What to do, never the friend's name: the face shows who.
    public let title: String
    /// The line under the title, at most 2 lines ("This, or any catch-up by Fri").
    public let subline: String?
    public let stars: Int
    /// Who it's for, in the promise's order: one for a nudge, up to 5 on a promise, none for a promise to yourself
    /// (which has no face). The bubble shows the first, who leads.
    public let people: [Person]

    public init(
        id: String, kind: Kind, eyebrow: String, title: String, subline: String? = nil, stars: Int, people: [Person]
    ) {
        self.id = id
        self.kind = kind
        self.eyebrow = eyebrow
        self.title = title
        self.subline = subline
        self.stars = stars
        self.people = people
    }

    /// A bubble for one friend, or for yourself (nil).
    public init(
        id: String, kind: Kind, eyebrow: String, title: String, subline: String? = nil, stars: Int, person: Person?
    ) {
        self.init(
            id: id, kind: kind, eyebrow: eyebrow, title: title, subline: subline, stars: stars,
            people: person.map { [$0] } ?? [])
    }
}

/// Draws a `Bubble` as big as its words need: at least `margin` between every line and the edge, with the wrapping that
/// gives the smallest circle. The stamp's centre sits on the circle at 45° top right and the face's just inside it at
/// the bottom right (the prototype's 0.34 of the width out from the middle), both inside the reported size, so layouts
/// can space bubbles by their frames.
public struct BubbleView: View {
    let bubble: Bubble
    @Environment(\.colorScheme) private var scheme

    /// The least room between the words and the edge.
    public static let margin: CGFloat = 20
    /// The face, as a share of the bubble's width, and how far out its centre sits, right and down, as a share of the
    /// radius (the prototype's 0.26 and 0.34 of the width).
    static let faceShare: CGFloat = 0.26
    static let faceOut: CGFloat = 0.68
    /// The paper ring round the face.
    static let faceRing: CGFloat = 3

    /// Concept (look-5): the face and a name pill sit outside the circle at the bottom right, so the words keep the
    /// whole bubble. The face is the prototype's size on a 150 pt bubble, its centre this far beyond the rim at 45°.
    public static let tagFace: CGFloat = 36
    static let tagOut: CGFloat = 10

    /// Where the face-and-name tag sits on a bubble of radius `r`, in the bubble's points from its centre: the middle of
    /// the tag, a circle round it that neighbours keep out of, and how far below the centre its bottom reaches.
    public static func tag(radius r: CGFloat) -> (centre: CGVector, reach: CGFloat, bottom: CGFloat) {
        let face = (r + tagOut) * 0.7071
        return (CGVector(dx: face + 24, dy: face), 42, face + tagFace / 2 + faceRing)
    }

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
        let person = bubble.people.isEmpty ? "" : bubble.people.map(\.name).joined(separator: ", ") + ", "
        let subline = bubble.subline.map { $0.isEmpty ? "" : ", \($0)" } ?? ""
        return "\(person)\(bubble.eyebrow), \(bubble.title)\(subline), \(bubble.stars) stars"
    }

    public var body: some View {
        // One child per line, so the circle can fit each line where it sits: short lines near the top and bottom need
        // less room than a full-width one in the middle.
        // The face is outside the circle, so the words can use all of it.
        CircleFit(margin: Self.margin) {
            // On the birthday itself the look says it, so the small line goes (each fact said once, 2026-12-12).
            if bubble.kind != .birthdayToday {
                Text(bubble.eyebrow).eyebrow(.bubble).fixedSize().foregroundStyle(lines)
            }
            // No line limit: a title is at most 40 characters (PR #127), and the circle grows to show all of it.
            Text(bubble.title).font(NudgeFont.bubbleTitleStandard).foregroundStyle(NudgeColor.ink)
            if let subline = bubble.subline {
                Text(subline).font(NudgeFont.body(10, .heavy, relativeTo: .caption2)).lineLimit(2)
                    .foregroundStyle(lines)
            }
            HStack(spacing: 3) {
                Image(systemName: "star.fill").foregroundStyle(NudgeColor.gold)
                Text("\(bubble.stars)").foregroundStyle(NudgeColor.maroon)
            }
            .font(NudgeFont.body(12, .heavy, relativeTo: .caption))
        }
        .multilineTextAlignment(.leading)
        .background {
            // Obsidian: a promise glows berry from the bottom, behind its words; berry is the only colour on Today in
            // dark.
            if bubble.kind == .promise && scheme == .dark {
                Circle().fill(
                    LinearGradient(
                        colors: [.clear, NudgeColor.maroon.opacity(0.22)], startPoint: .center, endPoint: .bottom)
                )
                .allowsHitTesting(false)
            }
            if bubble.kind == .birthdayToday { SoapFilm() }
        }
        .nudgeGlass(.bubble, in: Circle())
        .overlay {
            GeometryReader { geo in
                // On the circle at 45° top right: half over the edge.
                let r = geo.size.width / 2
                Stamp(kind: bubble.kind, tint: tint).position(x: r + r * 0.7071, y: r - r * 0.7071)
                if !bubble.people.isEmpty {
                    let face = (r + Self.tagOut) * 0.7071
                    // The face's frame is placed; the name pill runs on to its right.
                    FaceTag(people: bubble.people)
                        .fixedSize()
                        .frame(width: Self.tagFace, height: Self.tagFace, alignment: .leading)
                        .position(x: r + face, y: r + face)
                }
            }
        }
        // Text grows with Dynamic Type up to a point; beyond it the bubble would crowd the board.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }
}

/// Where a bubble answers a touch: its circle, and the face-and-name tag beside it.
public struct BubbleShape: Shape {
    let face: Bool

    public init(face: Bool) { self.face = face }

    public func path(in rect: CGRect) -> Path {
        var path = Path(ellipseIn: rect)
        if face {
            let r = rect.width / 2
            let face = (r + BubbleView.tagOut) * 0.7071
            let half = BubbleView.tagFace / 2 + BubbleView.faceRing
            path.addRoundedRect(
                in: CGRect(
                    x: rect.midX + face - half, y: rect.midY + face - half, width: 2 * half + 52, height: 2 * half),
                cornerSize: CGSize(width: half, height: half))
        }
        return path
    }
}

/// The face and name beside a bubble (concept, look-5): the lead's face, the prototype's size, with their name on a
/// paper pill tucked behind it; "Sam +1" when there are more.
private struct FaceTag: View {
    let people: [Bubble.Person]

    var body: some View {
        if let lead = people.first {
            HStack(spacing: -10) {
                PersonPhoto(name: lead.name, photo: lead.photo, size: BubbleView.tagFace)
                    .background(Circle().fill(NudgeColor.paper).padding(-BubbleView.faceRing))
                    .zIndex(1)
                Text(people.count > 1 ? "\(lead.calledBy) +\(people.count - 1)" : lead.calledBy)
                    .font(NudgeFont.personChip).foregroundStyle(NudgeColor.ink).lineLimit(1)
                    .padding(.leading, 15).padding(.trailing, 9).padding(.vertical, 4)
                    .background(NudgeColor.paper, in: Capsule())
                    .overlay(Capsule().strokeBorder(NudgeColor.chipEdge, lineWidth: 1))
            }
            .accessibilityHidden(true)
        }
    }
}

/// Lays a bubble's lines out in a circle, left-aligned one under the other: tries a few widths for the lines that wrap
/// and a few places for their shared left edge (short lines leave room on the right, so the block sits a little right
/// of centre), and keeps the one giving the smallest circle that leaves `margin` between every line's corners and the
/// edge.
struct CircleFit: Layout {
    let margin: CGFloat
    /// The bubble has a face on its lower-right edge, which no line may run under.
    var face = false
    var spacing: CGFloat = 4
    /// Widths the lines may wrap to.
    private static let widths: [CGFloat] = [96, 112, 128, 144, 160]

    struct Fit {
        var width: CGFloat = 0
        var sizes: [CGSize] = []
        /// The lines' left edge, from the centre.
        var left: CGFloat = 0
        var diameter: CGFloat = 0
    }

    private func fit(_ lines: Subviews, width: CGFloat) -> Fit {
        let sizes = lines.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
        let height = sizes.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, sizes.count - 1))
        let widest = sizes.map(\.width).max() ?? 0
        var best = Fit()
        // From centred on the widest line, moving right in 2 pt steps while the circle keeps shrinking.
        for step in 0...16 {
            let left = -widest / 2 + CGFloat(step) * 2
            var top = -height / 2
            var radius: CGFloat = 0
            var lines: [CGRect] = []
            for size in sizes {
                // The line's corner farthest from the centre.
                let far = max(abs(top), abs(top + size.height))
                let side = max(abs(left), abs(left + size.width))
                radius = max(radius, (side * side + far * far).squareRoot())
                lines.append(CGRect(x: left, y: top, width: size.width, height: size.height))
                top += size.height + spacing
            }
            var outer = radius + margin
            // The face grows and moves out with the circle: grow it until the face clears every line by the ring.
            while face && outer < radius + margin + 80 && lines.contains(where: { underFace($0, radius: outer) }) {
                outer += 2
            }
            let fit = Fit(width: width, sizes: sizes, left: left, diameter: 2 * outer)
            if best.diameter == 0 || fit.diameter < best.diameter { best = fit }
        }
        return best
    }

    /// Whether the face, on a circle of this radius, would cover any of the line (with its ring and 2 pt to spare).
    private func underFace(_ line: CGRect, radius: CGFloat) -> Bool {
        let centre = radius * BubbleView.faceOut
        let reach = radius * BubbleView.faceShare + BubbleView.faceRing + 2
        let dx = max(line.minX - centre, 0, centre - line.maxX)
        let dy = max(line.minY - centre, 0, centre - line.maxY)
        return dx * dx + dy * dy < reach * reach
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
                proposal: ProposedViewSize(width: cache.width, height: nil))
            y += size.height + spacing
        }
    }
}

/// A soap bubble's film for a birthday on its own day: the rainbow, swirling round the rim and clear in the middle so
/// the words stay readable.
private struct SoapFilm: View {
    var body: some View {
        Circle()
            .fill(AngularGradient(colors: NudgeColor.birthdayRainbow, center: .center, angle: .degrees(-30)))
            .opacity(0.4)
            // Clear in the middle, full at the rim: fractions of the circle, so every size of bubble looks the same.
            .mask(
                EllipticalGradient(
                    colors: [.clear, .clear, .black], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
            )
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
            case .birthday, .birthdayToday: Image(systemName: "birthday.cake.fill").resizable().scaledToFit()
            }
        }
        .foregroundStyle(
            kind == .birthdayToday
                ? AnyShapeStyle(
                    LinearGradient(
                        colors: NudgeColor.birthdayRainbow, startPoint: .topLeading, endPoint: .bottomTrailing))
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

/// Sample faces from the designs, for previews and the debug gallery only.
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
                    id: "2", kind: .rhythm, eyebrow: "Rhythm · due Fri", title: "Ask about his new job",
                    subline: "This, or any catch-up by Fri", stars: 5, person: .init(name: "Leo")))
        }
        HStack(alignment: .top, spacing: 24) {
            BubbleView(
                Bubble(
                    id: "3", kind: .justInTime, eyebrow: "Nudge · today only", title: "Ask how the offer went",
                    stars: 5, person: .init(name: "Priya", photo: SampleFace.named("priya"))))
            BubbleView(
                Bubble(
                    id: "4", kind: .promise, eyebrow: "Promise · 7 AM", title: "Go for a run", stars: 5, person: nil))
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
