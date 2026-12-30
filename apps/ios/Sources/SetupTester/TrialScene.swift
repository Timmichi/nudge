#if NUDGE_TEST_ERROR_BUTTON
    import NudgeUI
    import SwiftUI

    /// The moving picture behind a setup being tried out, from Nudge's hello to the last screen.
    struct TrialScene: View {
        let look: TrialLook
        let step: TrialStep
        /// Where the tray's top edge is on screen, once there is one.
        let trayTop: CGFloat?
        /// The keyboard is up, or the letters are very big: the picture makes room.
        let isTight: Bool
        let trick: Binding<NudgeFilm.Move?>
        /// Whose light it is, once the opening is over; the name is empty until someone is picked.
        var friend: FriendLight.Friend?

        var body: some View {
            GeometryReader { screen in
                let size = screen.size
                ZStack {
                    switch look {
                    case .tray:
                        painting
                        SkyLife(stars: 1 - morning * 0.9, motes: 1)
                    case .morning:
                        NudgeSky()
                        painting
                            .overlay { SkyLife(stars: 1 - morning, motes: 1) }
                            .mask(alignment: .top) { melt(size.height) }
                            .offset(y: isMelted ? -Self.lift * size.height : 0)
                    case .both:
                        NudgeSky()
                        RisingBubbles().opacity(morning)
                        painting
                            .overlay { SkyLife(stars: 1 - morning, motes: 1) }
                            .mask(alignment: .top) { melt(size.height) }
                            .offset(y: isMelted ? -Self.lift * size.height : 0)
                            .opacity(step == .bye ? 0 : 1)
                    case .modern:
                        NudgeSky()
                        RisingBubbles()
                    }
                    StoryStage { NudgeFilm(.idle, trick: trick, height: 260).standing(at: nudge(in: size)) }
                    if look == .both { FriendLight(friend: friend, step: step, isTight: isTight) }
                }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
        }

        /// How far the painting is lifted once its bottom melts into Today's sky, as a share of the screen.
        private static let lift = 0.5

        private var isOpen: Bool { !step.isFullPicture }
        /// 0 is dusk, 1 is sunrise: it gets lighter with every answer.
        private var morning: Double { Double(step.rawValue) / Double(TrialStep.bye.rawValue) }

        private var painting: some View {
            ZStack {
                StoryBackdrop(.home, isShaded: false)
                StoryBackdrop(.sunrise, isShaded: false).opacity(morning)
                StoryBackdrop(.home).opacity(step == .hello ? 1 : 0)
                StoryBackdrop(.sunrise).opacity(look == .morning && step == .bye ? 1 : 0)
            }
            .modifier(Breathing())
        }

        /// The combined look says goodbye on a clean sky, so its painting never comes back down.
        private var isMelted: Bool { look == .both ? step != .hello : isOpen }

        /// Solid at the top, then gone: what's under it is Today's sky. It moves with the painting, so the painting's
        /// own bottom edge never shows on the way up.
        private func melt(_ height: CGFloat) -> some View {
            VStack(spacing: 0) {
                Color.black.frame(height: height * (isMelted ? Self.lift + (isTight ? 0.06 : 0.27) : 1))
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: height * (isMelted ? (isTight ? 0.1 : 0.14) : 0))
            }
        }

        private func nudge(in size: CGSize) -> StorySpot {
            // The stage stands on the screen's bottom edge.
            let scale = min(size.width / 393, size.height / 852)
            func spot(_ y: CGFloat, _ share: CGFloat) -> StorySpot {
                StorySpot(196, 852 - (size.height - y) / scale, size: share)
            }
            switch look {
            case .tray:
                guard let trayTop else { return StoryArrival.nudge }
                return spot(trayTop + 4, isTight ? 0.24 : step.isFullPicture ? 0.8 : 0.46)
            case .both where step == .bye: return spot(size.height * 0.56, 0.95)
            case .morning, .both:
                if !isOpen { return StoryArrival.nudge }
                return spot(size.height * (isTight ? 0.13 : look.feet), isTight ? 0.2 : 0.46)
            case .modern:
                if !isOpen { return spot(size.height * 0.56, 0.95) }
                return spot(size.height * (isTight ? 0.13 : look.feet), isTight ? 0.2 : 0.4)
            }
        }
    }

    /// The painting comes a little closer and goes back, so slowly that you feel it more than see it.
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

    /// Stars that twinkle and specks of light that rise. Still with Reduce Motion.
    struct SkyLife: View {
        /// How bright the stars are, and the rising specks.
        let stars: Double
        let motes: Double
        /// How far the stars have run past, in screens: the modern opening's flight.
        var travel: (Date) -> Double = { _ in 0 }
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        private struct Speck {
            let x = Double.random(in: 0...1), y = Double.random(in: 0...1), depth = Double.random(in: 0.3...1)
            let beat = Double.random(in: 0.5...1.6), start = Double.random(in: 0...6.28)
        }
        @State private var sky = (0..<70).map { _ in Speck() }
        @State private var rising = (0..<16).map { _ in Speck() }

        var body: some View {
            TimelineView(.animation(paused: reduceMotion)) { time in
                Canvas { canvas, size in
                    let now = reduceMotion ? 0 : time.date.timeIntervalSinceReferenceDate
                    let gone = reduceMotion ? 0 : travel(time.date)
                    let speed = reduceMotion ? 0 : gone - travel(time.date.addingTimeInterval(-0.04))
                    for star in sky {
                        let y = (star.y + gone * star.depth).truncatingRemainder(dividingBy: 1)
                        // Only the top half when standing still: the village has lights of its own.
                        let fade = travels(gone) ? 1 : max(0, 1 - star.y * 1.9)
                        let wide = 1 + star.depth * 1.8
                        let tall = wide + speed * star.depth * size.height * 0.9
                        canvas.opacity = stars * fade * (0.45 + 0.55 * abs(sin(now * star.beat + star.start)))
                        canvas.fill(
                            Path(
                                roundedRect: CGRect(
                                    x: star.x * size.width, y: y * size.height, width: wide, height: tall),
                                cornerRadius: wide / 2), with: .color(StoryColor.words))
                    }
                    for mote in rising where motes > 0 {
                        let along = (now * 0.022 * mote.depth + mote.y).truncatingRemainder(dividingBy: 1)
                        let x = mote.x * size.width + sin(now * mote.beat * 0.4 + mote.start) * 14
                        let wide = 2 + mote.depth * 3
                        canvas.opacity = motes * sin(along * .pi) * 0.7
                        canvas.fill(
                            Path(
                                ellipseIn: CGRect(
                                    x: x, y: size.height * (0.95 - along * 0.8), width: wide, height: wide)),
                            with: .color(StoryColor.gold))
                    }
                }
            }
            .allowsHitTesting(false)
        }

        private func travels(_ gone: Double) -> Bool { gone > 0 }
    }

    /// The light Nudge followed. Once you say whose it was, it's that friend's bubble, and it glows more with each answer.
    struct FriendLight: View {
        struct Friend {
            let name: String
            let photo: Image?
        }
        let friend: Friend?
        let step: TrialStep
        let isTight: Bool

        private var isTheirs: Bool { step.rawValue >= TrialStep.question.rawValue }
        private var width: CGFloat { step == .bye ? 104 : isTight ? 44 : 72 }
        private var place: UnitPoint {
            if step == .hello { return UnitPoint(x: 0.76, y: 0.5) }
            if step == .bye { return UnitPoint(x: 0.78, y: 0.2) }
            return isTight ? UnitPoint(x: 0.66, y: 0.1) : UnitPoint(x: 0.77, y: 0.2)
        }

        var body: some View {
            GeometryReader { screen in
                ZStack {
                    StoryLight(size: isTight ? 0.6 : 1).opacity(isTheirs ? 0 : 1)
                    Circle().fill(StoryColor.gold).blur(radius: 18)
                        .frame(width: width * 1.5, height: width * 1.5)
                        .opacity(isTheirs ? 0.6 + 0.12 * Double(step.rawValue - TrialStep.question.rawValue) : 0)
                    if isTheirs, let friend {
                        SoapBubble(size: width)
                            .overlay { FriendFace(name: friend.name, photo: friend.photo, size: width * 0.72) }
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                    }
                }
                .modifier(Floating())
                .position(x: screen.size.width * place.x, y: screen.size.height * place.y)
            }
        }
    }

    /// Soap bubbles drifting up behind the modern look's cards.
    private struct RisingBubbles: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        private static let all: [(x: Double, size: Double, start: Double, seconds: Double)] = [
            (0.1, 64, 0.1, 26), (0.86, 92, 0.45, 32), (0.7, 34, 0.8, 21), (0.24, 26, 0.6, 19), (0.93, 44, 0.05, 24),
            (0.04, 38, 0.9, 28),
        ]

        var body: some View {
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

    /// The modern look's own opening: a clean night, the light, stars running past, and down into Today's sky.
    struct ModernOpening: View {
        static let signal = [
            "Nudge heard something, very far away.", "So it followed the light.",
            "Past planets, all the way to Earth.", "It's coming from you.",
        ]
        /// What it says before the light is tapped, then on the way.
        let lines: [String]
        /// The light stays on as the friend's, so it moves to its place beside Nudge.
        let keepsLight: Bool
        let onHello: () -> Void
        @State private var at = 0
        private var line: String { lines[at] }
        @State private var left: Date?
        @State private var night = 1.0
        @State private var light = 1.0
        @State private var isLanded = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        private static let flight = 4.6

        var body: some View {
            ZStack {
                LinearGradient(
                    colors: [StoryColor.yoursInk, StoryColor.yours.mix(with: StoryColor.yoursInk, by: 0.55)],
                    startPoint: .top, endPoint: .bottom)
                SkyLife(stars: 1, motes: 0, travel: travel)
                Button(action: go) {
                    StoryLight(size: 1.3 * light).modifier(Floating(seconds: 1.8)).frame(width: 160, height: 160)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("The light")
                .disabled(left != nil)
                .containerRelativeFrame(.horizontal)
                .visualEffect { [isLanded, keepsLight] view, place in
                    view.offset(x: isLanded && keepsLight ? place.size.width * 0.26 : 0)
                }
                VStack(alignment: .leading) {
                    Text(line).storyTitle().id(line).transition(.swapped)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .opacity(isLanded ? 0 : 1)
                    Spacer()
                    if left == nil {
                        Text("Tap the light").storyHint().frame(maxWidth: .infinity).transition(.opacity)
                    }
                }
                .padding(.horizontal, NudgeSpace.xxl)
                .padding(.top, 116)
                .padding(.bottom, 60)
                .allowsHitTesting(false)
            }
            .opacity(night)
            .animation(.default, value: line)
            .ignoresSafeArea()
            .sensoryFeedback(.impact(weight: .light), trigger: left)
            .task(id: left) { if left != nil { try? await fly() } }
        }

        private func go() { withAnimation { left = .now } }

        /// Slow, fast, slow: in screens.
        private func travel(at date: Date) -> Double {
            guard let left else { return 0 }
            let share = min(max(date.timeIntervalSince(left) / Self.flight, 0), 1)
            return 0.0001 + 9 * share * share * (3 - 2 * share)
        }

        private func fly() async throws {
            at = 1
            if !reduceMotion { withAnimation(.easeIn(duration: 2.2)) { light = 0.35 } }
            try await Task.sleep(for: .seconds(2.4))
            at = 2
            if !reduceMotion { withAnimation(.easeInOut(duration: 2.2)) { light = 1.5 } }
            try await Task.sleep(for: .seconds(2.4))
            at = 3
            try await Task.sleep(for: .seconds(1.8))
            withAnimation(.easeInOut(duration: reduceMotion ? 0.2 : 0.5)) {
                isLanded = true
                if keepsLight { light = 0.77 }
            }
            try await Task.sleep(for: .seconds(0.35))
            onHello()
            withAnimation(.easeInOut(duration: reduceMotion ? 0.3 : 1.4)) { night = 0 }
        }
    }
#endif
