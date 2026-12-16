import SwiftUI

/// Nudge's mark (spec 010, "How it looks and sounds"; decided 2026-12-14): two real soap bubbles with a rainbow film, a
/// big one and a small one up on its right, from the decided art (`nudge-shots/logo/nudge-mark-two-bubbles.png`). It
/// takes the place of the ✦ in the action bar's pill and orb, and beside Nudge's lines in the chat, once Tim OKs it.
///
/// - While Nudge works (`cooking`), the big bubble breathes and small bubbles rise off it, wobble and pop into rainbow
///   droplets (preview `nudge-shots/logo/round6-cooking.mp4`). With Reduce Motion, the mark fades slowly in and out.
/// - Tapping it pops its bubbles into droplets, and they grow back (Tim 2026-12-14), when `popsOnTap` is on; with
///   Reduce Motion they fade out and back.
///
/// The bubbles rise above the mark's square, which keeps its size, so nothing around it moves. Decorative: VoiceOver
/// skips it, and what it's beside says what's happening ("Thinking it over…").
public struct NudgeMark: View {
    let size: CGFloat
    let cooking: Bool
    let popsOnTap: Bool
    @State private var poppedAt: Date?
    /// When cooking began, so the risers start from the big bubble rather than mid-air.
    @State private var cookingSince: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - size: the mark's square: 18 in the pill, 28 beside the chat's lines.
    ///   - cooking: Nudge is working on an answer.
    public init(size: CGFloat, cooking: Bool = false, popsOnTap: Bool = false) {
        self.size = size
        self.cooking = cooking
        self.popsOnTap = popsOnTap
    }

    public var body: some View {
        TimelineView(.animation(paused: !cooking && poppedAt == nil)) { timeline in
            let now = timeline.date
            MarkDrawing(
                size: size, cooking: cooking ? now.timeIntervalSince(cookingSince ?? now) : nil,
                popped: poppedAt.map { now.timeIntervalSince($0) }, reduceMotion: reduceMotion)
        }
        .frame(width: size, height: size)
        .onAppear { cookingSince = cooking ? .now : nil }
        .onChange(of: cooking) { _, isCooking in cookingSince = isCooking ? .now : nil }
        .contentShape(Rectangle())
        // Without popsOnTap the mark takes no taps, so a button around it (the action bar's pill) still gets them.
        .allowsHitTesting(popsOnTap)
        .onTapGesture {
            guard poppedAt == nil else { return }
            poppedAt = .now
        }
        .task(id: poppedAt) {
            guard poppedAt != nil, (try? await Task.sleep(for: .seconds(MarkDrawing.popLength))) != nil else { return }
            poppedAt = nil
        }
        .accessibilityHidden(true)
    }
}

/// The mark at one moment, worked out from the time alone, so the snapshot tests can stop it anywhere.
struct MarkDrawing: View {
    let size: CGFloat
    /// Seconds on the cooking clock, or nil when Nudge isn't working.
    let cooking: Double?
    /// Seconds since a tap popped the bubbles, or nil.
    let popped: Double?
    let reduceMotion: Bool

    /// How long a tap's pop and the bubbles growing back take.
    static let popLength = 1.2
    /// One rising bubble's life, and how many are in the air at once.
    static let rise = 1.8
    static let risers = 3
    /// The art's layout, as parts of the mark's square: the big bubble's top left and width, the small one's.
    private static let big = (x: 0.0, y: 0.187, d: 0.802)
    private static let small = (x: 0.658, y: 0.011, d: 0.342)

    var body: some View {
        ZStack(alignment: .topLeading) {
            drawn("mark-bubble-big", Self.big, scale: breath, opacity: 1)
            // The art's small bubble leaves while cooking, as the rising ones take its place; with Reduce Motion nothing
            // rises, so it stays.
            drawn("mark-bubble-small", Self.small, scale: 1, opacity: risersShow ? 0 : 1)
                .animation(NudgeMotion.settle, value: risersShow)
            if let cooking, risersShow {
                ForEach(0..<Self.risers, id: \.self) {
                    riser(at: cooking + Double($0) * Self.rise / Double(Self.risers))
                }
            }
        }
        .frame(width: size, height: size, alignment: .topLeading)
        // Reduce Motion: a slow fade in and out instead of anything moving.
        .opacity(cooking.map { reduceMotion ? 0.7 + 0.3 * cos($0 * .pi / 1.6) : 1 } ?? 1)
    }

    /// Cooking, and Reduce Motion is off.
    private var risersShow: Bool { cooking != nil && !reduceMotion }

    /// The big bubble breathes while cooking: 4% bigger and back every 2 seconds.
    private var breath: CGFloat {
        guard let cooking, !reduceMotion else { return 1 }
        return 1 + 0.04 * CGFloat(sin(cooking * .pi))
    }

    /// One of the art's bubbles. After a tap it swells a little and bursts into droplets, then grows back from nothing;
    /// with Reduce Motion it fades out and back.
    @ViewBuilder private func drawn(
        _ name: String, _ place: (x: Double, y: Double, d: Double), scale: CGFloat, opacity: Double
    ) -> some View {
        if let popped, popped < Self.popLength {
            let p = popped / Self.popLength
            if reduceMotion {
                bubble(name, place, scale: scale, opacity: opacity * abs(p * 2 - 1))
            } else {
                droplets(cx: place.x + place.d / 2, cy: place.y + place.d / 2, burst: p * 2.5)
                bubble(
                    name, place, scale: scale * (p < 0.15 ? 1 + p * 2 : max(0, (p - 0.45) / 0.55)),
                    opacity: opacity * (p < 0.15 ? 1 - p * 4 : min(1, max(0, (p - 0.45) / 0.3))))
            }
        } else {
            bubble(name, place, scale: scale, opacity: opacity)
        }
    }

