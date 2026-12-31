import NudgeUI
import SwiftUI

/// The setup's first two screens (specs/019-first-setup): the light far away, the flight after it, and Nudge saying
/// hello on your friend's roof. The setup carries on when `onEnd` is called.
struct StoryArrival: View {
    /// Nil in practice.
    let onAccount: (() -> Void)?
    let onSkip: () -> Void
    let onEnd: () -> Void
    @State private var isLanded = false
    @State private var isOpen = true

    var body: some View {
        ZStack {
            // A tap meant for the flight must not press its button.
            if isLanded { StoryMeeting(onEnd: onEnd).allowsHitTesting(!isOpen) }
            if isOpen {
                StoryOpening(onAccount: onAccount, onSkip: onSkip, isLanded: $isLanded) { isOpen = false }
            }
        }
    }
}

/// Nudge has landed and says who it is.
private struct StoryMeeting: View {
    let onEnd: () -> Void
    @AccessibilityFocusState private var onTitle: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.xs) {
            Text("I'm Nudge. I followed the light to you.").storyTitle().accessibilityFocused($onTitle)
            Text("One comes on when you think of a friend.").storyLine()
            Spacer()
            NudgeButton("Hi, Nudge", action: onEnd)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 72).padding(.bottom, NudgeSpace.s).padding(.horizontal, NudgeSpace.xxl)
        // Any larger, the words cover Nudge.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .task { onTitle = true }
    }
}

/// Space at night. You tap the light and it leads Nudge to you.
private struct StoryOpening: View {
    let onAccount: (() -> Void)?
    let onSkip: () -> Void
    @Binding var isLanded: Bool
    let onGone: () -> Void
    /// When you tapped the light.
    @State private var left: Date?
    @State private var line = 0
    @State private var light: CGFloat = 1
    @State private var night = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let lines = [
        "Far away, Nudge saw a light come on.", "Someone was thinking of a friend.", "So it followed the light.",
        "And it led to you.",
    ]

    var body: some View {
        GeometryReader { screen in
            ZStack {
                LinearGradient(
                    colors: [StoryColor.yoursInk, StoryColor.yours.mix(with: StoryColor.yoursInk, by: 0.55)],
                    startPoint: .top, endPoint: .bottom)
                StorySkyLife(stars: 1, motes: 0, travel: travel)
                Button {
                    left = .now
                } label: {
                    StoryLight(size: 1.3 * light).modifier(Floating(seconds: 1.8)).frame(width: 160, height: 160)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain).disabled(left != nil)
                .accessibilityLabel("The light")
                .accessibilityHidden(left != nil)
                // To where your friend's light waits in the scene behind.
                .offset(x: isLanded ? 0.26 * screen.size.width : 0)
                .position(x: screen.size.width / 2, y: screen.size.height / 2)
            }
        }
        .ignoresSafeArea()
        .overlay { words }
        .opacity(night)
        .allowsHitTesting(!isLanded)
        .accessibilityHidden(isLanded)
        .sensoryFeedback(.impact, trigger: left)
        .task(id: left) { if left != nil { await fly() } }
    }

    private var words: some View {
        VStack(spacing: NudgeSpace.xs) {
            Text(Self.lines[line]).storyTitle().multilineTextAlignment(.center)
                .id(line).transition(.swapped)
                .frame(maxWidth: .infinity).padding(.top, 64)
            Spacer()
            if left == nil {
                Text("Tap the light").storyHint().accessibilityHidden(true).padding(.bottom, NudgeSpace.m)
                if let onAccount {
                    Button(action: onAccount) {
                        Text("I already have an account").storyHint().multilineTextAlignment(.center)
                            .frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, NudgeSpace.xxl).padding(.bottom, NudgeSpace.s)
        .overlay(alignment: .topTrailing) {
            Button(action: onSkip) {
                Text("Skip").storyHint().frame(minWidth: 44, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, NudgeSpace.xxl).padding(.top, NudgeSpace.s)
        }
        // Any larger, the words cover the light.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    /// How far the stars have come towards you: slow, then fast, then slow again.
    private func travel(at now: Date) -> Double {
        guard let left, !reduceMotion else { return 0 }
        let share = min(max(now.timeIntervalSince(left) / 4.6, 0), 1)
        return 0.0001 + 9 * share * share * (3 - 2 * share)
    }

    private func fly() async {
        say(1)
        if !reduceMotion { withAnimation(.easeIn(duration: 2.2)) { light = 0.35 } }
        guard await wait(2.4) else { return }
        say(2)
        if !reduceMotion { withAnimation(.easeInOut(duration: 2.2)) { light = 1.5 } }
        guard await wait(2.4) else { return }
        say(3)
        guard await wait(1.8) else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.5)) {
            isLanded = true
            light = 0.77
        }
        guard await wait(0.35) else { return }
        let gone = reduceMotion ? 0.3 : 1.4
        withAnimation(.easeInOut(duration: gone)) { night = 0 }
        guard await wait(gone) else { return }
        onGone()
    }

    private func say(_ next: Int) {
        withAnimation { line = next }
        AccessibilityNotification.Announcement(Self.lines[next]).post()
    }

    /// False once the screen has gone.
    private func wait(_ seconds: Double) async -> Bool {
        (try? await Task.sleep(for: .seconds(seconds))) != nil
    }
}
