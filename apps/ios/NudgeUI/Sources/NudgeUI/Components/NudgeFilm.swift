import AVFoundation
import SwiftUI

/// Nudge moving, with nothing behind it (specs/019-first-setup, "Nudge and the light"). It repeats `rest` until there's a
/// `trick`, which plays once and is then set back to nil. With Reduce Motion on it's a still picture.
public struct NudgeFilm: View {
    public enum Move: String, CaseIterable, Sendable {
        case idle, listen, joy, spark, dance, doze

        var film: URL? { Bundle.module.url(forResource: "nudge-\(rawValue)", withExtension: "mov") }
        var picture: String { self == .listen ? "nudge-film-listen" : "nudge-film-stand" }
    }

    /// The longest a trick lasts, in seconds: as a still picture, and as a film (doze takes 12.3). A film ends by itself,
    /// unless iOS can't play it.
    private static let stillTrick = 1.4, longestTrick = 15.0
    /// Each film has room around Nudge, as shares of its own height: wide, tall, and below its feet.
    private static let film = CGSize(width: 285.0 / 260, height: 380.0 / 260), belowFeet = 19.0 / 260
    private static let width = 200.0 / 260

    /// Where Nudge itself is in a film that fills `frame`.
    fileprivate static func nudge(in frame: CGRect) -> CGRect {
        let height = frame.height / film.height
        return CGRect(
            x: frame.midX - height * width / 2, y: frame.maxY - height * (1 + belowFeet), width: height * width,
            height: height)
    }

    let rest: Move
    @Binding var trick: Move?
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.artMoment) private var moment

    /// - Parameter height: how tall Nudge stands. Its feet are on the view's bottom edge; its films reach past the sides.
    public init(_ rest: Move, trick: Binding<Move?> = .constant(nil), height: CGFloat) {
        self.rest = rest
        _trick = trick
        self.height = height
    }

    private var isStill: Bool { reduceMotion || moment != nil }

    public var body: some View {
        let playing = trick
        Group {
            if isStill {
                Image((trick ?? rest).picture, bundle: .module).resizable().scaledToFit()
                    .frame(maxHeight: .infinity, alignment: .bottom)
            } else {
                // A new trick can be asked for just as the last one ends: that one stays.
                Films(move: trick ?? rest, repeats: trick == nil) { if trick == playing { trick = nil } }
                    .frame(width: height * Self.film.width, height: height * Self.film.height)
                    .offset(y: height * Self.belowFeet)
            }
        }
        .frame(width: height * Self.width, height: height, alignment: .bottom)
        .task(id: trick) {
            let most = isStill ? Self.stillTrick : Self.longestTrick
            guard trick != nil, (try? await Task.sleep(for: .seconds(most))) != nil else { return }
            trick = nil
        }
        .accessibilityElement()
        .accessibilityLabel("Nudge")
        .accessibilityAddTraits(.isImage)
    }
}

private struct Films: UIViewRepresentable {
    let move: NudgeFilm.Move
    let repeats: Bool
    let onEnd: () -> Void

    func makeUIView(context: Context) -> Screen { Screen(picture: move.picture) }

    func updateUIView(_ screen: Screen, context: Context) {
        screen.onEnd = onEnd
        screen.show(move, repeats: repeats)
    }

    static func dismantleUIView(_ screen: Screen, coordinator: ()) { screen.film?.player?.pause() }

    final class Screen: UIView {
        var onEnd: () -> Void = {}
        /// The newest one. An older one stays under it until it has faded in.
        private(set) var film: Film?
        /// Nudge standing still, until the first film has loaded.
        private let still = CALayer()

