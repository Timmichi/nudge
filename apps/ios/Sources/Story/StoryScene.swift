import NudgeUI
import SwiftUI

/// What's behind every screen of the setup (specs/019-first-setup): the painting at night, which gets lighter screen
/// by screen and melts into Today's sky, with Nudge and your friend's light in it.
struct StoryScene: View {
    let step: StoryFlow.Step
    /// The friend whose light it is, once you've picked them.
    var friend: String?
    var photo: Image?
    /// What Nudge does once, then rests.
    var trick: Binding<NudgeFilm.Move?> = .constant(nil)
    @Environment(\.storyIsTight) private var isTight

    var body: some View {
        GeometryReader { screen in
            ZStack {
                NudgeSky()
                StoryBubbles().opacity(step.morning)
                StoryPainting(
                    morning: step.morning, isMelted: !step.isPainted, isShaded: step.isPainted, isTight: isTight
                )
                .opacity(step == .goodbye ? 0 : 1)
                StoryStage {
                    NudgeFilm(.idle, trick: trick, height: 260).standing(at: nudge(in: screen.size))
                }
                // The screen where your friend lights up draws its own.
                if step != .light {
                    FriendLight(name: friend, photo: photo, size: lightSize, brighter: step.morning)
                        .modifier(Floating())
                        .position(x: lightPlace.x * screen.size.width, y: lightPlace.y * screen.size.height)
                        .transition(.opacity)
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// On the ground in the painting, and above the words once they're on Today's sky.
    private func nudge(in size: CGSize) -> StorySpot {
        switch step {
        case .arrival: StorySpot(196, 722)
        case .light: StorySpot(196, 762, size: 0.9)
        default: spot(StoryPlace.nudge(step, isTight: isTight), in: size)
        }
    }

    /// The stage is drawn for a 393 by 852 screen and fills others from the bottom.
    private func spot(_ place: (y: CGFloat, share: CGFloat), in size: CGSize) -> StorySpot {
        let scale = min(size.width / 393, size.height / 852)
        guard scale > 0 else { return StorySpot(196, 722) }
        return StorySpot(196, 852 - (size.height - place.y * size.height) / scale, size: place.share)
    }

    private var lightSize: CGFloat {
        if isTight { return 36 }
        return step == .goodbye ? 104 : 72
    }

    private var lightPlace: UnitPoint {
        if isTight { return UnitPoint(x: 0.625, y: 0.1) }
        return switch step {
        case .arrival: UnitPoint(x: 0.76, y: 0.5)
        case .goodbye: UnitPoint(x: 0.78, y: 0.2)
        default: UnitPoint(x: 0.77, y: 0.235)
        }
    }
}

/// Where Nudge's feet are, as a share of the screen's height, so the words can start below them.
enum StoryPlace {
    static func nudge(_ step: StoryFlow.Step, isTight: Bool) -> (y: CGFloat, share: CGFloat) {
        if isTight { return (0.13, 0.2) }
        return step == .goodbye ? (0.56, 0.95) : (0.33, 0.46)
    }
}

extension StoryFlow.Step {
    /// 0 is night, 1 is morning.
    fileprivate var morning: Double {
        switch self {
        case .arrival: 0
        case .hopes: 0.15
        case .help: 0.25
        case .friend: 0.35
        case .name, .missed: 0.4
        case .text: 0.5
        case .comingUp: 0.55
        case .didText: 0.65
        case .care: 0.85
        case .signIn: 0.93
        case .light, .goodbye: 1
        }
    }

    /// The hello and the friend lighting up are the whole painting; the rest are on Today's sky.
    var isPainted: Bool { self == .arrival || self == .light }
}

extension EnvironmentValues {
    /// The keyboard is up, or the text is one of the largest sizes: Nudge gets small and the words get the room.
    @Entry var storyIsTight = false
}

/// Sets `storyIsTight` for a screen of the setup.
struct StoryRoom: ViewModifier {
    @State private var isTyping = false
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isTight = isTyping || textSize.isAccessibilitySize
        content.environment(\.storyIsTight, isTight)
            .animation(StoryMotion.move(reduceMotion), value: isTight)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                isTyping = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                isTyping = false
            }
    }
}

enum StoryMotion {
    static func move(_ reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.7, dampingFraction: 0.86)
    }
}
