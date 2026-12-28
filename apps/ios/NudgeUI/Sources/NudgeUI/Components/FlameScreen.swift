import SwiftUI

/// The flame's own full screens (specs/008-stars-streak; board `CFrlT`): on the last day to catch up, once it's saved, and
/// when it goes out. They look the same in light and dark. Reduce Motion shows still pictures.
public struct FlameScreen: View {
    public enum Kind: Hashable, Sendable {
        /// The third late day, with this month's save still there. `days` is the flame's number.
        case goingOut(days: Int)
        case saved(days: Int)
        case out
    }

    let kind: Kind
    let line: String
    let button: String
    let onCatchUp: () -> Void
    let onClose: () -> Void
    /// The words on the film's screen wait for the flame to die; the saved one's halo lights up.
    @State private var arrived: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    /// - Parameters:
    ///   - line: what to do, or when the next save is: "Catch up with Leo today and it stays at 22."
    ///   - button: "Catch up with Leo". The saved screen has no buttons; a tap anywhere closes it.
    ///   - arrived: true draws the end at once (pictures).
    public init(
        _ kind: Kind, line: String, button: String = "Catch up", arrived: Bool = false,
        onCatchUp: @escaping () -> Void = {}, onClose: @escaping () -> Void = {}
    ) {
        self.kind = kind
        self.line = line
        self.button = button
        self.onCatchUp = onCatchUp
        self.onClose = onClose
        _arrived = State(initialValue: arrived)
    }

    public var body: some View {
        GeometryReader { geo in
            // Laid out as on the board's 402 by 874 screen, everything scaled to this one.
            let k = min(geo.size.height / 874, geo.size.width / 402)
            let at = { (x: CGFloat, y: CGFloat) in
                CGPoint(x: geo.size.width / 2 + x * k, y: y / 874 * geo.size.height)
            }
            switch kind {
            case .goingOut(let days): night(k, at) { trying(days: days, k, at) }
            case .out: night(k, at) { FlameFilm(side: 399.4 * k).position(at(0, 303)) }
            case .saved(let days): saved(days: days, k, at)
            }
        }
        .ignoresSafeArea()
        // The clock would be black on the night sky in light mode.
        .statusBarHidden()
        // Laid out at the board's places: larger text sizes grow it only so far, so the words stay above the buttons.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .task {
            guard !arrived else { return }
            if !reduceMotion {
                // A tap closes the screen, which cancels this.
                do { try await Task.sleep(for: .seconds(kind == .out ? FlameFilm.diesAt : 0.4)) } catch { return }
            }
            withAnimation(.easeOut(duration: reduceMotion ? 0 : 0.8)) { arrived = true }
        }
    }

    // MARK: Going out, and out

    private func night(
        _ k: CGFloat, _ at: (CGFloat, CGFloat) -> CGPoint, @ViewBuilder picture: () -> some View
    ) -> some View {
        ZStack(alignment: .top) {
            LinearGradient(
                stops: [
                    .init(color: FlameScreenColor.night[0], location: 0),
                    .init(color: FlameScreenColor.night[1], location: 0.35),
                    .init(color: FlameScreenColor.night[2], location: 1),
                ], startPoint: .top, endPoint: .bottom)
            picture()
            VStack(spacing: 0) {
                // The words start at the board's place, and higher when they need the room.
                Color.clear.frame(maxHeight: at(0, 500).y).layoutPriority(1)
                words(k).fixedSize(horizontal: false, vertical: true).layoutPriority(2)
                Spacer(minLength: NudgeSpace.l)
                VStack(spacing: 8) {
                    NudgeButton(button, action: onCatchUp)
                    NudgeButton("Not now", kind: .quiet, action: onClose)
                }
                // A name can be 60 letters: two lines are what the button holds, and more would push the title onto the flame.
                .lineLimit(2).multilineTextAlignment(.center)
                .frame(maxWidth: 340 * k).layoutPriority(2)
            }
            .padding(.bottom, at(0, 38).y)
        }
        // Night in light mode too, so the buttons take their colours for a dark screen.
        .environment(\.colorScheme, .dark)
    }

    private func words(_ k: CGFloat) -> some View {
        VStack(spacing: 12 * k) {
            Text(title).font(NudgeFont.display(36 * max(k, 0.8), relativeTo: .largeTitle).weight(.heavy))
                .accessibilityAddTraits(.isHeader)
            Text(balanced).font(NudgeFont.body(17, .medium, relativeTo: .body)).foregroundStyle(.white.opacity(0.85))
                .accessibilityLabel(line)
            if kind != .out {
                Text("You can save your flame once a month.")
                    .font(NudgeFont.body(14.5, .medium, relativeTo: .subheadline)).foregroundStyle(NudgeColor.inkSoft)
            }
        }
        .foregroundStyle(.white).multilineTextAlignment(.center)
        .frame(maxWidth: 330).padding(.horizontal, NudgeSpace.xl)
        // VoiceOver finds only what shows, so with it on the words don't wait for the film.
        .opacity(arrived || kind != .out || voiceOver ? 1 : 0)
    }

    /// The line with its last three words kept together, so "at 22." never sits on a line of its own.
    private var balanced: String {
        let words = line.split(separator: " ")
        return words.dropLast(3).map { $0 + " " }.joined() + words.suffix(3).joined(separator: "\u{00A0}")
    }

    private var title: String { kind == .out ? "Your flame went out" : "Your flame is\ngoing out" }

    /// Nudge as a homemade angel, puffing to stay up, with the low flame under one wing.
    private func trying(days: Int, _ k: CGFloat, _ at: (CGFloat, CGFloat) -> CGPoint) -> some View {
        ZStack {
            Image("nudge-angel-trying", bundle: .module).resizable().scaledToFit().frame(width: 306 * k)
                .position(at(0, 257.5))
            BreathingFlame(days: days, size: 54 * k, daysLate: 2, grey: false, moves: true).position(at(94, 377))
        }
        .accessibilityHidden(true)
    }

    // MARK: Saved

    private func saved(days: Int, _ k: CGFloat, _ at: (CGFloat, CGFloat) -> CGPoint) -> some View {
        let gold = StreakFlame.Tier.gold
        return ZStack {
            LinearGradient(
                stops: [
                    .init(color: gold.fill[0], location: 0), .init(color: gold.fill[1], location: 0.45),
                    .init(color: gold.fill[2], location: 1),
                ], startPoint: .top, endPoint: .bottom)
            EllipticalGradient(
                stops: [
                    .init(color: .white.opacity(0.95), location: 0), .init(color: .white.opacity(0.6), location: 0.4),
                    .init(color: .white.opacity(0), location: 1),
                ]
            )
            .frame(width: 270 * k, height: 250 * k).scaleEffect(arrived ? 1 : 0.6).opacity(arrived ? 1 : 0)
            .position(at(0, 133))
            Image("nudge-angel-saved", bundle: .module).resizable().scaledToFit().frame(width: 330 * k)
                .position(at(0, 265.5))
            Text("\(days)").font(NudgeFont.display(132 * k, relativeTo: .largeTitle).weight(.heavy)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.5).position(at(0, 540))
            VStack(spacing: 8) {
                Text("You saved your flame").font(NudgeFont.body(22, .bold, relativeTo: .title2))
                Text(line).font(NudgeFont.body(16, .medium, relativeTo: .body)).opacity(0.8)
            }
            .multilineTextAlignment(.center).padding(.horizontal, NudgeSpace.xxl).position(at(0, 647))
            Text("Tap to carry on").font(NudgeFont.body(15, .semibold, relativeTo: .subheadline)).opacity(0.6)
                .position(at(0, 821))
        }
        .foregroundStyle(gold.words)
        .contentShape(Rectangle())
        .onTapGesture(perform: onClose)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("You saved your flame. It's still at \(days). \(line)")
        .accessibilityHint("Tap to carry on")
        .accessibilityAddTraits(.isButton)
    }
}

