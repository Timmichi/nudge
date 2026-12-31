import NudgeUI
import SwiftUI

/// The light moment, back from Messages (specs/019-first-setup): you pop the bubble once the text is sent, your light
/// reaches your friend, and stars fly back to you. Each part waits for a tap. With Reduce Motion on it's still pictures
/// with the same words.
struct StoryShare: View {
    private enum Part { case found, shared, back }

    let flow: StoryFlow
    /// Nudge is in the scene behind.
    @Binding var trick: NudgeFilm.Move?
    @State private var part = Part.found
    /// The light has reached your friend.
    @State private var isLit = false
    /// The stars have reached you.
    @State private var isBrighter = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize

    private static let you = StorySpot(75, 400), friend = StorySpot(275, 308)

    private var line: String {
        switch part {
        case .found: "Pop it once it's sent."
        case .shared: "\(flow.name)'s light is on."
        case .back: "And yours got brighter. Those are your stars."
        }
    }

    var body: some View {
        StoryStage {
            yours
            theirs
            if part == .back, !reduceMotion {
                ForEach(0..<4) { FlyingStar(wait: Double($0) * 0.13) }
            }
        }
        .accessibilityHidden(true)
        .overlay { words }
        .contentShape(.rect)
        .onTapGesture(perform: goOn)
        .sensoryFeedback(.impact, trigger: part) { _, new in new == .shared }
        .sensoryFeedback(.success, trigger: isBrighter)
        .onChange(of: line, initial: true) { AccessibilityNotification.Announcement(line).post() }
        .task(id: part) { await play() }
    }

    private var yours: some View {
        ZStack {
            StoryLight(size: isBrighter ? 2.6 : 1.1).animation(.easeOut(duration: 0.4), value: isBrighter)
                .position(x: Self.you.x, y: Self.you.y)
            if isBrighter {
                RainbowStar(size: 44, relativeTo: nil).position(x: Self.you.x, y: Self.you.y)
                    .transition(.scale.combined(with: .opacity))
            }
            Text("You").storyHint().position(x: Self.you.x, y: 458)
        }
    }

    private var theirs: some View {
        ZStack {
            let popped = part != .found
            VStack(spacing: NudgeSpace.s) {
                FriendLight(name: flow.fullName, photo: flow.photo, size: 100, brighter: isLit ? 1 : 0)
                Text(flow.name).storyHint().lineLimit(1).frame(maxWidth: 170).opacity(popped ? 1 : 0)
            }
            .position(x: Self.friend.x, y: Self.friend.y + 14)
            SoapBubble(size: 190, isPopped: popped).position(x: Self.friend.x, y: 330)
            Text("Text \(flow.name)").storyHint().lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: 130)
                .opacity(popped ? 0 : 1)
                .position(x: Self.friend.x, y: 380)
            if popped { LightBurst(count: 12).position(x: Self.friend.x, y: 330) }
        }
        .animation(.easeOut(duration: 0.3), value: part)
        .animation(.easeOut(duration: 0.5), value: isLit)
    }

    private var words: some View {
        VStack(alignment: .leading) {
            Text(line).storyTitle().id(line).transition(.swapped)
            Spacer()
            if part == .found {
                // Nudge can't see your messages, so you say.
                Button(action: goOn) {
                    Text("Tap to pop it").storyHint().frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityLabel("Pop the bubble")
                Button {
                    flow.go(to: .text)
                } label: {
                    Text("Not yet").storyHint().frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
            } else if part == .back, canGoOn {
                NudgeButton("Keep it lit", action: goOn).transition(.opacity)
            } else if canGoOn {
                Button(action: goOn) {
                    Text("Tap to go on").storyHint().frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).transition(.opacity)
            }
        }
        .animation(.default, value: line)
        .animation(.default, value: canGoOn)
        // Larger, the words would cover the light they're about.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(maxWidth: .infinity, alignment: .leading)
        // As far down as the other screens' titles; the largest text starts higher, clear of your friend.
        .padding(.top, textSize.isAccessibilitySize ? NudgeSpace.s : 60).padding(.horizontal, NudgeSpace.xxl).padding(
            .bottom, NudgeSpace.s)
    }

    /// Once what the words are about has happened.
    private var canGoOn: Bool {
        switch part {
        case .found: true
        case .shared: isLit
        case .back: isBrighter
        }
    }

    private func goOn() {
        guard canGoOn else { return }
        switch part {
        case .found:
            flow.texted()
            part = .shared
        case .shared: part = .back
        case .back: flow.go(to: .hopes)
        }
    }

    private func play() async {
        do {
            switch part {
            case .found:
                break
            case .shared:
                try await Task.sleep(for: .seconds(0.35))
                isLit = true
            case .back:
                if !reduceMotion { try await Task.sleep(for: .seconds(1.05)) }
                withAnimation(NudgeMotion.settle) { isBrighter = true }
                trick = .joy
            }
        } catch {}  // Only a cancelled wait: the screen is gone.
    }
}

/// One star on its way from your friend back to you, along a curve.
private struct FlyingStar: View {
    let wait: Double
    @State private var share: CGFloat = 0

    var body: some View {
        RainbowStar(size: 34, relativeTo: nil)
            .modifier(OnTheWayBack(share: share))
            .onAppear {
                withAnimation(.timingCurve(0.5, 0, 0.4, 1, duration: 0.95).delay(wait)) { share = 1 }
            }
    }
}

private struct OnTheWayBack: ViewModifier, Animatable {
    var share: CGFloat

    nonisolated var animatableData: CGFloat {
        get { MainActor.assumeIsolated { share } }
        set { MainActor.assumeIsolated { share = newValue } }
    }

    func body(content: Content) -> some View {
        let from = CGPoint(x: 275, y: 310)
        let bend = CGPoint(x: 170, y: 180)
        let to = CGPoint(x: 75, y: 400)
        let left = 1 - share
        content
            .opacity(share == 0 ? 0 : min(1, left / 0.08))
            .position(
                x: left * left * from.x + 2 * left * share * bend.x + share * share * to.x,
                y: left * left * from.y + 2 * left * share * bend.y + share * share * to.y)
    }
}
