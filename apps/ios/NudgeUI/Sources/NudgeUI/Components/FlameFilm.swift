import AVFoundation
import SwiftUI

/// The film of the flame dying beside a sad Nudge: it plays once, with no sound, and stays on its last picture. With Reduce
/// Motion on it's that last picture from the start. Its background is `FlameScreenColor.night` as it falls behind it on
/// `FlameScreen`: change those colours, its place or its size, and the film has to be made again.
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
        // The picture's background is the screen's own night, and its edges fade too, so no box shows around Nudge.
        .mask { Self.fade(.leading, .trailing) }
        .mask { Self.fade(.top, .bottom) }
        .accessibilityHidden(true)
    }

    private static func fade(_ start: UnitPoint, _ end: UnitPoint) -> LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0), .init(color: .black, location: 0.06),
                .init(color: .black, location: 0.94), .init(color: .clear, location: 1),
            ], startPoint: start, endPoint: end)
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