/// The three screens, for the gallery and the pictures, each a phone screen drawn small. `long` is several people late.
public struct FlameScreenStates: View {
    public init() {}

    public var body: some View {
        let shown: [FlameScreen] = [.goingOutSample, .longSample, .savedSample, .outSample]
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: NudgeSpace.m) {
            ForEach(shown.indices, id: \.self) { i in
                shown[i]
                    .frame(width: 402, height: 874)
                    .scaleEffect(0.42)
                    .frame(width: 402 * 0.42, height: 874 * 0.42)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            }
        }
    }
}

extension FlameScreen {
    public static let goingOutSample = FlameScreen(
        .goingOut(days: 22), line: "Catch up with Leo today and it stays at 22.", button: "Catch up with Leo",
        arrived: true)
    public static let longSample = FlameScreen(
        .goingOut(days: 1_204), line: "Catch up with Christopher, Alexandra and Priya today and it stays at 1,204.",
        button: "Catch up with Christopher", arrived: true)
    public static let savedSample = FlameScreen(
        .saved(days: 22), line: "Your next save is on Feb 1.", arrived: true)
    public static let outSample = FlameScreen(
        .out, line: "It got to 22 days. Catch up with Leo and a new one starts at 1.", button: "Catch up with Leo",
        arrived: true)
}

#Preview("Going out") {
    FlameScreen(.goingOut(days: 22), line: "Catch up with Leo today and it stays at 22.", button: "Catch up with Leo")
}

#Preview("Saved") {
    FlameScreen(.saved(days: 22), line: "Your next save is on Feb 1.")
}

#Preview("Out") {
    FlameScreen(
        .out, line: "It got to 22 days. Catch up with Leo and a new one starts at 1.", button: "Catch up with Leo")
}

#Preview("Every screen") {
    ScrollView { FlameScreenStates().padding() }
}
