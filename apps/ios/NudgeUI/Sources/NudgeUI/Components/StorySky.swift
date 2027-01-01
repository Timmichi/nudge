import SwiftUI

/// The setup's painting, from night to morning. Once it `isMelted` it lifts, and its bottom fades into what's behind it.
public struct StoryPainting: View {
    /// 0 is night, 1 is sunrise.
    let morning: Double
    let isMelted: Bool
    /// Darker behind white words.
    let isShaded: Bool
    /// The keyboard is up or the letters are very big: the picture makes room.
    let isTight: Bool

    /// How far it lifts, as a share of the screen.
    private static let lift = 0.5

    public init(morning: Double, isMelted: Bool, isShaded: Bool, isTight: Bool) {
        self.morning = morning
        self.isMelted = isMelted
        self.isShaded = isShaded
        self.isTight = isTight
    }

    public var body: some View {
        GeometryReader { screen in
            let height = screen.size.height
            ZStack {
                StoryBackdrop(.home, isShaded: false)
                StoryBackdrop(.sunrise, isShaded: false).opacity(morning)
                StoryBackdrop(morning < 0.5 ? .home : .sunrise).opacity(isShaded ? 1 : 0)
            }
            .modifier(Breathing())
            .overlay { StorySkyLife(stars: 1 - morning, motes: 1) }
            // It moves with the painting, so the painting's own bottom edge never shows on the way up.
            .mask(alignment: .top) {
                VStack(spacing: 0) {
                    Color.black.frame(height: height * (isMelted ? Self.lift + (isTight ? 0.06 : 0.27) : 1))
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: height * (isMelted ? (isTight ? 0.1 : 0.14) : 0))
                }
            }
            .offset(y: isMelted ? -Self.lift * height : 0)
        }
    }

    /// It comes a little closer and goes back, so slowly that you feel it more than see it.
    private struct Breathing: ViewModifier {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        func body(content: Content) -> some View {
            content.phaseAnimator(reduceMotion ? [1.0] : [1, 1.035]) { view, size in
                view.scaleEffect(size, anchor: UnitPoint(x: 0.5, y: 0.84))
            } animation: { _ in
                .easeInOut(duration: 14)
            }
        }
    }
}

/// Stars that twinkle and specks of light that rise. Still with Reduce Motion.
public struct StorySkyLife: View {
    /// How bright the stars and the specks are.
    let stars: Double
    let motes: Double
    /// How far the stars have run past, in screens: the flight.
    let travel: (Date) -> Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Speck {
        let x = Double.random(in: 0...1), y = Double.random(in: 0...1), depth = Double.random(in: 0.3...1)
        let beat = Double.random(in: 0.5...1.6), start = Double.random(in: 0...6.28)
    }
    @State private var sky = (0..<70).map { _ in Speck() }
    @State private var rising = (0..<16).map { _ in Speck() }

    public init(stars: Double, motes: Double, travel: @escaping (Date) -> Double = { _ in 0 }) {
        self.stars = stars
        self.motes = motes
        self.travel = travel
    }

