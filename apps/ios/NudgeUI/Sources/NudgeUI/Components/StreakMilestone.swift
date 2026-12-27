import SwiftUI

/// The full screen when the streak gives the flame a new colour, at 7, 30, 100 and 365 days (specs/008-stars-streak;
/// frames `Moment/streak milestone · 1 · day 29`, `· 2 · rolls to 30`, `· 3 · gold`, and the explore board's 7, 100 and
/// 365). It starts dark, with the flame you had and its embers; the number rolls up as the new colour swirls in, with
/// one strong haptic; then the new colour fills the screen. A tap anywhere carries on. Reduce Motion shows the end.
public struct StreakMilestone: View {
    public enum Step: CaseIterable, Sendable { case before, rolling, after }

    /// The streak's days on which the flame takes a new colour.
    public nonisolated static func at(_ days: Int) -> Bool { [7, 30, 100, 365].contains(days) }

    let days: Int
    let dayName: String?
    let plays: Bool
    let onCarryOn: () -> Void
    @State private var step: Step
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - days: the streak now, one of `at`'s days.
    ///   - dayName: the day that did it under the old rules, "Monday"; nil for a flame that grows while nobody is late
    ///     (spec 008), which has no day to name.
    ///   - step: one step, still (previews and pictures); nil plays all three.
    public init(days: Int, dayName: String? = nil, step: Step? = nil, onCarryOn: @escaping () -> Void = {}) {
        self.days = days
        self.dayName = dayName
        self.plays = step == nil
        self.onCarryOn = onCarryOn
        _step = State(initialValue: step ?? .before)
    }

    private var was: StreakFlame.Tier { .init(days: days - 1) }
    private var now: StreakFlame.Tier { .init(days: days) }
    private var line: String {
        (dayName.map { "\($0) cleared. " } ?? "") + "Your flame is \(now.name) now."
    }
    private var label: String { dayName == nil ? "day flame" : "days showing up" }

