import AVFoundation
import SwiftUI

/// The all-clear moment (spec F3): a bubble with Nudge in it grows over the whole screen and pops, Nudge drops and sits,
/// and "All clear" springs up over it. A tap anywhere ends it sooner. With Reduce Motion it's the last picture and its
/// words. The app fades it out when `onEnd` comes, and plays its haptic from `onStart`.
public struct AllClearFilm: View {
    public static let title = "All clear"
    static let line = "That's everyone for today."
    private typealias A = NudgeMotion.AllClear

    private enum Step: Int, Comparable {
        case waiting, swelling, filling, landed
        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    let still: Bool
    let onStart: () -> Void
    let onEnd: () -> Void
    @State private var step: Step
    @State private var player: AVPlayer?
    @State private var calls = FilmCalls()
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - still: only the last picture with its words (previews and pictures).
    ///   - onStart: the film is ready and the bubble starts to grow.
    ///   - onEnd: it's over, was tapped, or couldn't play.
    public init(still: Bool = false, onStart: @escaping () -> Void = {}, onEnd: @escaping () -> Void = {}) {
        self.still = still
        self.onStart = onStart
        self.onEnd = onEnd
        _step = State(initialValue: still ? .landed : .waiting)
    }

    private var dark: Bool { scheme == .dark }
    /// No film: its last picture.
    private var picture: Bool { still || reduceMotion }

    public var body: some View {
        GeometryReader { geo in
            // The film is 9 by 16: it fills the screen and loses its sides, as Nudge is in the middle.
            let width = max(geo.size.width, geo.size.height * 9 / 16)
            Group {
                if picture {
                    Image("all-clear", bundle: .module).resizable().opacity(step == .landed ? 1 : 0)
                } else if let player {
                    FilmLayer(player: player)
                        .mask { hole(height: width * 16 / 9) }
                        .scaleEffect(step == .waiting ? 0.02 : 1, anchor: FilmBubble.center)
                        .opacity(step == .waiting ? 0 : 1)
                }
            }
            .frame(width: width, height: width * 16 / 9)
            .frame(width: geo.size.width, height: geo.size.height)
            // Placed on the screen's width: the film is wider than the screen.
            .overlay {
                words(width: geo.size.width)
                    .position(x: geo.size.width / 2, y: geo.size.height * 0.3)
            }
        }
        .clipped()
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture(perform: end)
        .task { await play() }
        .onDisappear { player?.pause() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Self.title). \(Self.line)")
        .accessibilityHint("Tap to carry on")
        .accessibilityAddTraits(.isButton)
    }

    /// The bubble's own circle in the film, then wide enough to show all of it.
    private func hole(height: CGFloat) -> some View {
        let side = FilmBubble.diameter * height
        return Circle().frame(width: side, height: side)
            .scaleEffect(step >= .filling ? 7 : 1)
            .blur(radius: step >= .filling ? 24 : 0)
            .position(x: height * 9 / 16 * FilmBubble.center.x, y: height * FilmBubble.center.y)
    }

