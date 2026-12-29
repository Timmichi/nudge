import CoreGraphics
import NudgeUI
import Testing

@testable import Nudge

/// Today's four bubbles, one lifted and let go without dropping it on an action (Tim's recordings, 2026-12-15): nothing
/// changed, so every bubble goes back to where it was and stays still there (spec F3: "a still cluster"), all of it on
/// the board, under the day strip and above the tray.
struct BubbleLetGoTests {
    /// Tim's four, most important first: Go for a run, Basketball, Wish a happy birthday, Ask how the offer went.
    private let ids = ["run", "basketball", "birthday", "offer"]
    /// Their radii: on his phone (two one-line promises, a birthday with a note, a three-line nudge), and the sample
    /// Today's first four (Basketball, Go for a run, Wish a happy birthday, Ask about his new job), which rest pressed
    /// together, pushed off their spots.
    private static let sizes: [[CGFloat]] = [[80, 80, 98, 95], [89, 72, 99, 107]]
    /// The same two boards at the size bubbles are drawn since 2026-12-28: 14 pt round the words instead of 26, all at
    /// 88%. For the tests that measure where the words are.
    private static let drawnSizes = sizes.map { $0.map { ($0 - 26 + 14) * 0.88 } }
    /// 8 pt above the tray on the 478 pt board.
    private let floor: CGFloat = 470
    /// A ProMotion frame.
    private let frame = 1.0 / 120

    private func seconds(_ s: Double) -> Int { Int(s / frame) }

    /// The four resting on Today's spots.
    private func settled(_ sizes: [CGFloat]) -> BubblePhysics {
        var physics = BubblePhysics()
        physics.arrange(
            ids, on: TodayView.spots, entry: CGPoint(x: 482, y: 239), floor: floor,
            width: TodayView.board.width, inPlace: true)
        for (id, radius) in zip(ids, sizes) { physics.setRadius(radius, for: id) }
        for _ in 0..<seconds(4) { _ = physics.step(frame) }
        return physics
    }

    /// Lifts `id`, drags it to `point` over `drag` seconds, holds it there for `still` seconds, and lets go.
    private func letGo(
        _ id: String, at point: CGPoint, in physics: inout BubblePhysics, drag: Double = 0.5, still: Double = 0.5
    ) {
        physics.hold(id, radius: NudgeMotion.Hold.heldSize / 2)
        let start = physics.body(id)!.position
        let steps = seconds(drag)
        for i in 1...steps {
            let t = CGFloat(i) / CGFloat(steps)
            physics.heldPoint = CGPoint(x: start.x + (point.x - start.x) * t, y: start.y + (point.y - start.y) * t)
            _ = physics.step(frame)
        }
        for _ in 0..<seconds(still) { _ = physics.step(frame) }
        physics.hold(nil)
    }

    private func positions(_ physics: BubblePhysics) -> [String: CGPoint] {
        Dictionary(uniqueKeysWithValues: physics.bodies.map { ($0.id, $0.position) })
    }

