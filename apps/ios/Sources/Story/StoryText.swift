import NudgeUI
import SwiftUI

/// Screen 6: a text to your friend, to send now or be reminded of.
struct StoryText: View {
    let flow: StoryFlow
    @State private var choosesWhen = false
    @State private var couldNotOpen = false
    @FocusState private var isTyping: Bool
    @Environment(\.openURL) private var openURL

    static let limit = TypedLimit(most: 400, counterFrom: 360)

    private var isEmpty: Bool { flow.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var isNight: Bool { StoryTime.isNight(hour: flow.hour) }

    var body: some View {
        @Bindable var flow = flow
        StoryPage(
            title: "Does \(flow.name) know you remembered?",
            line: flow.hopes.contains(.gentle) ? "Short is fine. There's no rush to reply." : nil,
            back: goBack
        ) {
            VStack(spacing: NudgeSpace.xs) {
                card.padding(.bottom, NudgeSpace.s)
                if isNight {
                    StoryButton("Remind me \(flow.morning.words(today: flow.today))") { flow.remind(flow.morning) }
                    StoryQuietButton("Send now", action: send).disabled(isEmpty).opacity(isEmpty ? 0.45 : 1)
                } else {
                    // A very long name would fill the button.
                    StoryButton("Text \(flow.name.count > 18 ? "them" : flow.name)", action: send).disabled(isEmpty)
                }
                if couldNotOpen { Text("Couldn't open Messages. Try again.").storyHint() }
                StoryQuietButton("Not now") {
                    isTyping = false
                    choosesWhen = true
                }
            }
        } foot: {
        }
        .nudgeSheet(isPresented: $choosesWhen) {
            StoryWhen(flow: flow) { reminder in
                choosesWhen = false
                flow.remind(reminder)
            }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            HStack(spacing: NudgeSpace.m) {
                FriendFace(name: flow.fullName, photo: flow.photo, size: 42)
                Text("To \(flow.name)").font(NudgeFont.rowTitle).lineLimit(1)
            }
            let words = Binding(get: { flow.text }, set: { flow.text = $0 })
            VStack(alignment: .trailing, spacing: NudgeSpace.xs) {
                TextField("Your text", text: words, prompt: Text("Write your text"), axis: .vertical)
                    .font(NudgeFont.reply).lineLimit(1...6).submitLabel(.done).focused($isTyping)
                    .limited(words, to: Self.limit)
                    .accessibilityLabel("Your text")
                    // Its Done key puts the keyboard away; pasted lines stay.
                    .onChange(of: flow.text) { old, typed in
                        guard isTyping, let kept = TypedChange.withoutReturn(from: old, to: typed) else { return }
                        flow.text = Self.limit.fitted(kept, from: old)
                        isTyping = false
                    }
                LimitCounter(text: flow.text, limit: Self.limit)
            }
            .padding(.vertical, NudgeSpace.m).padding(.horizontal, NudgeSpace.l)
            .background(NudgeColor.softPage, in: .rect(cornerRadius: NudgeRadius.field))
            ViewThatFits(in: .horizontal) {
                HStack {
                    tools
                }
                VStack(alignment: .leading, spacing: 0) { tools }
            }
        }
        .foregroundStyle(StoryColor.ink)
        .padding(NudgeSpace.l)
        .background(StoryColor.card, in: .rect(cornerRadius: NudgeRadius.card))
        // The card is white at dawn whatever mode the phone is in.
        .environment(\.colorScheme, .light)
    }

    @ViewBuilder private var tools: some View {
        tool("Say it differently", flow.sayItDifferently)
        Spacer(minLength: NudgeSpace.s).frame(maxHeight: 0)
        tool("Write my own") {
            flow.text = ""
            isTyping = true
        }
    }

    private func tool(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(NudgeFont.link).fixedSize(horizontal: true, vertical: false)
                .frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func goBack() {
        if let back = flow.back { flow.go(to: back) }
    }

    private func send() {
        isTyping = false
        couldNotOpen = false
        guard flow.mayUseText() else { return }
        let number = TextDraftButtons.textable(flow.numbers)?.digits
        guard let link = TextDraftDesk.messagesLink(to: number, body: flow.text) else {
            couldNotOpen = true
            return
        }
        openURL(link) { opened in
            if opened { flow.openedMessages() } else { couldNotOpen = true }
        }
    }
}

/// "Not now": when Nudge should remind you.
private struct StoryWhen: View {
    let flow: StoryFlow
    let onPick: (StoryReminder?) -> Void
    @State private var picksTime = false
    @State private var day: String
    @State private var hour = 10
    /// Room for "Wednesday" on one line.
    @ScaledMetric private var pillWidth: CGFloat = 100

    init(flow: StoryFlow, onPick: @escaping (StoryReminder?) -> Void) {
        self.flow = flow
        self.onPick = onPick
        _day = State(initialValue: LocalDay.adding(1, to: flow.today))
    }

    var body: some View {
        if picksTime {
            let picked = StoryReminder(day: day, hour: hour)
            NudgeSheet(title: "Pick a time") {
                VStack(alignment: .leading, spacing: NudgeSpace.l) {
                    choices(
                        (1...6).map { LocalDay.adding($0, to: flow.today) }, picked: $day,
                        title: { Self.capital(StoryTime.word(for: $0, today: flow.today)) })
                    choices([10, 13, 18, 20], picked: $hour, title: StoryReminder.clock)
                }
            } footer: {
                NudgeButton("Remind me \(picked.words(today: flow.today))") { onPick(picked) }
                NudgeButton("Back", kind: .quiet) { picksTime = false }
            }
        } else {
            NudgeSheet(title: "When should I remind you?") {
                VStack(spacing: NudgeSpace.s) {
                    if let evening = flow.evening { choice(evening) }
                    choice(flow.morning)
                    ChoiceCard("Pick a time", selected: false) { picksTime = true }
                }
            } footer: {
                NudgeButton("No thanks", kind: .quiet) { onPick(nil) }
            }
        }
    }

    private func choice(_ reminder: StoryReminder) -> some View {
        ChoiceCard(Self.capital(reminder.words(today: flow.today)), selected: false) { onPick(reminder) }
    }

    private func choices<Value: Hashable>(
        _ all: [Value], picked: Binding<Value>, title: @escaping (Value) -> String
    ) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: pillWidth), spacing: NudgeSpace.s)], spacing: NudgeSpace.s) {
            ForEach(all, id: \.self) { value in
                ChoicePill(title(value), selected: picked.wrappedValue == value) { picked.wrappedValue = value }
            }
        }
    }

    private static func capital(_ words: String) -> String { words.prefix(1).uppercased() + words.dropFirst() }
}

/// Back from Messages: Nudge can't see whether you sent it.
struct StoryDidText: View {
    let flow: StoryFlow

    var body: some View {
        StoryPage(title: "Did you text \(flow.name)?", line: "I can't see your messages.") {
        } foot: {
            StoryButton("Yes, I did", action: flow.texted)
            StoryQuietButton("Not yet") { flow.go(to: .text) }
        }
    }
}