    private func words(width: CGFloat) -> some View {
        let up = step == .landed
        return VStack(spacing: 6) {
            HStack(spacing: 0) {
                ForEach(Array(Self.title.enumerated()), id: \.offset) { i, letter in
                    Text(String(letter))
                        .scaleEffect(x: up || picture ? 1 : 0.7, y: up || picture ? 1 : 0.3, anchor: .bottom)
                        .offset(y: up || picture ? 0 : 46)
                        .opacity(up ? 1 : 0)
                        .animation(picture ? nil : A.letter.delay(Double(i) * A.letterGap), value: up)
                }
            }
            .font(NudgeFont.display(min(82, 82 * width / 402), relativeTo: .largeTitle).weight(.heavy)).tracking(-2)
            // Sized to the screen's width already.
            .dynamicTypeSize(.large)
            Text(Self.line).font(NudgeFont.body(18, .regular, relativeTo: .body)).opacity(up ? 0.7 : 0)
                .animation(picture ? nil : .easeOut(duration: 0.35).delay(A.lineAfter), value: up)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        .foregroundStyle(NudgeColor.ink)
        .fixedSize()
    }

    private func start() {
        if calls.start() { onStart() }
    }

    /// A tap or the film's own end, whichever comes first. The film stays up while the app fades it.
    private func end() {
        if calls.end() { onEnd() }
    }

    /// Closing the screen cancels this, so nothing more plays after it's gone.
    private func play() async {
        guard !still else { return }
        if reduceMotion {
            start()
            withAnimation(.easeInOut(duration: A.fade)) { step = .landed }
            guard (try? await Task.sleep(for: .seconds(A.stillHold))) != nil else { return }
            return end()
        }
        guard let film = await Self.load(dark: dark) else {
            if !Task.isCancelled { end() }
            return
        }
        player = film.player
        do {
            // A turn for the first picture to be drawn before the bubble shows it.
            try await Task.sleep(for: .milliseconds(80))
            start()
            withAnimation(A.swell) { step = .swelling }
            try await Task.sleep(for: .seconds(A.fillsAt))
            withAnimation(.easeInOut(duration: A.fill)) { step = .filling }
            try await Task.sleep(for: .seconds(A.filmAt - A.fillsAt))
            film.player.playImmediately(atRate: Float(A.rate))
            try await Task.sleep(for: .seconds(A.wordsFilm / A.rate))
            step = .landed
            try await Task.sleep(for: .seconds((film.length - A.wordsFilm) / A.rate + A.stays))
        } catch { return }
        end()
    }

    /// The film for light or dark, ready to play; nil when it's missing or takes too long.
    private static func load(dark: Bool) async -> (player: AVPlayer, length: Double)? {
        guard
            let url = Bundle.module.url(forResource: dark ? "all-clear-dark" : "all-clear-light", withExtension: "mp4")
        else { return nil }
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.actionAtItemEnd = .pause
        player.allowsExternalPlayback = false
        let limit = ContinuousClock.now + .seconds(A.loadWithin)
        while item.status != .readyToPlay {
            guard item.status != .failed, .now < limit, (try? await Task.sleep(for: .milliseconds(16))) != nil
            else { return nil }
        }
        return (player, item.duration.seconds)
    }
}

/// Lets the film say it started and ended once each, and never that it started after it ended: a tap leaves the film
/// on screen while it fades, with its own timer still running.
public struct FilmCalls {
    private var started = false
    private var ended = false

    public init() {}

    public mutating func start() -> Bool {
        guard !started, !ended else { return false }
        started = true
        return true
    }

    public mutating func end() -> Bool {
        guard !ended else { return false }
        ended = true
        return true
    }
}

/// Where the bubble is in both films, as shares of the picture.
private enum FilmBubble {
    static let center = UnitPoint(x: 0.5, y: 0.427)
    static let diameter: CGFloat = 0.398
}

/// The film with nothing over it: no controls.
private struct FilmLayer: UIViewRepresentable {
    let player: AVPlayer

    final class Screen: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
    }

    func makeUIView(context: Context) -> Screen {
        let screen = Screen()
        screen.isUserInteractionEnabled = false
        (screen.layer as? AVPlayerLayer)?.videoGravity = .resize
        return screen
    }

    func updateUIView(_ screen: Screen, context: Context) { (screen.layer as? AVPlayerLayer)?.player = player }
}

/// The gallery's: its last picture, small; tap it to play the film.
struct AllClearFilmStates: View {
    @State private var playing = false

    var body: some View {
        Button {
            playing = true
        } label: {
            AllClearFilm(still: true).frame(width: 402, height: 874).scaleEffect(0.3)
                .frame(width: 402 * 0.3, height: 874 * 0.3)
        }
        .buttonStyle(.plain)
        .fullScreenCover(isPresented: $playing) {
            AllClearFilm { playing = false }.presentationBackground(.clear)
        }
    }
}

#Preview("All clear, light") { AllClearFilm {} }
#Preview("All clear, dark") { AllClearFilm {}.preferredColorScheme(.dark) }
#Preview("All clear, its last picture") { AllClearFilm(still: true) }
