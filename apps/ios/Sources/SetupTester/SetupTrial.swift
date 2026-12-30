#if NUDGE_TEST_ERROR_BUTTON
    import NudgeUI
    import SwiftUI

    /// The looks Tim is choosing between for the first setup (2026-12-30). Throwaway: the one picked gets built properly.
    enum TrialLook: String, CaseIterable, Identifiable {
        case both, tray, morning, modern

        var id: String { rawValue }
        var title: String {
            switch self {
            case .both: "Night into clean sky"
            case .tray: "Painting with a tray"
            case .morning: "Night into morning"
            case .modern: "Clean sky"
            }
        }
        /// Where Nudge's feet are, as a share of the screen's height. The tray moves, so it says its own.
        var feet: CGFloat { self == .morning || self == .both ? 0.33 : 0.215 }
        /// Starts in the clean night with the light, not in the painting.
        var opensClean: Bool { self == .modern || self == .both }
        var detail: String {
            switch self {
            case .both: "Stars, the village, then Today's sky. The light is your friend's."
            case .tray: "The painting fills the screen. Answers come up in glass."
            case .morning: "The painting melts into Today's sky as the sun comes up."
            case .modern: "No painting. Stars, then Today's sky."
            }
        }
    }

    enum TrialStep: Int {
        case hello, hopes, friend, name, question, wish, often, bye

        /// The first and last screens: all picture, a few words, one button.
        var isFullPicture: Bool { self == .hello || self == .bye }
    }

    /// One setup to try: the same questions in every look. It saves nothing and sends nothing.
    struct SetupTrial: View {
        let look: TrialLook
        let onEnd: () -> Void

        @State private var flow = StoryFlow(practice: true)
        @State private var step: TrialStep
        @State private var isOpening: Bool
        @State private var trayTop: CGFloat?
        @State private var trayHeight: CGFloat = 0
        @State private var typed = ""
        @State private var message = ""
        @State private var trick: NudgeFilm.Move?
        @State private var isPicking = false
        @FocusState private var isTyping: Bool
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.dynamicTypeSize) private var letters

        init(look: TrialLook, at step: TrialStep? = nil, onEnd: @escaping () -> Void) {
            self.look = look
            self.onEnd = onEnd
            _step = State(initialValue: step ?? .hello)
            _isOpening = State(initialValue: step == nil)
            if step != nil {
                // Opened part way, for pictures: someone is already picked.
                let flow = StoryFlow(practice: true)
                flow.type(first: "Leo", last: "")
                _flow = State(initialValue: flow)
            }
        }

        private var isTight: Bool { isTyping || letters.isAccessibilitySize }

        var body: some View {
            ZStack {
                TrialScene(
                    look: look, step: step, trayTop: isOpening ? nil : trayTop, isTight: isTight, trick: $trick,
                    friend: isOpening ? nil : .init(name: flow.fullName, photo: flow.photo))
                if !isOpening {
                    if look == .tray { tray } else if step.isFullPicture { fullPicture } else { page }
                }
                if look.opensClean {
                    // It fades out by itself, once it has said hello.
                    if isOpening || step == .hello {
                        ModernOpening(
                            lines: look == .both ? Self.friendsLight : ModernOpening.signal, keepsLight: look == .both,
                            onHello: greet
                        )
                        .allowsHitTesting(isOpening)
                    }
                } else if isOpening {
                    StoryArrival(onAccount: nil, onSkip: skip, onEnd: {})
                        .environment(\.storyLanded, Binding(get: { !isOpening }, set: { if $0 { greet() } }))
                        .transition(.opacity)
                }
            }
            .animation(move, value: step)
            .animation(move, value: isTight)
            // Always a morning, even on a phone set to dark (Tim, 2026-12-30).
            .preferredColorScheme(look == .both ? .light : nil)
            .sensoryFeedback(.selection, trigger: flow.hopes)
            .sensoryFeedback(.impact(weight: .light), trigger: step)
        }

        private var move: Animation {
            reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.7, dampingFraction: 0.86)
        }

        private func greet() { withAnimation(.easeInOut(duration: 0.5)) { isOpening = false } }

        private func skip() {
            step = .hopes
            greet()
        }

        private func go(to next: TrialStep) {
            isTyping = false
            step = next
            if next == .question || next == .bye { trick = .joy }
        }

        private var back: TrialStep? {
            switch step {
            case .hello, .hopes, .bye: nil
            case .friend: .hopes
            case .name, .question: .friend
            case .wish: .question
            case .often: .wish
            }
        }

        // MARK: Where the words sit

        /// White words on the painting, or Today's ink on Today's sky, before the first question and after the last.
        private var fullPicture: some View {
            let (title, line, button) =
                step == .bye
                ? (Self.goodbye, comingBack, "Done")
                : look == .both
                    ? (
                        "I'm Nudge. I followed the light to you.", "One comes on when you think of a friend.",
                        "Hi, Nudge"
                    )
                    : (Self.greeting, Self.reason, "Maybe I was")
            let next = step == .bye ? onEnd : { go(to: .hopes) }
            return Group { full(title, line, button, next) }.id(step)
        }

        private func full(_ title: String, _ line: String, _ button: String, _ next: @escaping () -> Void) -> some View
        {
            VStack(alignment: .leading, spacing: NudgeSpace.s) {
                if look == .morning || (look == .both && step == .hello) {
                    Text(title).storyTitle().arrives(0)
                    Text(line).storyLine().arrives(2)
                    Spacer()
                    StoryButton(button, action: next).arrives(5)
                } else {
                    Spacer()
                    Text(title).font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink).arrives(step == .bye ? 2 : 14)
                    Text(line).font(NudgeFont.reply).foregroundStyle(NudgeColor.inkSoft).arrives(step == .bye ? 4 : 17)
                        .padding(.bottom, NudgeSpace.xxl)
                    NudgeButton(button, action: next).arrives(step == .bye ? 6 : 20)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, NudgeSpace.xxl)
            .padding(.top, 56)
            .padding(.bottom, NudgeSpace.l)
            .transition(.opacity.animation(.easeOut(duration: 0.25)))
        }

        private static let greeting = "I'm Nudge. I heard you from way out there."
        private static let goodbye = "Go live your day."
        private static let reason = "It sounded like you were hoping for something."

        /// What the light is: it comes on when you think of a friend.
        private static let friendsLight = [
            "Far away, Nudge saw a light come on.", "Someone was thinking of a friend.", "So it followed the light.",
            "And it led to you.",
        ]

        /// Cards on Today's sky, under the picture.
        private var page: some View {
            GeometryReader { screen in
                VStack(spacing: 0) {
                    // Just under Nudge's feet, which are measured from the very top of the screen.
                    Color.clear.frame(
                        height: isTight
                            ? 66
                            : (screen.size.height + screen.safeAreaInsets.top + screen.safeAreaInsets.bottom)
                                * look.feet + 4 - screen.safeAreaInsets.top)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            words
                            answers.padding(.top, NudgeSpace.l)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, NudgeSpace.xxl)
                        .padding(.bottom, NudgeSpace.l)
                        .id(step)
                        .transition(.swapped)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollDismissesKeyboard(.interactively)
                    foot.padding(.horizontal, NudgeSpace.xxl).padding(.vertical, NudgeSpace.s)
                }
            }
            .overlay(alignment: .top) { bar.padding(.horizontal, NudgeSpace.l) }
            .transition(.opacity.animation(.easeOut(duration: 0.3).delay(0.35)))
        }

        /// One glass tray that stays and changes its height from question to question. Nudge stands on it.
        private var tray: some View {
            VStack(spacing: 0) {
                Spacer(minLength: isTight ? 70 : 170)
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            if step == .hello {
                                Text(Self.greeting).font(NudgeFont.pageName).foregroundStyle(NudgeColor.ink)
                                    .padding(.bottom, NudgeSpace.s)
                                Text(Self.reason).font(NudgeFont.reply).foregroundStyle(NudgeColor.inkSoft)
                            } else {
                                words
                                answers.padding(.top, NudgeSpace.l)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, NudgeSpace.xl)
                        .padding(.top, NudgeSpace.xxl)
                        .padding(.bottom, step.isFullPicture ? NudgeSpace.xl : NudgeSpace.m)
                        .id(step)
                        .transition(.swapped)
                        .onGeometryChange(for: CGFloat.self) {
                            $0.size.height
                        } action: {
                            trayHeight = $0
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollDismissesKeyboard(.interactively)
                    .frame(maxHeight: trayHeight)
                    Group {
                        if step == .hello { NudgeButton("Maybe I was") { go(to: .hopes) } } else { foot }
                    }
                    .padding(.horizontal, NudgeSpace.xl)
                    .padding(.bottom, NudgeSpace.xl)
                }
                .clipShape(.rect(cornerRadius: NudgeRadius.sheet))
                .glassEffect(
                    .regular.tint(NudgeColor.paper.opacity(0.62)), in: .rect(cornerRadius: NudgeRadius.sheet)
                )
                .onGeometryChange(for: CGFloat.self) {
                    $0.frame(in: .global).minY
                } action: { top in
                    // Hops on once, then rides along: a second spring on top of the tray's own would lag behind it.
                    if trayTop == nil { withAnimation(move) { trayTop = top } } else { trayTop = top }
                }
                .padding(.horizontal, NudgeSpace.s)
            }
            .overlay(alignment: .top) { bar.padding(.horizontal, NudgeSpace.l) }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }

        /// Back, how far you are, and the way out.
        private var bar: some View {
            HStack {
                round("chevron.left", "Back") { if let back { go(to: back) } }.opacity(back == nil ? 0 : 1)
                    .disabled(back == nil)
                Spacer()
                round("xmark", "Close", action: onEnd)
            }
            .opacity(step.isFullPicture ? 0 : 1)
        }

        private func round(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
            Button(action: action) {
                Image(systemName: icon).font(.body.weight(.semibold)).foregroundStyle(NudgeColor.ink)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .frame(width: 44, height: 44)
                    .nudgeChromeGlass(in: .circle, onSoftPage: false)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
        }

        // MARK: What each step says and asks

        private var name: String { flow.name }

        private var words: some View {
            let (title, line): (String, String?) =
                switch step {
                case .hello: ("", nil)
                case .hopes: ("What are you hoping for?", "Pick as many as you like.")
                case .friend:
                    look == .both
                        ? ("Whose light was it?", "Someone you've been thinking about.")
                        : ("Who should we start with?", "One friend is enough for today.")
                case .name: ("What's their name?", nil)
                case .question: (flow.question, "Write it your own way. Short is fine.")
                case .wish: ("What would you like with \(name)?", "Pick any that fit.")
                case .often:
                    (
                        "How often should I bring up \(name)?",
                        look == .both ? "That's how you keep their light on." : "You can change this any time."
                    )
                case .bye:
                    (Self.goodbye, comingBack)
                }
            return VStack(alignment: .leading, spacing: NudgeSpace.s) {
                if step == .question, look == .both {
                    Text("So it was \(name)'s light.").font(NudgeFont.rowTitle).foregroundStyle(NudgeColor.inkSoft)
                } else if step == .question {
                    HStack(spacing: NudgeSpace.s) {
                        FriendFace(name: flow.fullName, photo: flow.photo, size: 32)
                        Text(name).font(NudgeFont.rowTitle).foregroundStyle(NudgeColor.inkSoft)
                    }
                }
                Text(title).font(NudgeFont.pageName).foregroundStyle(NudgeColor.ink)
                    .id(title).transition(.swapped)
                    .accessibilityAddTraits(.isHeader)
                if let line { Text(line).font(NudgeFont.reply).foregroundStyle(NudgeColor.inkSoft) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .arrives(0)
        }

        private var comingBack: String {
            look == .both
                ? "\(name)'s light is on. I'll be back \(back(in: flow.rhythmDays)) to help you keep it that way."
                : "I'll be back \(back(in: flow.rhythmDays)) with a thought about \(name)."
        }

        private func back(in days: Int?) -> String {
            switch days {
            case 7: "next week"
            case 14: "in two weeks"
            case 90: "in three months"
            default: "in a month"
            }
        }

        @ViewBuilder private var answers: some View {
            VStack(alignment: .leading, spacing: 10) {
                switch step {
                case .hello, .bye: EmptyView()
                case .hopes:
                    ForEach(Array(Hope.allCases.enumerated()), id: \.element) { order, hope in
                        TrialRow(title: hope.title, end: .check(flow.hopes.contains(hope))) { flow.toggle(hope) }
                            .arrives(order + 1)
                    }
                case .friend:
                    TrialRow(
                        icon: "person.crop.circle", title: "Choose from Contacts", detail: "Only the one you pick.",
                        end: .arrow
                    ) { Task { await pickContact() } }.arrives(1)
                    TrialRow(icon: "keyboard", title: "Type a name", end: .arrow) { go(to: .name) }.arrives(2)
                case .name:
                    TrialBox(prompt: "First name", text: $typed, isName: true)
                        .focused($isTyping).submitLabel(.done).onSubmit(useName)
                        .onAppear { isTyping = true }
                        .arrives(1)
                case .question:
                    TrialBox(prompt: "Start anywhere", text: $message).focused($isTyping).arrives(1)
                    Button {
                        withAnimation { flow.askAnother() }
                    } label: {
                        Label("Another question", systemImage: "dice").font(NudgeFont.link)
                            .foregroundStyle(NudgeColor.inkSoft).frame(minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .arrives(2)
                case .wish:
                    ForEach(Array(Hope.care.enumerated()), id: \.element) { order, hope in
                        TrialRow(
                            title: hope.withFriend, detail: hope.whatItMeans, end: .check(flow.care.contains(hope))
                        ) { flow.toggleCare(hope) }.arrives(order + 1)
                    }
                case .often:
                    ForEach(Array(StoryFlow.rhythms.enumerated()), id: \.element) { order, days in
                        TrialRow(title: Rhythm.words(days), end: .check(flow.rhythmDays == days)) {
                            flow.pickRhythm(days)
                        }.arrives(order + 1)
                    }
                }
            }
        }

        @ViewBuilder private var foot: some View {
            VStack(spacing: NudgeSpace.xs) {
                switch step {
                case .hello, .friend: EmptyView()
                case .hopes: NudgeButton("Next") { go(to: .friend) }.disabled(flow.hopes.isEmpty)
                case .name: NudgeButton("Next", action: useName).disabled(trimmed.isEmpty)
                case .question:
                    NudgeButton("Text \(name)") { go(to: .wish) }
                    if !isTyping { NudgeButton("Not now", kind: .quiet) { go(to: .wish) } }
                case .wish: NudgeButton("Next") { go(to: .often) }.disabled(flow.care.isEmpty)
                case .often: NudgeButton("Next") { go(to: .bye) }
                case .bye: NudgeButton("Done", action: onEnd)
                }
            }
            .animation(nil, value: step)
        }

        private var trimmed: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }

        private func useName() {
            guard !trimmed.isEmpty else { return }
            flow.type(first: trimmed, last: "")
            go(to: .question)
        }

        private func pickContact() async {
            guard !isPicking else { return }
            isPicking = true
            defer { isPicking = false }
            await ContactAccess.askIfNeeded()
            guard let contact = await ContactPicker.pick() else { return }
            flow.pick(contact)
            go(to: .question)
        }
    }
#endif