    public var body: some View {
        GeometryReader { geo in
            // Laid out as on the board's 402 by 874 screen, heights scaled to this one.
            let y = { (board: CGFloat) in board / 874 * geo.size.height }
            let mid = geo.size.width / 2
            ZStack {
                if step == .after {
                    after(y: y, mid: mid).transition(.opacity)
                } else {
                    night(y: y, mid: mid)
                }
            }
        }
        .clipped()
        .ignoresSafeArea()
        // Laid out at the board's places: larger text sizes grow it only so far, so nothing runs into the next line.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .contentShape(Rectangle())
        .onTapGesture(perform: onCarryOn)
        .sensoryFeedback(.impact(weight: .heavy), trigger: step) { _, now in now == .rolling }
        .task {
            guard plays else { return }
            guard !reduceMotion else {
                step = .after
                return
            }
            // A tap closes the screen, which cancels this: nothing more plays, and no haptic after it's gone.
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            withAnimation(.smooth(duration: 0.8)) { step = .rolling }
            do { try await Task.sleep(for: .seconds(1.6)) } catch { return }
            withAnimation(.easeInOut(duration: 0.6)) { step = .after }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(days) \(label). \(line)")
        .accessibilityHint("Tap to carry on")
        .accessibilityAddTraits(.isButton)
    }

    /// Steps 1 and 2: the old flame and its embers, then the swirl, the new flame and the number rolling up.
    private func night(y: (CGFloat) -> CGFloat, mid: CGFloat) -> some View {
        let rolling = step == .rolling
        return ZStack {
            RadialGradient(
                stops: [
                    .init(color: MilestoneColor.night[0], location: 0),
                    .init(color: MilestoneColor.night[1], location: 0.7),
                    .init(color: MilestoneColor.night[2], location: 1),
                ], center: UnitPoint(x: 0.5, y: 0.38), startRadius: 0, endRadius: y(874) * 0.75)
            Specks(color: was.spark, count: 40, size: 2.5, speed: 0.05)
            if rolling {
                Swirl(color: now.spark).frame(width: 500, height: 500).position(x: mid, y: y(300)).transition(.opacity)
            }
            flame(was, 200).position(x: mid, y: y(300)).opacity(rolling ? 0 : 1)
            flame(now, 210).position(x: mid, y: y(297)).opacity(rolling ? 1 : 0).scaleEffect(rolling ? 1 : 0.9)
            if rolling {
                number("\(days - 1)", 60).foregroundStyle(.white.opacity(0.2)).position(x: mid, y: y(454))
                    .transition(.opacity)
            }
            number("\(days - (rolling ? 0 : 1))", 132).foregroundStyle(.white)
                .contentTransition(.numericText(value: Double(days)))
                .position(x: mid, y: y(rolling ? 549 : 519))
            Text(label).font(NudgeFont.body(20, .semibold, relativeTo: .title3))
                .foregroundStyle(.white.opacity(0.6)).position(x: mid, y: y(625)).opacity(rolling ? 0 : 1)
        }
    }

    /// Step 3: the new colour fills the screen.
    private func after(y: (CGFloat) -> CGFloat, mid: CGFloat) -> some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: now.fill[0], location: 0), .init(color: now.fill[1], location: 0.45),
                    .init(color: now.fill[2], location: 1),
                ], startPoint: .top, endPoint: .bottom)
            Rays(center: UnitPoint(x: 0.5, y: 0.32))
            Specks(color: .white, count: 30, size: 2, speed: 0.02)
            flame(now, 170).position(x: mid, y: y(235))
            number("\(days)", 190).tracking(-6).foregroundStyle(now.words).position(x: mid, y: y(432))
            Group {
                // One stack, so the line wrapping on a narrow phone pushes down rather than over the label.
                VStack(spacing: 4) {
                    Text(label).font(NudgeFont.body(22, .bold, relativeTo: .title2))
                        .foregroundStyle(now.words.opacity(0.8))
                    Text(line).font(NudgeFont.body(17, .regular, relativeTo: .body))
                        .foregroundStyle(now.words.opacity(0.6)).lineLimit(2).minimumScaleFactor(0.8)
                }
                .padding(.horizontal, NudgeSpace.xxl).position(x: mid, y: y(577))
                Image("nudge-waving", bundle: .module).resizable().scaledToFit().frame(width: 120, height: 170)
                    .position(x: mid, y: y(713))
                Text("Tap to carry on").font(NudgeFont.body(15, .semibold, relativeTo: .subheadline))
                    .foregroundStyle(now.words.opacity(0.5)).position(x: mid, y: y(822))
            }
            .multilineTextAlignment(.center)
        }
    }

    private func flame(_ tier: StreakFlame.Tier, _ side: CGFloat) -> some View {
        Image(tier.image, bundle: .module).resizable().scaledToFit().frame(width: side, height: side)
            .shadow(color: tier.glow.opacity(0.5), radius: side * 0.15)
    }

    private func number(_ words: String, _ size: CGFloat) -> some View {
        Text(words).font(NudgeFont.display(size, relativeTo: .largeTitle).weight(.heavy)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.5)
    }
}

/// Small dots drifting slowly up: the embers on the dark steps, the sparkles on the last. Still with Reduce Motion, or
/// off screen.
private struct Specks: View {
    let color: Color
    let count: Int
    let size: CGFloat
    /// Screen heights a second.
    let speed: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tabShown) private var shown

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || !shown)) { timeline in
            let time = reduceMotion || !shown ? 0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, area in
                for i in 0..<count {
                    let x = Self.spread(i, 1) * area.width
                    let rise = (Self.spread(i, 2) + time * speed * (0.5 + Self.spread(i, 3))).truncatingRemainder(
                        dividingBy: 1)
                    let y = (1 - rise) * area.height
                    let side = size * (0.6 + Self.spread(i, 4))
                    let dot = CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side)
                    context.fill(Path(ellipseIn: dot), with: .color(color.opacity(0.35 + 0.6 * Self.spread(i, 5))))
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// The same number from 0 to 1 for each dot and use, so the dots sit in the same places every time.
    static func spread(_ i: Int, _ use: Int) -> Double {
        let n = sin(Double(i) * 12.9898 + Double(use) * 78.233) * 43_758.5453
        return n - n.rounded(.down)
    }
}

