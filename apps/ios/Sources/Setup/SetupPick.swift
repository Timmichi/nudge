import NudgeUI
import SwiftUI

/// Step 3: one friend, from Contacts or typed.
struct SetupPickFriend: View {
    let flow: SetupFlow
    /// "I already have an account"; nil in practice, where you're signed in.
    let onAccount: (() -> Void)?
    @State private var typing = false
    @State private var first = ""
    @State private var last = ""
    /// The contact list is up, or on its way.
    @State private var picking = false
    @FocusState private var focused: Bool

    private var fromContacts: SetupChoice {
        SetupChoice(title: "Pick from Contacts", isOff: picking) { Task { await pick() } }
    }

    private var hasAccount: SetupChoice? {
        guard !typing else { return nil }
        return onAccount.map { SetupChoice(title: "I already have an account", action: $0) }
    }

    private var back: (() -> Void)? {
        typing ? { closeName() } : nil
    }

    var body: some View {
        SetupPage(
            title: "Who do you miss?", line: "Pick one friend. You can add more later.",
            main: typing
                ? SetupChoice(
                    title: "Next", isOff: first.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, action: next)
                : fromContacts,
            quiet: typing ? fromContacts : SetupChoice(title: "Type a name", action: type), last: hasAccount,
            back: back
        ) {
            VStack(spacing: NudgeSpace.xxl) {
                if typing {
                    HStack(spacing: NudgeSpace.s) {
                        NudgeField("First name") {
                            NameField(text: $first) {
                                TextField("First name", text: $first).textContentType(.givenName).submitLabel(.next)
                                    .focused($focused).onSubmit(next)
                            }
                        }
                        NudgeField("Last name") {
                            NameField(text: $last) {
                                TextField("Optional", text: $last).textContentType(.familyName).submitLabel(.next)
                                    .onSubmit(next)
                            }
                        }
                    }
                    .padding(.horizontal, NudgeSpace.xxl)
                    .transition(.opacity)
                }
                // The keyboard and the buttons need its room.
                if !typing { SetupAlien() }
            }
            .frame(maxHeight: .infinity, alignment: typing ? .top : .center)
        }
        .onAppear(perform: showName)
    }

    /// Back from the next screen: the friend you picked is still there.
    private func showName() {
        guard !flow.friend.firstName.isEmpty else { return }
        first = flow.friend.firstName
        last = flow.friend.lastName
        typing = true
    }

    private func closeName() {
        flow.closeName()
        focused = false
        withAnimation(NudgeMotion.settle) { typing = false }
    }

    private func type() {
        withAnimation(NudgeMotion.settle) { typing = true }
        focused = true
    }

    private func next() {
        guard !first.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        flow.type(first: first, last: last)
        flow.next(from: .friend)
    }

    /// Asks for Contacts once, so their photo can be read later, then shows iOS's contact picker.
    private func pick() async {
        guard !picking else { return }
        picking = true
        defer { picking = false }
        await ContactAccess.askIfNeeded()
        guard let contact = await ContactPicker.pick() else { return }
        focused = false
        if flow.pick(contact) { return flow.next(from: .friend) }
        // No name in Contacts. One typed before was someone else's.
        first = ""
        last = ""
        type()
    }
}

/// Step 4: how close you are, which sets how often Nudge brings them up. A tap goes on.
struct SetupCloseness: View {
    let flow: SetupFlow
    @State private var picked: Int?

    var body: some View {
        SetupPage(
            title: "How close are you and \(flow.name)?", line: "This sets how often Nudge brings \(flow.name) up.",
            back: flow.back
        ) {
            VStack(spacing: NudgeSpace.s) {
                FriendFace(name: flow.fullName, photo: flow.photo, size: 72)
                if let birthday = flow.friend.birthday {
                    Text("Birthday \(BirthdayField.words(birthday)), from Contacts")
                        .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
                }
                ForEach(Rhythm.closeness, id: \.days) { answer in
                    ChoiceCard(
                        answer.title, subtitle: Rhythm.words(answer.days),
                        selected: (picked ?? flow.friend.rhythmDays) == answer.days
                    ) { pick(answer.days) }
                }
                Text(
                    "Most people have about 5 very close friends, and see them most often. \(flow.name) never sees your answer, and you can change it any time."
                )
                .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft).multilineTextAlignment(.center)
                .padding(.top, NudgeSpace.s)
            }
            .padding(.horizontal, NudgeSpace.xxl)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        // The picked card shows for a moment before the next screen; a second tap in that time does nothing.
        .task(id: picked) {
            guard let picked, (try? await Task.sleep(for: .milliseconds(350))) != nil else { return }
            flow.answer(rhythmDays: picked)
            flow.next(from: .closeness)
        }
    }

    private func pick(_ days: Int) {
        if picked == nil { picked = days }
    }
}

/// Step 5: what's new with them, from a tap or in your own words.
struct SetupWhatsNew: View {
    let flow: SetupFlow
    @State private var words = ""
    @State private var crisisShown = false
    @FocusState private var focused: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    private var typed: String { words.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        SetupPage(
            title: "What’s new with \(flow.name)?", line: "Nudge uses it to help you start the conversation.",
            main: typed.isEmpty ? nil : SetupChoice(title: "Next", action: next),
            quiet: SetupChoice(title: "I’m not sure") { answer(nil) }, back: back
        ) {
            VStack(spacing: NudgeSpace.l) {
                NudgeField("In your own words") {
                    HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.xs) {
                        TextField("Type anything", text: $words).submitLabel(.next).focused($focused).onSubmit(next)
                            .limited($words, to: SetupNews.limit)
                        LimitCounter(text: words, limit: SetupNews.limit).fixedSize()
                    }
                }
                let column = GridItem(.flexible(), spacing: NudgeSpace.s)
                // Two side by side, or one under the other where the largest text needs the width.
                LazyVGrid(
                    columns: textSize.isAccessibilitySize ? [column] : [column, column], spacing: NudgeSpace.s
                ) {
                    ForEach(SetupNews.choices, id: \.words) { choice in
                        ChoicePill(choice.words, selected: flow.news == choice) { answer(choice) }
                    }
                }
                // Only where all of it fits: a small phone's buttons would cut it off.
                Color.clear.overlay {
                    if !focused {
                        ViewThatFits(in: .vertical) {
                            SetupAlien()
                            Color.clear
                        }
                    }
                }
            }
            .padding(.horizontal, NudgeSpace.xxl)
        }
        .onAppear { if case .typed(let before) = flow.news { words = before } }
        .crisisScreen(isPresented: $crisisShown)
    }

    private func next() {
        guard !typed.isEmpty else { return }
        // Right away, not when it's saved: that's after the sign-in, which may never come.
        if CrisisWords.match(typed) { crisisShown = true } else { answer(.typed(typed)) }
    }

    /// What you typed is kept, and what you deleted is gone. Crisis words are never kept.
    private func back() {
        if !typed.isEmpty, !CrisisWords.match(typed) {
            flow.answer(.typed(typed))
        } else if case .typed = flow.news {
            flow.answer(nil)
        }
        flow.back()
    }

    private func answer(_ news: SetupNews?) {
        flow.answer(news)
        flow.next(from: .news)
    }
}

/// The alien, keeping you company on a screen.
struct SetupAlien: View {
    var height: CGFloat = 150

    var body: some View {
        Image.nudgeStanding.resizable().scaledToFit().frame(height: height).modifier(Floating())
            // Room for the bob, so the feet stay clear of a button right below.
            .padding(.bottom, NudgeMotion.Bubbles.floatHeight)
            .accessibilityHidden(true)
    }
}
