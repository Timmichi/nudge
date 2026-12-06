import SwiftUI

/// One thing on Today (spec F3; the Bubble card approved 2026-11-28): glass, a small line on top, the title, the
/// stars, the friend's face on the rim and the stamp that says what kind it is. No rings.
public struct Bubble: Identifiable, Sendable {
    public enum Kind: Sendable, Equatable {
        case promise
        /// A nudge from Nudge's rhythm for this friend.
        case rhythm
        /// A nudge from something Nudge noticed.
        case justInTime
        /// A birthday nudge (spec section 6: nudge type `birthday`).
        case birthday
    }

    public let id: String
    public let kind: Kind
    /// The small line on top ("PROMISE", "RHYTHM · DUE FRI").
    public let eyebrow: String
    public let title: String
    /// The line under the title, at most 2 lines ("This, or any catch-up by Fri").
    public let subline: String?
    public let stars: Int
    /// The friend's face; `nil` shows a plain placeholder until friends' faces and ghosts arrive (F2).
    public let face: Image?

    public init(
        id: String, kind: Kind, eyebrow: String, title: String, subline: String? = nil, stars: Int, face: Image?
    ) {
        self.id = id
        self.kind = kind
        self.eyebrow = eyebrow
        self.title = title
        self.subline = subline
        self.stars = stars
        self.face = face
    }
}

/// Draws a `Bubble` at a diameter. The title scales with the diameter; Today picks diameters big enough for the words
/// (spec F3: title at most 3 lines, the line under it at most 2). The reported size includes the face and stamp that
/// stick out past the circle, so layouts can space bubbles without overlap.
public struct BubbleView: View {
    let bubble: Bubble
    let diameter: CGFloat
    @Environment(\.colorScheme) private var scheme

    public init(_ bubble: Bubble, diameter: CGFloat) {
        self.bubble = bubble
        self.diameter = diameter
    }

    private var tint: Color {
        switch bubble.kind {
        case .promise: NudgeColor.maroon
        case .birthday: NudgeColor.gold
        case .rhythm, .justInTime: NudgeColor.blue
        }
    }

    /// What VoiceOver says: everything the bubble shows, including the line under the title.
    private var accessibilityText: String {
        let subline = bubble.subline.map { $0.isEmpty ? "" : ", \($0)" } ?? ""
        return "\(bubble.eyebrow), \(bubble.title)\(subline), \(bubble.stars) stars"
    }

    public var body: some View {
        let inset = max(18, diameter * 0.15)  // keeps the text square inside the circle
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 3) {
                Text(bubble.eyebrow).eyebrow(.bubble).lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(bubble.kind == .promise ? NudgeColor.maroon : NudgeColor.blueText)
                Text(bubble.title).font(NudgeFont.bubbleTitle(max(12, diameter * 0.105)))
                    .foregroundStyle(NudgeColor.ink).lineLimit(3).layoutPriority(1)
                if let subline = bubble.subline {
                    Text(subline).font(NudgeFont.body(10, .heavy, relativeTo: .caption2))
                        .foregroundStyle(NudgeColor.blueText).lineLimit(2)
                }
                HStack(spacing: 3) {
                    Image(systemName: "star.fill").foregroundStyle(NudgeColor.gold)
                    Text("\(bubble.stars)").foregroundStyle(NudgeColor.maroon)
                }
                .font(NudgeFont.body(12, .heavy, relativeTo: .caption))
            }
            .minimumScaleFactor(0.8)
            .padding(inset)
            .frame(width: diameter, height: diameter, alignment: .leading)
            .background {
                // Obsidian: a promise glows berry from the bottom, behind its words; berry is the only colour on Today
                // in dark.
                if bubble.kind == .promise && scheme == .dark {
                    Circle().fill(
                        LinearGradient(
                            colors: [.clear, NudgeColor.maroon.opacity(0.22)], startPoint: .center, endPoint: .bottom)
                    )
                    .allowsHitTesting(false)
                }
            }
            .nudgeGlass(.bubble, in: Circle())

            Stamp(kind: bubble.kind, tint: tint).offset(x: diameter * 0.76, y: -6)
            Face(image: bubble.face).offset(x: diameter * 0.7, y: diameter * 0.72)
        }
        .frame(width: diameter, height: diameter, alignment: .topLeading)
        // Text grows with Dynamic Type up to a point; beyond it the bubble's size, not its words, would have to grow.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .padding(.top, 6)
        .padding(.trailing, max(0, 44 - diameter * 0.3))
        .padding(.bottom, max(0, 44 - diameter * 0.28))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }
}

/// The small round mark on a bubble's rim: white on the kind's colour in light; in dark (Obsidian) the kind's colour on a
/// dark disc.
struct Stamp: View {
    let kind: Bubble.Kind
    let tint: Color
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            switch kind {
            case .promise: Image("stamp-handshake", bundle: .module).resizable().scaledToFit()
            case .rhythm: Image(systemName: "arrow.triangle.2.circlepath").resizable().scaledToFit()
            case .justInTime: Image(systemName: "calendar.badge.clock").resizable().scaledToFit()
            case .birthday: Image(systemName: "gift.fill").resizable().scaledToFit()
            }
        }
        .foregroundStyle(scheme == .dark ? tint : .white)
        .frame(width: 13, height: 13)
        .frame(width: 26, height: 26)
        .background(scheme == .dark ? Color(hex: 0x101116) : tint, in: Circle())
        .overlay(
            Circle().strokeBorder(
                scheme == .dark ? Color.white.opacity(0.15) : Color(hex: 0xFFFBF4), lineWidth: scheme == .dark ? 1 : 1.5
            )
        )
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
    let sam = SampleFace.named("sam")
    HStack(alignment: .top, spacing: 24) {
        VStack(spacing: 40) {
            BubbleView(
                Bubble(id: "1", kind: .promise, eyebrow: "Promise", title: "Basketball with Sam", stars: 40, face: sam),
                diameter: 168)
            BubbleView(
                Bubble(
                    id: "2", kind: .rhythm, eyebrow: "Rhythm · due Fri", title: "Ask about his new job",
                    subline: "This, or any catch-up by Fri", stars: 5, face: SampleFace.named("leo")),
                diameter: 136)
        }
        BubbleView(
            Bubble(
                id: "3", kind: .justInTime, eyebrow: "Nudge · offer day", title: "Ask Priya how the offer went",
                stars: 5, face: nil),
            diameter: 124)
        BubbleView(
            Bubble(
                id: "4", kind: .birthday, eyebrow: "Birthday · today", title: "Wish Mom a happy birthday", stars: 5,
                face: SampleFace.named("mom")),
            diameter: 136)
    }
    .padding(40)
    .background(NudgeColor.sky)
}