    /// Breaks if the bubbles push each other on their way back: pressed together, they block each other and stop in
    /// new places, as in Tim's recording, where all four had moved after each hold. Let go anywhere, each bubble is back
    /// where it was within 3 s, give or take its float (twice that between two moments).
    @Test(
        arguments: sizes,
        [
            ("run", CGPoint(x: 300, y: 420)), ("birthday", CGPoint(x: 100, y: 400)),
            ("basketball", CGPoint(x: 300, y: 400)), ("offer", CGPoint(x: 100, y: 60)),
        ])
    func letGoWithNothingAnsweredEachGoesBackWhereItWas(sizes: [CGFloat], drop: (held: String, at: CGPoint)) {
        var physics = settled(sizes)
        let before = positions(physics)
        let float = hypot(NudgeMotion.Bubbles.floatHeight, NudgeMotion.Bubbles.floatWidth)
        letGo(drop.held, at: drop.at, in: &physics)
        for _ in 0..<seconds(3) { _ = physics.step(frame) }
        for (id, now) in positions(physics) {
            let was = before[id]!
            #expect(
                hypot(now.x - was.x, now.y - was.y) <= 2 * float + 0.5,
                "\(id) moved from \(was) to \(now)")
        }
    }

    /// Breaks if bubbles back home still count as on their way (from /code-review): until they don't, nothing keeps them
    /// apart, and they float through each other. All are home within 1.5 s, before `homeBy` gives up on them.
    @Test(arguments: sizes)
    func letGoTheyAreSoonHome(sizes: [CGFloat]) {
        var physics = settled(sizes)
        letGo("run", at: CGPoint(x: 300, y: 420), in: &physics)
        for _ in 0..<seconds(1.5) { _ = physics.step(frame) }
        #expect(physics.homes.isEmpty)
    }

    /// Breaks if bubbles can stop pressed into each other, the push and the pull home undoing each other every frame:
    /// they shake instead of resting (Tim's second recording). After a let go and 3 s to settle, for the next 2 s: no
    /// bubble moves faster than its float does (`busySpeed`), no two overlap more than the soft touch they rest at
    /// (`pushTo`), and every one stays clear of the day strip above the board and the tray below.
    @Test(arguments: sizes)
    func afterALetGoTheyRestStillAndApart(sizes: [CGFloat]) {
        var physics = settled(sizes)
        letGo("run", at: CGPoint(x: 300, y: 420), in: &physics)
        for _ in 0..<seconds(3) { _ = physics.step(frame) }
        var last = positions(physics)
        var fastest: CGFloat = 0
        for _ in 0..<seconds(2) {
            _ = physics.step(frame)
            let now = positions(physics)
            for (id, p) in now { fastest = max(fastest, hypot(p.x - last[id]!.x, p.y - last[id]!.y) / CGFloat(frame)) }
            last = now
        }
        #expect(fastest <= NudgeMotion.Bubbles.busySpeed, "fastest \(fastest) pt a second")
        let bodies = physics.bodies
        for (i, a) in bodies.enumerated() {
            #expect(a.position.y - a.radius >= -0.01, "\(a.id) under the day strip")
            #expect(a.position.y + a.radius <= floor + 0.01, "\(a.id) over the tray")
            for b in bodies[(i + 1)...] {
                let apart = hypot(a.position.x - b.position.x, a.position.y - b.position.y)
                #expect(apart >= (a.radius + b.radius) * NudgeMotion.Bubbles.pushTo - 0.5, "\(a.id) into \(b.id)")
            }
        }
    }

    /// Breaks if the float can't be seen (Tim, 2026-12-28: "so static and unmoving"), if bubbles bob in step, or if two
    /// that touch stop and start each other. Four small ones with room all round, then the two boards above, for 14 s.
    @Test(arguments: [[50, 50, 50, 50]] + sizes)
    func theyFloatInViewEachInItsOwnTimeAndNeverKick(sizes: [CGFloat]) {
        var physics = settled(sizes)
        var last = physics.bodies
        var paths = last.map { [$0.position] }
        for _ in 0..<seconds(14) {
            _ = physics.step(frame)
            for (i, b) in physics.bodies.enumerated() {
                let kick = hypot(b.velocity.dx - last[i].velocity.dx, b.velocity.dy - last[i].velocity.dy)
                #expect(kick < 3, "\(b.id) kicked by \(kick) pt a second")
                paths[i].append(b.position)
            }
            last = physics.bodies
        }
        guard sizes == [50, 50, 50, 50] else { return }
        for path in paths {
            #expect(path.map(\.y).max()! - path.map(\.y).min()! >= 14)
            #expect(path.map(\.x).max()! - path.map(\.x).min()! >= 6)
        }
        let highest = paths.map { path in path.indices.min { path[$0].y < path[$1].y } }
        #expect(Set(highest).count == 4)
    }

    /// Breaks if a neighbour is back at full strength while the bubble gliding home is still over it, so both bubbles'
    /// words are read through each other (Tim's recording, 2026-12-27). It may not go faint a second time either: that
    /// would flicker. Each bubble let go all over the board, from its corners to under the tray.
    @Test(arguments: drawnSizes)
    func noWordsAreReadThroughTheBubbleGlidingHome(sizes: [CGFloat]) {
        let rested = settled(sizes)
        var passed = 0
        for held in ids {
            for x in stride(from: CGFloat(40), through: 360, by: 80) {
                for y in stride(from: CGFloat(40), through: 560, by: 80) {
                    var physics = rested
                    letGo(held, at: CGPoint(x: x, y: y), in: &physics)
                    var back: Set<String> = []
                    for _ in 0..<seconds(3) {
                        _ = physics.step(frame)
                        for other in ids where other != held {
                            let faint = physics.isFaint(other)
                            #expect(!(faint && back.contains(other)), "\(other) goes faint again")
                            if !faint { back.insert(other) }
                            guard wordsOverlap(held, other, in: physics) else { continue }
                            passed += 1
                            #expect(faint, "\(held) let go at \(x), \(y) is over \(other)'s words")
                        }
                    }
                    #expect(back.count == 3, "Every other bubble comes back: \(back)")
                }
            }
        }
        #expect(passed > 0, "Some of these have to pass over another bubble's words")
    }

    /// Breaks if the bubbles below come back early because one of them is headed for a new spot, not back where it was: the
    /// one let go changed its words (a nudge made a promise), or it was lifted and flicked just after another one's words
    /// changed, so they were all still moving.
    @Test(arguments: drawnSizes, [true, false])
    func noWordsAreReadThroughItWhenItsSpotIsNew(sizes: [CGFloat], newWords: Bool) {
        var moving = settled(sizes)
        if !newWords {
            moving.setRadius(sizes[1] - 14, for: ids[1])
            for _ in 0..<seconds(0.1) { _ = moving.step(frame) }
        }
        var passed = 0
        for held in ids where newWords || held != ids[1] {
            for x in stride(from: CGFloat(40), through: 360, by: 80) {
                for y in stride(from: CGFloat(40), through: 560, by: 80) {
                    var physics = moving
                    letGo(
                        held, at: CGPoint(x: x, y: y), in: &physics, drag: newWords ? 0.5 : 0.25,
                        still: newWords ? 0.5 : 0)
                    for i in 0..<seconds(3) {
                        if newWords, i == seconds(0.1) {
                            physics.setRadius(physics.body(held)!.radius + 10, for: held)
                        }
                        _ = physics.step(frame)
                        for other in ids where other != held && wordsOverlap(held, other, in: physics) {
                            passed += 1
                            #expect(physics.isFaint(other), "\(held) let go at \(x), \(y) is over \(other)'s words")
                        }
                    }
                    #expect(!ids.contains { physics.isFaint($0) }, "They all come back")
                }
            }
        }
        #expect(passed > 0, "Some of these have to pass over another bubble's words")
    }

    /// Whether the circles two bubbles' words sit in overlap, as drawn.
    private func wordsOverlap(_ one: String, _ other: String, in physics: BubblePhysics) -> Bool {
        let (a, b) = (physics.body(one)!, physics.body(other)!)
        let words = (a.radius - BubbleView.margin) * a.scale + (b.radius - BubbleView.margin) * b.scale
        return hypot(a.position.x - b.position.x, a.position.y - b.position.y) < words
    }
}
