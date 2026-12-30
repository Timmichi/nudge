import NudgeUI
import SwiftUI

/// Screen 4: one friend to start with, from Contacts or typed.
struct StoryFriend: View {
    let flow: StoryFlow
    /// The contact list is up, or on its way.
    @State private var picking = false

    private var line: String {
        if let missed = flow.missed {
            return "I'll bring up \(plainName(missed.firstName)) soon. Who's easy to text today?"
        }
        return (flow.hopes.isEmpty ? "" : "I'll keep them in a bubble. ")
            + "Someone you already talk to is an easy start."
    }

    var body: some View {
        StoryPage(
            title: "Who should we start with?", line: line, back: goBack
        ) {
            VStack(spacing: NudgeSpace.xl) {
                if !flow.friend.firstName.isEmpty {
                    StoryBubbleChoice(title: flow.fullName, size: 124, isPicked: true) {
                        flow.go(to: .text)
                    } picture: {
                        // A lit face, whatever mode the phone is in.
                        FriendFace(name: flow.fullName, photo: flow.photo, size: 108)
                            .environment(\.colorScheme, .light)
                    }
                }
                HStack(alignment: .top, spacing: NudgeSpace.xxl) {
                    StoryBubbleChoice(title: "Pick from Contacts", size: 124) {
                        Task { await pick() }
                    } picture: {
                        Image(systemName: "person.crop.circle").font(.system(size: 46, weight: .light))
                    }
                    .disabled(picking)
                    StoryBubbleChoice(title: "Type a name", size: 104) {
                        flow.go(to: .name)
                    } picture: {
                        Image(systemName: "pencil").font(.system(size: 36, weight: .light))
                    }
                    .padding(.top, NudgeSpace.xxl)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, NudgeSpace.xxl)
        } foot: {
            if flow.hopes.contains(.back) {
                StoryQuietButton(flow.missed == nil ? "Is there someone you miss?" : "Change who you miss") {
                    flow.go(to: .missed)
                }
                // Clear of Nudge, at the bottom left.
                .padding(.leading, 66)
            }
        }
    }

    private func goBack() {
        if let back = flow.back { flow.go(to: back) }
    }

    /// Asks for Contacts once, so their photo can be read later, then shows iOS's contact picker.
    private func pick() async {
        guard !picking else { return }
        picking = true
        defer { picking = false }
        await ContactAccess.askIfNeeded()
        if let contact = await ContactPicker.pick() { flow.pick(contact) }
    }
}

/// Something to pick that floats in a glass bubble, with its words under it.
private struct StoryBubbleChoice<Picture: View>: View {
    let title: String
    let size: CGFloat
    var isPicked = false
    let action: () -> Void
    @ViewBuilder let picture: Picture

    var body: some View {
        Button(action: action) {
            VStack(spacing: NudgeSpace.s) {
                picture.foregroundStyle(StoryColor.words).frame(width: size, height: size)
                    .storyGlass(in: Circle(), isPicked: isPicked)
                    .shadow(color: isPicked ? StoryColor.gold.opacity(0.8) : .clear, radius: 14)
                    .modifier(Floating())
                Text(title).storyHint().multilineTextAlignment(.center).lineLimit(2)
            }
            .frame(maxWidth: 160)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// Typing a name: the friend you start with, or someone you miss.
struct StoryName: View {
    let flow: StoryFlow
    let isMissed: Bool
    @State private var first: String
    @State private var last: String
    @FocusState private var firstTyping: Bool
    @FocusState private var lastTyping: Bool

    init(flow: StoryFlow, isMissed: Bool) {
        self.flow = flow
        self.isMissed = isMissed
        // A contact without a first name keeps the last name it has.
        let known = isMissed ? flow.missed : flow.friend
        _first = State(initialValue: known?.firstName ?? "")
        _last = State(initialValue: known?.lastName ?? "")
    }

    private var isEmpty: Bool { first.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        StoryPage(
            title: isMissed ? "Who do you miss?" : "What's their name?",
            line: isMissed ? "I'll bring them up soon, once you've had an easy start." : nil,
            back: goBack
        ) {
            VStack(spacing: NudgeSpace.s) {
                StoryTypeBox(title: "First name", text: $first, limit: .name, typing: $firstTyping) {
                    lastTyping = true
                }
                .textContentType(.givenName)
                StoryTypeBox(title: "Last name (optional)", text: $last, limit: .name, typing: $lastTyping) {
                    next(startNow: !isMissed)
                }
                .textContentType(.familyName)
            }
            .submitLabel(.next)
        } foot: {
            StoryButton(isMissed ? "Save for later" : "Next") { next(startNow: !isMissed) }.disabled(isEmpty)
            if isMissed {
                StoryQuietButton("Start with them now") { next(startNow: true) }
                    .disabled(isEmpty).opacity(isEmpty ? 0.45 : 1)
            }
        }
        .onAppear { firstTyping = true }
    }

    private func goBack() {
        if isMissed { flow.go(to: .friend) } else { flow.closeName() }
    }

    private func next(startNow: Bool) {
        guard !isEmpty else { return }
        if isMissed {
            flow.miss(first: first, last: last, startNow: startNow)
        } else {
            flow.type(first: first, last: last)
        }
    }
}

/// "9 left" on the story's glass.
struct StoryLimit: View {
    let text: String
    let limit: TypedLimit

    var body: some View {
        if let left = limit.left(text) {
            Text("\(left) left").font(NudgeFont.caption).foregroundStyle(StoryColor.wordsSoft).fixedSize()
                .accessibilityLabel("\(left) characters left")
        }
    }
}
