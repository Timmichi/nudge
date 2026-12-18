import NudgeUI
import SwiftUI

/// The chat (specs/010-nudge-agent, task I5; frames Tell/review, Tell/sent, Tell/one-thing): what you sent on the right,
/// Nudge's lines and its cards on the left, and the box at the bottom to add or change something. It opens by itself
/// when you send from the action bar. Nothing is saved until a card's button is tapped.
struct ChatSheet: View {
    @Bindable var store: ChatStore
    /// Talking to Nudge: the listening bar takes the box's place.
    let speaking: Speaking
    /// Your friends' first names, for the suggestions.
    let friendNames: [String]
    /// Opened from the action bar: the box gets the keyboard, as the bare box would.
    var startTyping = false
    /// The keyboard is given once per opening: onAppear runs again when the crisis screen over the chat closes.
    @State private var gaveKeyboard = false
    /// "＋ Promise" in the box: the chat closes and the promise card opens.
    let onPromise: () -> Void
    let close: () -> Void
    @FocusState private var typing: Bool
    @State private var suggestions: [String] = []
    /// The card whose day is being picked, and the day picked so far.
    @State private var pickingDay: UUID?
    @State private var pickedDay = ""
    /// The mail open in iOS's mail sheet, and the feedback card it's for (nil for a Report).
    @State private var mail: SupportMail?
    @State private var mailFor: UUID?

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: NudgeSpace.m) {
                        if store.items.isEmpty { SuggestionChips(suggestions, pick: fill) }
                        ForEach(store.items) { item in row(item).id(item.id) }
                        if store.cooking { NudgeCooking().id("cooking") }
                        if store.waitingOnConsent != nil { consent.id("consent") }
                    }
                    .padding(NudgeSheetSpace.side)
                }
                .defaultScrollAnchor(.bottom)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: store.items.count) { scrollToEnd(scroll) }
                .onChange(of: store.cooking) { scrollToEnd(scroll) }
                .onChange(of: store.waitingOnConsent == nil) { scrollToEnd(scroll) }
            }
            VStack(alignment: .leading, spacing: NudgeChrome.keyboardInset) {
                MakeChips(
                    onSoftPage: true, onPromise: onPromise, onReminder: { store.say("Reminders are coming soon") },
                    onNote: { store.say("Notes are coming soon") })
                if speaking.listeningIn == .chat {
                    ListeningBar(
                        levels: speaking.levels, elapsed: speaking.elapsed, onSoftPage: true,
                        cancel: { Task { await speaking.cancel() } }, finish: { Task { await speaking.finish() } })
                } else {
                    ActionBox(
                        text: $store.draft, listening: false, onSoftPage: true, typing: $typing, onSpeak: speak,
                        onSend: send, tallest: 160)
                }
            }
            .padding(NudgeChrome.keyboardInset)
        }
        // Frosted glass over the sky, like the app's frame; a full-height sheet alone is plain white (Tim, 2026-12-16).
        .nudgeChatPage()
        // Closing the chat while talking, or while the mic starts, throws the recording away. Today's is left alone.
        .onDisappear { Task { await speaking.cancel(in: .chat) } }
        .onAppear {
            store.startFreshIfNewDay()
            suggestions = ChatWords.suggestions(friends: friendNames)
            if startTyping && !gaveKeyboard {
                gaveKeyboard = true
                typing = true
            }
        }
        .fullScreenCover(isPresented: $store.crisisShown) { CrisisScreen { store.crisisShown = false } }
        .supportMail($mail) { if let id = mailFor { store.feedbackSent(id) } }
        .nudgeSheet(
            isPresented: Binding {
                pickingDay != nil
            } set: {
                if !$0 { pickingDay = nil }
            }
        ) { dayPicker }
    }

    private var header: some View {
        HStack(spacing: NudgeSpace.s) {
            NudgeMark(size: 18)
            Text("Nudge").font(NudgeFont.barTitle).foregroundStyle(NudgeColor.ink)
            Spacer(minLength: 0)
            // Hidden while the consent card waits: a new chat would drop your waiting message (from /code-review).
            if !store.items.isEmpty, store.waitingOnConsent == nil {
                Button("New chat") {
                    store.newChat()
                    suggestions = ChatWords.suggestions(friends: friendNames)
                }
                .font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
            }
            Button("Done", action: close).font(NudgeFont.button).foregroundStyle(NudgeColor.ink)
                .padding(.horizontal, NudgeSpace.m).frame(minHeight: 44)
        }
        .padding(.horizontal, NudgeSheetSpace.side).padding(.top, NudgeSpace.l)
    }

    @ViewBuilder private func row(_ item: ChatItem) -> some View {
        switch item.body {
        case .you(let text, _, let change):
            YouSaid(
                text,
                change: change.map { change in ChangeLine(change.words, undone: change.undone) { store.undo(item.id) } }
            )
        case .nudge(let line, let fromAI, _):
            if line == ChatWords.unreachable, store.unanswered != nil {
                Button {
                    Task { await store.tryAgain() }
                } label: {
                    NudgeSaid(line, fromAI: false)
                }.buttonStyle(.plain)
            } else {
                NudgeSaid(line, fromAI: fromAI).reportable(line, id: fromAI ? item.actionId : nil, report: report)
            }
        case .card(let card, let saved?):
            ChatCardSaved(saved).reportable(ChatWords.turn(card, name: store.name), id: item.actionId, report: report)
        case .card(let card, nil):
            cardView(card, id: item.id).reportable(
                ChatWords.turn(card, name: store.name), id: item.actionId, report: report)
        case .suggestions(let list):
            SuggestionChips(list, pick: fill)
        case .feedback(_, true):
            ChatCardSaved("Feedback sent")
        case .feedback(let words, false):
            feedbackCard(words, id: item.id)
        }
    }

    private func cardView(_ card: ProposedCard, id: UUID) -> some View {
        let words = ChatCardWords(card, name: store.name, today: store.today())
        return ChatCard(eyebrow: words.eyebrow) {
            switch card.kind {
            case .promise:
                // No Remind me row yet: a promise's reminder comes with spec 012's I6, linked to the promise.
                ChatPromiseFields(
                    what: card.what.isEmpty ? nil : card.what, details: card.details, who: words.who,
                    whoNeeded: !card.unknownNames.isEmpty || card.needed.contains("friends"), day: words.day,
                    time: card.time.map(PromiseItem.clock),
                    countsAs: card.kindOfPromise, reminder: nil, changed: store.lit[id] ?? []
                ) { part in
                    if part == .day {
                        pickedDay = card.day ?? store.today()
                        pickingDay = id
                    } else {
                        typing = true
                    }
                }
            case .reminder:
                VStack(alignment: .leading, spacing: NudgeSpace.s) {
                    NudgeField("What") { Text(card.what) }
                    FieldGroup {
                        if let day = words.day { FieldRow(systemImage: "calendar", label: "Happens", value: day) }
                        FieldRow(systemImage: "bell", label: "Remind me", value: words.reminder ?? "Needed")
                    }
                }
            case .note:
                ChatNoteFields(line: card.what, friend: card.friendIds.first.map(store.name))
            }
        } footer: {
            NudgeButton(words.button, systemImage: "checkmark", isLoading: store.saving.contains(id)) {
                Task { await store.save(id, savedWords: words.saved) }
            }
            .disabled(!card.ready)
            if let problem = store.problems[id] {
                Text(problem).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft)
            }
        }
    }

    /// Feedback about the app (spec 010, item 10): your words, yours to change, and Send feedback opens iOS's mail sheet
    /// filled in. Nothing goes until you tap Send there.
    private func feedbackCard(_ words: String, id: UUID) -> some View {
        ChatCard(eyebrow: "Feedback for Nudge") {
            NudgeField("Your words") {
                TextField(
                    "Your words",
                    text: Binding {
                        words
                    } set: {
                        store.editFeedback(id, words: $0)
                    }, axis: .vertical)
            }
        } footer: {
            NudgeButton("Send feedback", systemImage: "paperplane") {
                mailFor = id
                mail = .feedback(words)
            }
            .disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func report(_ mail: SupportMail) {
        mailFor = nil
        self.mail = mail
    }

    private var dayPicker: some View {
        VStack(spacing: NudgeSpace.l) {
            DayPicker(selection: $pickedDay, today: store.today(), plans: [:])
            NudgeButton("Done") {
                if let id = pickingDay { store.change(id, day: pickedDay) }
                pickingDay = nil
            }
        }
        .padding(NudgeSheetSpace.side)
    }

    /// The mic (spec 010, "Speaking"): the keyboard goes and the listening bar takes the box's place; after ✓ the words
    /// go in the box, to change or send.
    private func speak() {
        typing = false
        Task {
            await speaking.start(
                in: .chat, into: Speaking.Box(get: { store.draft }, set: { store.draft = $0 }, say: { store.say($0) }))
        }
    }

    /// A suggestion fills the box (spec 010, item 11); nothing is sent until Send.
    private func fill(_ words: String) {
        store.draft = words
        typing = true
    }

    /// While Nudge answers, the words wait in the box.
    private func send() {
        let text = store.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        // The words stay in the box; the chat says what it's waiting for (from /code-review).
        if store.waitingOnConsent != nil { return store.askToAnswerFirst() }
        guard !store.busy else { return }
        guard ChatCalls.length(text) <= ChatCalls.longest else {
            store.say(ChatWords.tooLong(ChatCalls.length(text)))
            return
        }
        store.draft = ""
        Task { await store.send(text) }
    }

    /// Before Allow, the consent sheet's words and buttons as a card at the end of the chat, under your message: the
    /// chat stays open (Tim, 2026-12-16: "something that the user could confirm, instead of just closing the tab out").
    private var consent: some View {
        ChatCard(eyebrow: "Let Nudge use AI?", fromAI: false) {
            Text(AgentConsentSheet.message).font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        } footer: {
            NudgeButton("Allow", systemImage: "checkmark", isLoading: store.allowing) {
                Task { await store.allow() }
            }
            NudgeButton("Not now", kind: .quiet) { Task { await store.notNow() } }.disabled(store.allowing)
        }
    }

    private func scrollToEnd(_ scroll: ScrollViewProxy) {
        withAnimation(NudgeMotion.settle) {
            if store.cooking {
                scroll.scrollTo("cooking", anchor: .bottom)
            } else if store.waitingOnConsent != nil {
                scroll.scrollTo("consent", anchor: .bottom)
            } else if let last = store.items.last {
                scroll.scrollTo(last.id, anchor: .bottom)
            }
        }
    }
}

/// How a card is worded on screen: "New promise · Noah", "Fri, Dec 18", "Fri 6 PM", and the line it becomes once
/// saved.
struct ChatCardWords {
    let eyebrow: String
    let who: String
    let day: String?
    let reminder: String?
    let button: String
    let saved: String

    init(_ card: ProposedCard, name: (String) -> String, today: String) {
        let people = card.friendIds.map(name) + card.unknownNames
        let with = people.isEmpty ? "" : " · \(PromiseItem.joined(people))"
        // Nobody picked by hand: the row asks, as the New promise sheet does (spec 010, "Who").
        let nobody = card.needed.contains("friends") ? "Who's it for?" : "Just you"
        who = people.isEmpty ? nobody : PromiseItem.joined(people)
        day = card.day.map { LocalDay.words($0, .dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
        reminder = card.pings.first.map { ping in
            let first = "\(ChatWords.dayWords(ping.day, today: today)) \(PromiseItem.clock(ping.time))"
            return card.pings.count > 1 ? "\(first) +\(card.pings.count - 1)" : first
        }
        let when = [card.day.map { ChatWords.dayWords($0, today: today) }, card.time.map(PromiseItem.clock)]
            .compactMap { $0 }.joined(separator: ", ")
        switch card.kind {
        case .promise:
            eyebrow = "New promise" + with
            button = "Promise it"
            saved = ["Promised", card.what, when].filter { !$0.isEmpty }.joined(separator: " · ")
        case .reminder:
            eyebrow = "New reminder" + with
            button = "Remind me"
            saved = "Reminder set · \(card.what)"
        case .note:
            eyebrow = "New note line" + with
            button = "Add to notes"
            saved = "Added to today's note · \(card.what)"
        }
    }
}