    public var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { time in
            Canvas { canvas, size in
                let now = reduceMotion ? 0 : time.date.timeIntervalSinceReferenceDate
                let gone = reduceMotion ? 0 : travel(time.date)
                let speed = reduceMotion ? 0 : gone - travel(time.date.addingTimeInterval(-0.04))
                for star in sky where stars > 0 {
                    let y = (star.y + gone * star.depth).truncatingRemainder(dividingBy: 1)
                    // Only the top half when standing still: the village has lights of its own.
                    let fade = gone > 0 ? 1 : max(0, 1 - star.y * 1.9)
                    let wide = 1 + star.depth * 1.8
                    let tall = wide + speed * star.depth * size.height * 0.9
                    canvas.opacity = stars * fade * (0.45 + 0.55 * abs(sin(now * star.beat + star.start)))
                    canvas.fill(
                        Path(
                            roundedRect: CGRect(x: star.x * size.width, y: y * size.height, width: wide, height: tall),
                            cornerRadius: wide / 2), with: .color(StoryColor.words))
                }
                for mote in rising where motes > 0 {
                    let along = (now * 0.022 * mote.depth + mote.y).truncatingRemainder(dividingBy: 1)
                    let x = mote.x * size.width + sin(now * mote.beat * 0.4 + mote.start) * 14
                    let wide = 2 + mote.depth * 3
                    canvas.opacity = motes * sin(along * .pi) * 0.7
                    canvas.fill(
                        Path(
                            ellipseIn: CGRect(x: x, y: size.height * (0.95 - along * 0.8), width: wide, height: wide)),
                        with: .color(StoryColor.gold))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Soap bubbles drifting up behind the setup's cards. Still with Reduce Motion.
public struct StoryBubbles: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let all: [(x: Double, size: Double, start: Double, seconds: Double)] = [
        (0.1, 64, 0.1, 26), (0.86, 92, 0.45, 32), (0.7, 34, 0.8, 21), (0.24, 26, 0.6, 19), (0.93, 44, 0.05, 24),
        (0.04, 38, 0.9, 28),
    ]

    public init() {}

    public var body: some View {
        GeometryReader { screen in
            TimelineView(.animation(paused: reduceMotion)) { time in
                let now = reduceMotion ? 0 : time.date.timeIntervalSinceReferenceDate
                ForEach(Self.all.indices, id: \.self) { index in
                    let one = Self.all[index]
                    let along = (now / one.seconds + one.start).truncatingRemainder(dividingBy: 1)
                    SoapBubble(size: one.size)
                        .position(
                            x: one.x * screen.size.width + sin(now * 0.5 + one.start * 9) * 12,
                            y: screen.size.height * (1.08 - along * 1.2))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// The light Nudge followed. Once you say whose it was, their face is in it, and it glows more as it gets `brighter`.
public struct FriendLight: View {
    let name: String?
    let photo: Image?
    let size: CGFloat
    /// From 0 to 1.
    let brighter: Double

    public init(name: String?, photo: Image?, size: CGFloat, brighter: Double) {
        self.name = name
        self.photo = photo
        self.size = size
        self.brighter = brighter
    }

    public var body: some View {
        ZStack {
            StoryLight(size: size / 72).opacity(name == nil ? 1 : 0)
            Circle().fill(StoryColor.gold).blur(radius: 18).frame(width: size * 1.5, height: size * 1.5)
                .opacity(name == nil ? 0 : 0.55 + 0.45 * brighter)
            if let name {
                SoapBubble(size: size).overlay { FriendFace(name: name, photo: photo, size: size * 0.72) }
                    .transition(.scale(scale: 0.2).combined(with: .opacity))
            }
        }
    }
}

/// The gallery's: nobody yet, their light, and brighter. Cut to a circle, as a picture of the whole glow is too big a file.
struct FriendLightStates: View {
    var body: some View {
        HStack(spacing: NudgeSpace.xl) {
            light(name: nil, brighter: 0)
            light(name: "Leo", brighter: 0)
            light(name: "Leo", brighter: 1)
        }
    }

    private func light(name: String?, brighter: Double) -> some View {
        FriendLight(name: name, photo: nil, size: 44, brighter: brighter)
            .frame(width: 72, height: 72).background(StoryColor.ink).clipShape(.circle)
    }
}

#Preview("Friend's light") { FriendLightStates().padding() }

#Preview("Setup sky: night, a question, morning") {
    HStack(spacing: NudgeSpace.s) {
        ForEach([0, 0.5, 1], id: \.self) { morning in
            ZStack {
                NudgeSky()
                StoryPainting(morning: morning, isMelted: morning > 0, isShaded: morning == 0, isTight: false)
                FriendLight(name: morning > 0 ? "Leo" : nil, photo: nil, size: 44, brighter: morning)
            }
            .aspectRatio(393 / 852, contentMode: .fit)
            .clipShape(.rect(cornerRadius: NudgeRadius.card))
        }
    }
    .padding()
}