/// Soft white rays from a point behind the flame and the number, turning slowly, with a glow where they start.
private struct Rays: View {
    let center: UnitPoint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tabShown) private var shown

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || !shown)) { timeline in
            let turn = reduceMotion || !shown ? 0 : timeline.date.timeIntervalSinceReferenceDate * 0.05
            Canvas { context, area in
                let from = CGPoint(x: center.x * area.width, y: center.y * area.height)
                let reach = hypot(area.width, area.height)
                for i in 0..<28 {
                    let angle = turn + Double(i) / 28 * 2 * .pi
                    var ray = Path()
                    ray.move(to: from)
                    ray.addArc(
                        center: from, radius: reach, startAngle: .radians(angle - 0.035),
                        endAngle: .radians(angle + 0.035), clockwise: false)
                    ray.closeSubpath()
                    context.fill(
                        ray,
                        with: .radialGradient(
                            Gradient(colors: [.white.opacity(0.5), .white.opacity(0)]), center: from, startRadius: 0,
                            endRadius: reach * 0.55))
                }
                let glow = CGRect(x: from.x - 170, y: from.y - 170, width: 340, height: 340)
                context.fill(
                    Path(ellipseIn: glow),
                    with: .radialGradient(
                        Gradient(colors: [.white.opacity(0.6), .white.opacity(0)]), center: from, startRadius: 0,
                        endRadius: 170))
            }
        }
        .allowsHitTesting(false)
    }
}

/// The new colour swirling in round the flame as it changes: soft arms turning round its middle.
private struct Swirl: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tabShown) private var shown

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || !shown)) { timeline in
            let turn = reduceMotion || !shown ? 0 : timeline.date.timeIntervalSinceReferenceDate * 1.5
            Canvas { context, area in
                let middle = CGPoint(x: area.width / 2, y: area.height / 2)
                context.addFilter(.blur(radius: 14))
                for arm in 0..<5 {
                    let start = turn + Double(arm) / 5 * 2 * .pi
                    var path = Path()
                    for step in 0...24 {
                        let along = Double(step) / 24
                        let angle = start + along * 1.4
                        let radius = area.width * (0.2 + 0.2 * along)
                        let point = CGPoint(x: middle.x + cos(angle) * radius, y: middle.y + sin(angle) * radius)
                        if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    context.stroke(
                        path, with: .color(color.opacity(0.9)), style: StrokeStyle(lineWidth: 24, lineCap: .round))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Every step of the milestone screen, for the gallery and the pictures: gold's three steps (day 30), then the last
/// step for orange (7), blue (100) and violet (365), each a phone screen drawn small.
public struct StreakMilestoneStates: View {
    public init() {}

    public var body: some View {
        let shown: [(Int, StreakMilestone.Step)] = [
            (30, .before), (30, .rolling), (30, .after), (7, .after), (100, .after), (365, .after),
        ]
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: NudgeSpace.m) {
            ForEach(shown.indices, id: \.self) { i in
                StreakMilestone(days: shown[i].0, dayName: "Monday", step: shown[i].1)
                    .frame(width: 402, height: 874)
                    .scaleEffect(0.42)
                    .frame(width: 402 * 0.42, height: 874 * 0.42)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            }
        }
    }
}

#Preview("Plays, day 30") {
    StreakMilestone(days: 30, dayName: "Monday")
}

#Preview("Every step") {
    ScrollView { StreakMilestoneStates().padding() }
}