        init(picture: String) {
            super.init(frame: .zero)
            still.contents = UIImage(named: picture, in: .module, with: nil)?.cgImage
            still.contentsGravity = .resizeAspect
            layer.addSublayer(still)
            isUserInteractionEnabled = false
            // iOS pauses films when you leave the app and doesn't start them again.
            NotificationCenter.default.addObserver(
                self, selector: #selector(playOn), name: UIApplication.willEnterForegroundNotification, object: nil)
        }

        required init?(coder: NSCoder) { nil }

        @objc private func playOn() { film?.player?.play() }

        func show(_ move: NudgeFilm.Move, repeats: Bool) {
            guard film?.move != move || film?.repeats != repeats, let url = move.film else { return }
            let new = Film(move, url: url, repeats: repeats)
            film = new
            new.frame = bounds
            new.opacity = 0
            layer.addSublayer(new)
            new.whenReady { [weak self, weak new] in
                guard let self, let new, film === new else { return }
                fadeIn(new)
            }
            guard !repeats else { return }
            new.whenOver { [weak self, weak new] in
                guard let self, let new, film === new else { return }
                onEnd()
            }
        }

        /// Over the one before, so Nudge never jumps from pose to pose. It plays once it has faded in: some moves are off
        /// the ground at once, and you'd see two Nudges.
        private func fadeIn(_ new: Film) {
            let old = (layer.sublayers ?? []).filter { $0 !== new }
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.12)
            CATransaction.setCompletionBlock {
                for layer in old { layer.removeFromSuperlayer() }
                new.player?.play()
            }
            new.opacity = 1
            CATransaction.commit()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for film in layer.sublayers ?? [] { film.frame = bounds }
            still.frame = NudgeFilm.nudge(in: bounds)
            CATransaction.commit()
        }
    }

    final class Film: AVPlayerLayer {
        let move: NudgeFilm.Move?
        let repeats: Bool
        private var looper: AVPlayerLooper?
        private var ready: NSKeyValueObservation?
        private var over: Task<Void, Never>?

        init(_ move: NudgeFilm.Move, url: URL, repeats: Bool) {
            self.move = move
            self.repeats = repeats
            super.init()
            let item = AVPlayerItem(url: url)
            let player: AVPlayer
            if repeats {
                let queue = AVQueuePlayer()
                looper = AVPlayerLooper(player: queue, templateItem: item)
                player = queue
            } else {
                player = AVPlayer(playerItem: item)
                player.actionAtItemEnd = .pause
            }
            player.isMuted = true
            // A film that repeats would keep the phone from locking.
            player.preventsDisplaySleepDuringVideoPlayback = false
            player.allowsExternalPlayback = false
            self.player = player
            isOpaque = false
            pixelBufferAttributes = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        }

        /// Core Animation's own copies, made while it animates.
        override init(layer: Any) {
            move = nil
            repeats = false
            super.init(layer: layer)
        }

        required init?(coder: NSCoder) { nil }

        deinit { over?.cancel() }

        func whenReady(_ show: @escaping @MainActor () -> Void) {
            ready = observe(\.isReadyForDisplay, options: .initial) { film, _ in
                guard film.isReadyForDisplay else { return }
                Task { @MainActor in show() }
            }
        }

        func whenOver(_ end: @escaping @MainActor () -> Void) {
            guard let item = player?.currentItem else { return }
            let ended = NotificationCenter.default.notifications(
                named: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            over = Task { @MainActor in
                for await _ in ended.map({ _ in }) { return end() }
            }
        }
    }
}

/// The gallery's: tap Nudge for its next move.
struct NudgeFilmStates: View {
    @State private var trick: NudgeFilm.Move?
    @State private var next = 0
    private let tricks: [NudgeFilm.Move] = [.joy, .spark, .dance, .doze]

    var body: some View {
        HStack(alignment: .bottom, spacing: NudgeSpace.xxl) {
            Button {
                trick = tricks[next % tricks.count]
                next += 1
            } label: {
                NudgeFilm(.idle, trick: $trick, height: 160)
            }
            .buttonStyle(.plain)
            NudgeFilm(.listen, height: 96)
        }
        .padding(.top, NudgeSpace.xxl * 2)
        .frame(maxWidth: .infinity)
    }
}

#Preview("Nudge, moving") { NudgeFilmStates().nudgeSky() }
#Preview("Nudge, still") { NudgeFilmStates().environment(\.artMoment, 0).nudgeSky() }
