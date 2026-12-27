import AVFoundation
import SwiftUI

/// The film of the flame dying beside a sad Nudge: it plays once, with no sound, and stays on its last picture. With Reduce
/// Motion on it's that last picture from the start.
struct FlameFilm: View {
    /// When the flame dies, counting the moment the film takes to load.
    static let diesAt = 2.5
    let side: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.artMoment) private var moment

    var body: some View {
        Group {
            if reduceMotion || moment != nil {
                Image("nudge-flame-out", bundle: .module).resizable().scaledToFit()
            } else {
                Film()
            }
        }
        .frame(width: side, height: side)
        // Its edges fade into the night behind it; Nudge sits close to the left one.
        .mask { Self.fade([0, 0.035, 0.86, 1], .leading, .trailing) }
        .mask { Self.fade([0, 0.1, 0.89, 1], .top, .bottom) }
        // Nudge's shadow runs off the bottom left corner.
        .mask {
            RadialGradient(
                colors: [.clear, .black], center: .bottomLeading, startRadius: 0.12 * side, endRadius: 0.3 * side)
        }
        // The film cuts Nudge's shadow off at its left edge, so this carries it on to a soft end.
        .background {
            Ellipse().fill(.black.opacity(0.32)).frame(width: 0.24 * side, height: 0.1 * side)
                .blur(radius: 0.018 * side).position(x: 0.05 * side, y: 0.773 * side)
        }
        .accessibilityHidden(true)
    }

    private static func fade(_ stops: [CGFloat], _ start: UnitPoint, _ end: UnitPoint) -> LinearGradient {
        let colors: [Color] = [.clear, .black, .black, .clear]
        return LinearGradient(
            stops: zip(colors, stops).map { .init(color: $0, location: $1) }, startPoint: start, endPoint: end)
    }
}

private struct Film: UIViewRepresentable {
    func makeUIView(context: Context) -> Screen { Screen() }
    func updateUIView(_ screen: Screen, context: Context) {}

    final class Screen: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        private var ready: NSKeyValueObservation?

        init() {
            super.init(frame: .zero)
            alpha = 0
            guard let film = Bundle.module.url(forResource: "flame-going-out", withExtension: "mp4"),
                let layer = layer as? AVPlayerLayer
            else { return }
            let player = AVPlayer(url: film)
            player.isMuted = true
            player.actionAtItemEnd = .pause
            layer.player = player
            // Fades in with its first picture, so Nudge doesn't pop onto an empty screen.
            ready = layer.observe(\.isReadyForDisplay) { [weak self] layer, _ in
                guard layer.isReadyForDisplay else { return }
                Task { @MainActor in
                    UIView.animate(withDuration: 0.3) { self?.alpha = 1 }
                    player.play()
                }
            }
        }

        required init?(coder: NSCoder) { nil }
    }
}
