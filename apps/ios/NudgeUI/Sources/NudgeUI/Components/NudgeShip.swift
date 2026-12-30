import SwiftUI

/// Nudge in its UFO, on a `StoryStage`, and hopping out of it (specs/019-first-setup, "Nudge and the light"). To get out,
/// the glass pops, Nudge rises straight up behind the hull, and only then comes forward, so it never passes through it.
public struct NudgeShip: View, Animatable {
    /// How long hopping out takes, in seconds: straight up, then forward and down.
    public static let hopTime = rise + down
    private static let rise = 0.56, down = 0.76

    let ship: StorySpot
    let landing: StorySpot
    var out: CGFloat
    let rest: NudgeFilm.Move
    @Binding var trick: NudgeFilm.Move?
    @State private var isUp = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.artMoment) private var moment

    /// - Parameters:
    ///   - landing: where Nudge stands once it's out.
    ///   - out: 0 aboard, 1 landed. Animate it with `.linear(duration: NudgeShip.hopTime)`.
    public init(
        at ship: StorySpot, landing: StorySpot, out: CGFloat, rest: NudgeFilm.Move,
        trick: Binding<NudgeFilm.Move?> = .constant(nil)
    ) {
        self.ship = ship
        self.landing = landing
        self.out = out
        self.rest = rest
        _trick = trick
    }

    nonisolated public var animatableData: CGFloat {
        get { MainActor.assumeIsolated { out } }
        set { MainActor.assumeIsolated { out = newValue } }
    }

    public var body: some View {
        let popped = min(1, out * Self.hopTime / 0.3)
        ZStack {
            Image("story-hole", bundle: .module).resizable().frame(width: 460, height: 199).standing(at: ship)
            NudgeFilm(rest, trick: $trick, height: 260)
                .standing(at: Self.nudge(at: out, from: ship, to: landing))
                .zIndex(1)
            SoapSkin(shape: Glass()).frame(width: 270, height: 205)
                .scaleEffect(1 + 0.18 * popped, anchor: UnitPoint(x: 0.5, y: 0.8))
                .opacity(1 - popped)
                .padding(.bottom, 143)
                .standing(at: ship)
                .zIndex(2)
            Image("story-hull", bundle: .module).resizable().frame(width: 460, height: 199).standing(at: ship)
                .zIndex(out * Self.hopTime < Self.rise ? 3 : 0.5)
        }
        .offset(y: isUp ? -11 : 0)
        .rotationEffect(.degrees(isUp ? 1.6 : 0), anchor: UnitPoint(x: ship.x / 393, y: ship.y / 852))
        .onChange(of: out == 0, initial: true) { _, aboard in
            if aboard, !reduceMotion, moment == nil {
                withAnimation(.easeInOut(duration: 2.25).repeatForever()) { isUp = true }
            } else {
                withAnimation(.easeOut(duration: 0.3)) { isUp = false }
            }
        }
    }

    /// Where Nudge is: a little smaller aboard, so its antennae stay under the glass in every move.
    public static func nudge(at out: CGFloat, from ship: StorySpot, to landing: StorySpot) -> StorySpot {
        let seat = StorySpot(ship.x, ship.y - 72 * ship.size, size: ship.size * 0.85)
        let time = out * hopTime
        func eased(_ share: Double, _ a: (Double, Double), _ b: (Double, Double)) -> CGFloat {
            UnitCurve.bezier(
                startControlPoint: UnitPoint(x: a.0, y: a.1), endControlPoint: UnitPoint(x: b.0, y: b.1)
            ).value(at: share)
        }
        if time < rise {
            let share = eased(time / rise, (0.3, 0), (0.4, 1))
            // A small dip first, to push off from.
            let up = share < 0.25 ? 5 * share / 0.25 : 5 - 97 * (share - 0.25) / 0.75
            return StorySpot(seat.x, seat.y + up, size: seat.size)
        }
        let share = min(1, (time - rise) / down)
        let above = StorySpot(seat.x, seat.y - 92, size: seat.size)
        let top = StorySpot(
            seat.x + (landing.x - seat.x) * 0.4, seat.y - 118, size: seat.size + (landing.size - seat.size) * 0.35)
        return share < 0.4
            ? above.moved(eased(share / 0.4, (0.3, 0.2), (0.6, 1)), to: top)
            : top.moved(eased((share - 0.4) / 0.6, (0.5, 0), (0.8, 0.7)), to: landing)
    }

    /// The glass over the seat: a high dome with softer corners at its foot.
    private struct Glass: InsettableShape {
        var inset: CGFloat = 0

        func inset(by amount: CGFloat) -> Glass { Glass(inset: inset + amount) }

        func path(in rect: CGRect) -> Path {
            let box = rect.insetBy(dx: inset, dy: inset)
            let head = CGSize(width: box.width / 2, height: box.height * 0.62)
            let foot = CGSize(width: box.width / 6, height: box.height * 0.35)
            // How far a curve's handles reach to draw a quarter of an ellipse.
            let reach = 0.5523
            return Path { path in
                path.move(to: CGPoint(x: box.midX, y: box.minY))
                path.addCurve(
                    to: CGPoint(x: box.maxX, y: box.minY + head.height),
                    control1: CGPoint(x: box.midX + head.width * reach, y: box.minY),
                    control2: CGPoint(x: box.maxX, y: box.minY + head.height * (1 - reach)))
                path.addLine(to: CGPoint(x: box.maxX, y: box.maxY - foot.height))
                path.addCurve(
                    to: CGPoint(x: box.maxX - foot.width, y: box.maxY),
                    control1: CGPoint(x: box.maxX, y: box.maxY - foot.height * (1 - reach)),
                    control2: CGPoint(x: box.maxX - foot.width * (1 - reach), y: box.maxY))
                path.addLine(to: CGPoint(x: box.minX + foot.width, y: box.maxY))
                path.addCurve(
                    to: CGPoint(x: box.minX, y: box.maxY - foot.height),
                    control1: CGPoint(x: box.minX + foot.width * (1 - reach), y: box.maxY),
                    control2: CGPoint(x: box.minX, y: box.maxY - foot.height * (1 - reach)))
                path.addLine(to: CGPoint(x: box.minX, y: box.minY + head.height))
                path.addCurve(
                    to: CGPoint(x: box.midX, y: box.minY),
                    control1: CGPoint(x: box.minX, y: box.minY + head.height * (1 - reach)),
                    control2: CGPoint(x: box.midX - head.width * reach, y: box.minY))
            }
        }
    }
}
