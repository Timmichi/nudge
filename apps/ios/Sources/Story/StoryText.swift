import NudgeUI
import SwiftUI

/// Screen 5: a question to get you thinking. You write the text yourself, in Messages, now or when Nudge reminds you.
struct StoryText: View {
    let flow: StoryFlow
    @State private var choosesWhen = false
    @State private var couldNotOpen = false
    @Environment(\.openURL) private var openURL

    private var isNight: Bool { StoryTime.isNight(hour: flow.hour) }

    var body: some View {
        StoryPage(
            title: flow.question, line: "Text them about it, your own way. Short is fine.",
            intro: "So it was \(flow.name)'s light.", back: goBack
        ) {
            VStack(spacing: NudgeSpace.s) {
                StoryRow("\(flow.name) has something coming up", end: .arrow) { flow.go(to: .comingUp) }
                NudgeButton("Another question", systemImage: "dice", kind: .quiet, action: flow.askAnother)
            }
        } foot: {
            if couldNotOpen {
                Text("Couldn't open Messages. Try again.").font(NudgeFont.chip).foregroundStyle(NudgeColor.ink)
            }
            if isNight {
                NudgeButton("Remind me \(flow.morning.words(today: flow.today))") { flow.remind(flow.morning) }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: NudgeSpace.s) {
                        textNow
                        notNow
                    }.fixedSize()
                    VStack(spacing: NudgeSpace.xs) {
                        textNow
                        notNow
                    }
                }
            } else {
                // A very long name would fill the button.
                NudgeButton("Text \(flow.name.count > 18 ? "them" : flow.name)", action: send)
                notNow
            }
        }
        .nudgeSheet(isPresented: $choosesWhen) {
            StoryWhen(flow: flow) { reminder in
                choosesWhen = false
                flow.remind(reminder)
            }
        }
    }

    private var textNow: some View { NudgeButton("Text now", kind: .quiet, action: send) }
    private var notNow: some View { NudgeButton("Not now", kind: .quiet) { choosesWhen = true } }

    private func goBack() {
        if let back = flow.back { flow.go(to: back) }
    }

    private func send() {
        couldNotOpen = false
        let number = TextDraftButtons.textable(flow.numbers)?.digits
        guard let link = TextDraftDesk.messagesLink(to: number, body: "") else {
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
            NudgeButton("Yes, I did", action: flow.texted)
            NudgeButton("Not yet", kind: .quiet) { flow.go(to: .text) }
        }
    }
}
