import SwiftUI

/// A place in the setup's story (specs/019-first-setup): where something's bottom middle is, on the stage's own 393 by
/// 852 points, and how big it is there.
public struct StorySpot: Equatable, Sendable {
    public var x: CGFloat
    public var y: CGFloat
    public var size: CGFloat

    public init(_ x: CGFloat, _ y: CGFloat, size: CGFloat = 1) {
        self.x = x
        self.y = y
        self.size = size
    }

    /// Part of the way to `end`: 0 is here, 1 is there.
    public func moved(_ share: CGFloat, to end: StorySpot) -> StorySpot {
        StorySpot(x + (end.x - x) * share, y + (end.y - y) * share, size: size + (end.size - size) * share)
    }
}

/// Fits the story's drawing to the screen, standing on its bottom edge. Things may reach past its sides.
public struct StoryStage<Content: View>: View {
    @ViewBuilder let content: Content

    public init(@ViewBuilder content: () -> Content) { self.content = content() }

    public var body: some View {
        GeometryReader { screen in
            ZStack { content }
                .frame(width: 393, height: 852)
                .scaleEffect(min(screen.size.width / 393, screen.size.height / 852), anchor: .bottom)
                .frame(width: screen.size.width, height: screen.size.height, alignment: .bottom)
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// Stands on `spot` of a `StoryStage`.
    public func standing(at spot: StorySpot) -> some View {
        scaleEffect(spot.size, anchor: .bottom)
            .frame(width: 0, height: 0, alignment: .bottom)
            .position(x: spot.x, y: spot.y)
    }

    /// Has its middle on `spot` of a `StoryStage`.
    public func centred(at spot: StorySpot) -> some View {
        scaleEffect(spot.size).position(x: spot.x, y: spot.y)
    }
}

/// The painting behind the story, darker at the top and bottom, where the words and buttons are.
public struct StoryBackdrop: View {
    public enum Place: String, Sendable { case sky, home, sunrise }

    let place: Place
    let pan: CGFloat
    let isForm: Bool
    let isShaded: Bool

    /// - Parameters:
    ///   - pan: how far it has slid sideways, as a share of its width, up to 0.05 either way.
    ///   - isForm: darker all over, behind something to fill in.
    ///   - isShaded: darker at the top and bottom, behind white words.
    public init(_ place: Place, pan: CGFloat = 0, isForm: Bool = false, isShaded: Bool = true) {
        self.place = place
        self.pan = pan
        self.isForm = isForm
        self.isShaded = isShaded
    }

    public var body: some View {
        GeometryReader { screen in
            Image("story-\(place.rawValue)", bundle: .module).resizable().scaledToFill()
                .frame(width: screen.size.width, height: screen.size.height)
                .scaleEffect(1.12)
                // Home is lifted, so Nudge stands on the grass above the buttons.
                .offset(x: pan * screen.size.width, y: place != .sky ? -0.047 * screen.size.height : 0)
                .id(place)
                .transition(.opacity)
            if isShaded { shade }
        }
        .clipped()
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    @ViewBuilder private var shade: some View {
        if isForm {
            StoryColor.form
        } else {
            LinearGradient(
                stops: [
                    .init(color: StoryColor.night.opacity(0.5), location: 0),
                    .init(color: StoryColor.night.opacity(0), location: 0.42),
                    .init(color: StoryColor.night.opacity(0), location: 0.64),
                    .init(color: StoryColor.night.opacity(0.4), location: 0.82),
                    .init(color: StoryColor.night.opacity(0.72), location: 1),
                ], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// The planets the light leads past.
public enum StoryPlanet: String, CaseIterable, Sendable {
    case ice, jungle, desert, earth

    public var picture: Image { Image("story-\(rawValue)", bundle: .module) }
}

/// The gallery's: the UFO and the light at Earth, Nudge hopping out at home when tapped, and home as the sun comes up.
public struct StorySceneStates: View {
    @State private var out: CGFloat = 0
    @State private var popped = false

    public init() {}

    public var body: some View {
        HStack(spacing: NudgeSpace.s) {
            scene(.sky) {
                StoryPlanet.earth.picture.resizable().scaledToFit().frame(width: 260).centred(at: .init(196, 400))
                StoryLight(size: 1.5).centred(at: .init(196, 400))
                NudgeShip(at: .init(180, 770, size: 0.72), landing: .init(196, 722), out: 0, rest: .listen)
            }
            Button {
                popped.toggle()
                withAnimation(out == 0 ? .linear(duration: NudgeShip.hopTime) : nil) { out = out == 0 ? 1 : 0 }
            } label: {
                scene(.home) {
                    NudgeShip(at: .init(290, 700, size: 0.4), landing: .init(150, 722), out: out, rest: .idle)
                    SoapBubble(size: 92, isPopped: popped).centred(at: .init(110, 360))
                }
            }
            .buttonStyle(.plain)
            scene(.sunrise) {}
        }
    }

    private func scene(_ place: StoryBackdrop.Place, @ViewBuilder _ things: () -> some View) -> some View {
        ZStack {
            StoryBackdrop(place)
            StoryStage(content: things)
        }
        .aspectRatio(393 / 852, contentMode: .fit)
        .clipShape(.rect(cornerRadius: NudgeRadius.card))
    }
}

#Preview("Setup story") { StorySceneStates().padding() }
