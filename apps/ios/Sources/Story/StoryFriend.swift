import NudgeUI
import SwiftUI

/// Whose light it was: one friend to start with, from Contacts or typed.
struct StoryFriend: View {
    let flow: StoryFlow
    /// The contact list is up, or on its way.
    @State private var picking = false

    private var line: String {
        guard let missed = flow.missed else { return "Anyone you'd like to stay close to." }
        return "I'll bring up \(plainName(missed.firstName)) soon. Who's easy to text today?"
    }

    var body: some View {
        StoryPage(title: "Which friend is this light for?", line: line, back: goBack) {
            VStack(spacing: NudgeSpace.s) {
                if !flow.friend.firstName.isEmpty {
                    StoryRow(flow.fullName, end: .arrow) { flow.go(to: .text) }
                }
                StoryRow(
                    "Choose from Contacts", detail: "Only the one you pick.", systemImage: "person.crop.circle",
                    end: .arrow
                ) {
                    Task { await pick() }
                }
                .disabled(picking)
                StoryRow("Type a name", systemImage: "keyboard", end: .arrow) { flow.go(to: .name) }
            }
        } foot: {
            if flow.hopes.contains(.back) {
                NudgeButton(flow.missed == nil ? "Is there someone you miss?" : "Change who you miss", kind: .quiet) {
                    flow.go(to: .missed)
                }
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
            NudgeButton(isMissed ? "Save for later" : "Next") { next(startNow: !isMissed) }.disabled(isEmpty)
            if isMissed {
                NudgeButton("Start with them now", kind: .quiet) { next(startNow: true) }
                    .disabled(isEmpty)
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

/// "9 left" in a box.
struct StoryLimit: View {
    let text: String
    let limit: TypedLimit

    var body: some View {
        if let left = limit.left(text) {
            Text("\(left) left").font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft).fixedSize()
                .accessibilityLabel("\(left) characters left")
        }
    }
}
