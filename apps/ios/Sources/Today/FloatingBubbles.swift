import NudgeUI
import QuartzCore
import SwiftUI

/// Today's bubbles on the board, each where `BubblePhysics` has it this frame: drifting to its spot, bobbing there,
/// nudging its neighbours out of the way, and moving to the nearest open spot when another leaves (spec F3). With
/// Reduce Motion on they sit still on their spots.
struct FloatingBubbles: View {
    /// The bubbles in view, most important first, one per spot.
    let bubbles: [Bubble]
    /// Each spot's centre on the board, most prominent first.
    let spots: [CGPoint]
    /// The board's size in its own points, and how much it's scaled to fit the screen.
    let board: CGSize
    let scale: CGFloat
    var onOpen: ((String) -> Void)?

    @State private var motion = BubbleMotion()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(bubbles) { bubble in
                let node = motion.physics.body(bubble.id)
                let position = node?.position ?? .zero
                Group {
                    if let onOpen {
                        Button {
                            onOpen(bubble.id)
                        } label: {
                            BubbleView(bubble)
                        }.buttonStyle(.plain)
                    } else {
                        BubbleView(bubble)
                    }
                }
                // Its laid-out width, before the board's scale: what it pushes the others away with.
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.width
                } action: {
                    motion.setRadius($0 / 2, for: bubble.id)
                }
                .scaleEffect(scale * (node?.scale ?? 1)).opacity(node?.opacity ?? 0)
                .position(x: position.x * scale, y: position.y * scale)
            }
        }
        .onChange(of: bubbles.map(\.id), initial: true) { _, ids in
            // A new bubble counts as coming in from off the right edge, at half height.
            motion.arrange(ids, on: spots, entry: CGPoint(x: board.width * 1.2, y: board.height / 2))
        }
        .onChange(of: reduceMotion, initial: true) { _, on in motion.setStill(on) }
        .onAppear { motion.start() }
        .onDisappear { motion.stop() }
    }
}

/// Runs `BubblePhysics` once a frame while Today shows: at up to 120 fps while bubbles move, 30 fps while they only
/// float, and not at all while nothing moves (Reduce Motion).
@MainActor @Observable final class BubbleMotion: NSObject {
    private(set) var physics = BubblePhysics()
    @ObservationIgnored private var link: CADisplayLink?

    func start() {
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// The display link holds on to this object until it's invalidated, so leaving Today must stop it.
    func stop() {
        link?.invalidate()
        link = nil
    }

    func arrange(_ ids: [String], on spots: [CGPoint], entry: CGPoint) {
        physics.arrange(ids, on: spots, entry: entry)
        wake()
    }

    func setRadius(_ radius: CGFloat, for id: String) {
        physics.setRadius(radius, for: id)
        wake()
    }

    func setStill(_ still: Bool) {
        physics.still = still
        wake()
    }

    private func wake() { link?.isPaused = false }

    @objc private func tick(_ link: CADisplayLink) {
        // One frame's time, never more than a 30 fps frame, so a slow frame doesn't make a jump.
        let pace = physics.step(min(link.targetTimestamp - link.timestamp, 1.0 / 30))
        let range =
            switch pace {
            case .full: CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            case .float, .none: CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)
            }
        if link.preferredFrameRateRange != range { link.preferredFrameRateRange = range }
        link.isPaused = pace == .none
    }
}