    /// One small bubble on its way up, `time` seconds into its rise: it leaves the big bubble's top right, drifts up
    /// with a wobble, then pops into droplets for the last fifth.
    @ViewBuilder private func riser(at time: Double) -> some View {
        let p = time.truncatingRemainder(dividingBy: Self.rise) / Self.rise
        let lap = Int(time / Self.rise)
        // Each lap a slightly different size and drift, so it never looks like a loop.
        let d = [0.2, 0.26, 0.16, 0.23][lap % 4]
        let drift = [0.06, -0.04, 0.1, 0][lap % 4]
        let cx = 0.62 + drift * p + 0.04 * sin(p * .pi * 4)
        let cy = 0.3 - 0.55 * p
        if p < 0.8 {
            bubble("mark-bubble-small", (cx - d / 2, cy - d / 2, d), scale: min(1, p * 6), opacity: 1)
        } else {
            droplets(cx: cx, cy: cy, burst: (p - 0.8) / 0.2)
        }
    }

    /// A popped bubble's rainbow droplets, flying out from its centre and fading over `burst` from 0 to 1.
    @ViewBuilder private func droplets(cx: Double, cy: Double, burst: Double) -> some View {
        if burst > 0 && burst < 1 {
            ForEach(0..<6, id: \.self) { index in
                let angle = Double(index) / 6 * 2 * .pi + 0.4
                let reach = 0.08 + 0.12 * burst
                Circle().fill(NudgeColor.birthdayRainbow[index])
                    .frame(width: size * 0.06, height: size * 0.06)
                    .position(x: size * (cx + cos(angle) * reach), y: size * (cy + sin(angle) * reach))
                    .opacity(1 - burst)
            }
        }
    }

    /// One bubble from the art, placed by its top left and width as parts of the square. Scaled about its own centre,
    /// before it's moved into place.
    private func bubble(
        _ name: String, _ place: (x: Double, y: Double, d: Double), scale: CGFloat, opacity: Double
    ) -> some View {
        Image(name, bundle: .module).resizable().interpolation(.high)
            .frame(width: size * place.d, height: size * place.d)
            .scaleEffect(scale).opacity(opacity)
            .offset(x: size * place.x, y: size * place.y)
    }
}

/// Every state of the mark, for previews and the gallery: at rest at its three sizes, cooking (live), and popped.
public struct NudgeMarkStates: View {
    @State private var cooking = true

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xl) {
            HStack(alignment: .bottom, spacing: NudgeSpace.xxl) {
                NudgeMark(size: 18, popsOnTap: true)
                NudgeMark(size: 28, popsOnTap: true)
                NudgeMark(size: 64, popsOnTap: true)
            }
            HStack(alignment: .bottom, spacing: NudgeSpace.xxl) {
                NudgeMark(size: 28, cooking: cooking)
                NudgeMark(size: 64, cooking: cooking)
                Toggle("Cooking", isOn: $cooking).labelsHidden().tint(NudgeColor.maroonFill)
            }
            .padding(.top, NudgeSpace.xxl)
        }
    }
}

/// The mark stopped at set moments, for the snapshot tests: at rest at its three sizes; cooking at three moments of a
/// bubble's rise, wobble and pop; then a tap's pop, the bubbles growing back, and Reduce Motion's fade.
public struct NudgeMarkStills: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 44) {
            HStack(alignment: .bottom, spacing: NudgeSpace.xxl) {
                MarkDrawing(size: 18, cooking: nil, popped: nil, reduceMotion: false)
                MarkDrawing(size: 28, cooking: nil, popped: nil, reduceMotion: false)
                MarkDrawing(size: 64, cooking: nil, popped: nil, reduceMotion: false)
            }
            HStack(spacing: NudgeSpace.xxl) {
                // The risers repeat every 0.6 s, so the three moments sit inside one stretch.
                ForEach([0.2, 0.4, 0.55], id: \.self) { time in
                    MarkDrawing(size: 64, cooking: time, popped: nil, reduceMotion: false)
                }
            }
            HStack(spacing: NudgeSpace.xxl) {
                MarkDrawing(size: 64, cooking: nil, popped: 0.3, reduceMotion: false)
                MarkDrawing(size: 64, cooking: nil, popped: 0.9, reduceMotion: false)
                MarkDrawing(size: 64, cooking: 1.6, popped: nil, reduceMotion: true)
            }
        }
        .padding(NudgeSpace.xxl)
    }
}

#Preview("Nudge's mark") {
    NudgeMarkStates().padding(NudgeSpace.page).frame(maxWidth: .infinity).background(NudgeColor.softPage)
}

#Preview("Nudge's mark, dark") {
    NudgeMarkStates().padding(NudgeSpace.page).frame(maxWidth: .infinity).background(NudgeColor.softPage)
        .preferredColorScheme(.dark)
}

#Preview("Nudge's mark, stills") {
    NudgeMarkStills().padding(NudgeSpace.page).background(NudgeColor.softPage)
}
