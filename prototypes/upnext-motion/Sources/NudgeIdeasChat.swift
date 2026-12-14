import SwiftUI

// MARK: Asking Nudge for ideas (F9's "Ask Nudge" pill, from the nudge's sheet or the ideas picker): a chat with the
// nudge pinned at the top. Nudge opens with three ideas; quick replies or your own words ask for three more. "Use this"
// changes the pinned nudge; Save, or closing the chat, takes it back to the sheet. Nudge's answers are faked from a
// canned pool (Suggestions.ask).

struct NudgeIdeasChat: View {
    let bubble: Bubble
    /// The sheet's What and kind when the chat opened.
    let title: String
    let kind: CatchUpKind
    let farAway: Bool
    @Binding var asks: NudgeAsks
    /// "Use this": the sheet takes it when the chat closes.
    let onUse: (Suggestion) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @State private var what = ""
    @State private var type = CatchUpKind.call
    @State private var used: String?
    @State private var thinking = false
    @State private var draft = ""
    @State private var uses = 0
    @State private var taps = 0
    @FocusState private var focused: Bool

    private var motion: Animation { chromeAnimation(reduceMotion) }
    private var canAsk: Bool { asks.left > 0 && !thinking }

    /// The quick replies above the input, and how each one steers Nudge.
    private enum Reply: String, CaseIterable {
        case lowKey = "Low-key", outdoors = "Outdoors", big = "Big gesture", calls = "Only calls", texts = "Only texts",
             new = "Something new", likeFirst = "More like the first"
    }

    var body: some View {
        VStack(spacing: 0) {
            top
            pinned
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(asks.lines) { line in
                            if line.fromNudge { nudgeLine(line) } else { myLine(line.text) }
                        }
                        if thinking {
                            TypingDots(still: reduceMotion)
                                .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                }
                .defaultScrollAnchor(.bottom)
                .scrollDismissesKeyboard(.interactively)
                .scrollEdgeEffectStyle(.soft, for: .top)
                .onChange(of: asks.lines.count) { _, _ in withAnimation(motion) { proxy.scrollTo("end", anchor: .bottom) } }
                .onChange(of: thinking) { _, _ in withAnimation(motion) { proxy.scrollTo("end", anchor: .bottom) } }
            }
            replies
            input
            Text(asks.left == 0 ? "No asks left today · more tomorrow"
                                : "\(asks.left) ask\(asks.left == 1 ? "" : "s") left today")
                .font(.system(size: 12)).foregroundStyle(Palette.inkSoft)
                .contentTransition(.numericText())
                .padding(.top, 6).padding(.bottom, 6)
        }
        .sensoryFeedback(.selection, trigger: uses)
        .sensoryFeedback(.selection, trigger: taps)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear {
            what = title
            type = kind
        }
        .task { if asks.lines.isEmpty { await open() } }
    }

    // MARK: Top: close, Nudge, Save; then the nudge, pinned

    private var top: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(Palette.inkSoft)
                    .frame(width: 36, height: 36).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .chromeGlass(Circle(), onWhite: true)
            .accessibilityLabel("Close")
            Spacer()
            HStack(spacing: 6) {
                NudgeMark(size: 15)
                Text("Nudge").font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.ink)
            }
            Spacer()
            Button { dismiss() } label: {
                Text("Save").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 16).frame(height: 36)
                    .background(Capsule().fill(Palette.maroon))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 22)
        .padding(.bottom, 12)
    }

    private var pinned: some View {
        HStack(spacing: 12) {
            Image("head-\(bubble.friend)").resizable().scaledToFill()
                .frame(width: 44, height: 44).clipShape(Circle())
                .background(Circle().fill(.white).padding(-2))
            VStack(alignment: .leading, spacing: 3) {
                Text("RHYTHM NUDGE · \(bubble.who.uppercased())")
                    .font(.system(size: 11, weight: .bold)).kerning(1).foregroundStyle(Palette.label)
                ZStack(alignment: .topLeading) {
                    Text(what).font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id(what)
                        .transition(reduceMotion ? .opacity : .push(from: .bottom))
                }
                .clipped()
                HStack(spacing: 4) {
                    Image(systemName: type.icon).font(.system(size: 11, weight: .semibold))
                    Text("Counts as \(type.title) · \(type.stars)").contentTransition(.interpolate)
                    Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(Palette.gold)
                }
                .font(.system(size: 12.5)).foregroundStyle(Palette.inkSoft)
            }
        }
        .padding(12)
        .pageCard(radius: 20)
    }

    // MARK: The conversation

    private func nudgeLine(_ line: ChatLine) -> some View {
        HStack(alignment: .top, spacing: 10) {
            NudgeMark(size: 13)
                .frame(width: 30, height: 30)
                .background(Circle().fill(.white))
                .overlay(Circle().stroke(Palette.ink.opacity(0.06), lineWidth: 1))
            VStack(alignment: .leading, spacing: 8) {
                Text(line.text).font(.system(size: 16)).foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
                ForEach(line.cards.filter { !(farAway && $0.kind.inPerson) }) { s in card(s) }
            }
        }
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    private func myLine(_ text: String) -> some View {
        HStack {
            Spacer(minLength: 60)
            Text(text).font(.system(size: 16)).foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 18).fill(Palette.ink))
        }
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    private func card(_ s: Suggestion) -> some View {
        let on = used == s.text
        return HStack(spacing: 12) {
            Image(systemName: s.kind.icon).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.inkSoft)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 9).fill(Palette.ink.opacity(0.05)))
            VStack(alignment: .leading, spacing: 2) {
                Text(s.text).font(.system(size: 15.5)).foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(s.kind.title) · \(s.kind.stars) stars").font(.system(size: 12)).foregroundStyle(Palette.inkSoft)
            }
            Spacer(minLength: 4)
            if on {
                Label("Using", systemImage: "checkmark")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(Capsule().fill(Palette.ink))
                    .transition(.opacity)
            } else {
                GlassChip(title: "Use this", on: false, height: 32) { use(s) }
                    .transition(.opacity)
            }
        }
        .padding(12)
        .pageCard(radius: 16)
    }

    // MARK: Asking

    private var replies: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Reply.allCases, id: \.self) { r in
                    GlassChip(title: r.rawValue, on: false, height: 32) {
                        taps += 1
                        ask(r)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .disabled(!canAsk)
        .opacity(canAsk ? 1 : 0.45)
        .animation(motion, value: canAsk)
    }

    /// The docked box's field and its mic (the mic just puts you in the field here), or send once there are words.
    private var input: some View {
        HStack(spacing: 8) {
            TextField("Ask for something else…", text: $draft)
                .font(.system(size: 17)).foregroundStyle(Palette.ink)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit(sendTyped)
                .padding(.vertical, 10)
            Button {
                if draft.trimmingCharacters(in: .whitespaces).isEmpty { focused = true } else { sendTyped() }
            } label: {
                let talks = draft.trimmingCharacters(in: .whitespaces).isEmpty
                Image(systemName: talks ? "mic.fill" : "arrow.up")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(talks ? Palette.maroon : .white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(talks ? Palette.maroon.opacity(0.12) : Palette.maroon))
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .disabled(!draft.isEmpty && !canAsk)
            .accessibilityLabel(draft.isEmpty ? "Talk instead" : "Send")
        }
        .padding(.leading, 18).padding(.trailing, 4)
        .frame(minHeight: 44)
        .chromeGlass(RoundedRectangle(cornerRadius: 21), onWhite: true, interactive: false)
        .padding(.horizontal, 12)
        .animation(motion, value: draft.isEmpty)
    }

    private func use(_ s: Suggestion) {
        uses += 1
        onUse(s)
        withAnimation(motion) {
            used = s.text
            what = s.text
            type = s.kind
        }
    }

    /// Nudge's opening three. Opening the chat doesn't use one of the day's asks.
    private func open() async {
        withAnimation(motion) { thinking = true }
        try? await Task.sleep(for: .seconds(0.8))
        let three = Suggestions.ask(kinds: [], vibes: [], words: "", farAway: farAway, seen: asks.seen, round: 0)
        let far = farAway ? " \(bubble.who) lives far away, so no meet-ups." : ""
        answer("Here are three ideas for \(bubble.who).\(far)", three)
    }

    private func ask(_ r: Reply) {
        switch r {
        case .lowKey: send(r.rawValue, reply: "Three low-key ones.", vibes: [.lowKey])
        case .outdoors: send(r.rawValue, reply: "Three to do outside.", vibes: [.outdoors])
        case .big: send(r.rawValue, reply: "Three bigger gestures.", vibes: [.big])
        case .calls: send(r.rawValue, reply: "Three calls.", kinds: [.call])
        case .texts: send(r.rawValue, reply: "Three texts.", kinds: [.text])
        case .new: send(r.rawValue, reply: "Three things you haven't tried.", vibes: [.new])
        case .likeFirst:
            let first = asks.lines.last { $0.fromNudge && !$0.cards.isEmpty }?.cards.first
            send(r.rawValue, reply: first.map { "More like “\($0.text)”." } ?? "Here are three more.",
                 kinds: first.map { [$0.kind] } ?? [], vibes: first.map(Suggestions.vibes) ?? [])
        }
    }

    /// Your own words steer too: a kind or a vibe they name, and the words themselves ("weekend", "office", "cheap").
    private func sendTyped() {
        let text = draft.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, canAsk else { return }
        let w = text.lowercased()
        var kinds: Set<CatchUpKind> = []
        if w.contains("call") || w.contains("phone") { kinds.insert(.call) }
        if w.contains("text") || w.contains("message") { kinds.insert(.text) }
        if w.contains("gift") || w.contains("give") { kinds.insert(.give) }
        if w.contains("play") || w.contains("game") { kinds.insert(.play) }
        if w.contains("pray") { kinds.insert(.think) }
        var vibes: Set<Vibe> = []
        if w.contains("outdoor") || w.contains("outside") || w.contains("park") { vibes.insert(.outdoors) }
        if w.contains("cheap") || w.contains("free") { vibes.insert(.free) }
        if w.contains("quick") { vibes.insert(.quick) }
        if w.contains("low-key") || w.contains("chill") || w.contains("easy") { vibes.insert(.lowKey) }
        if w.contains("big") { vibes.insert(.big) }
        draft = ""
        focused = false
        send(text, reply: "Here's what fits “\(text)”.", kinds: kinds, vibes: vibes, words: w)
    }

    /// Your words go in, Nudge types for a second, then answers with three new cards that follow them.
    private func send(_ text: String, reply: String, kinds: Set<CatchUpKind> = [], vibes: Set<Vibe> = [], words: String = "") {
        guard canAsk else { return }
        let round = 4 - asks.left
        withAnimation(motion) {
            asks.lines.append(ChatLine(fromNudge: false, text: text))
            asks.left -= 1
        }
        Task {
            try? await Task.sleep(for: .seconds(0.3))
            withAnimation(motion) { thinking = true }
            try? await Task.sleep(for: .seconds(1.0))
            var three = Suggestions.ask(kinds: kinds, vibes: vibes, words: words, farAway: farAway,
                                        seen: asks.seen, round: round)
            var said = reply
            // Asked only for what a far-away friend can't do: say so, and offer the rest.
            if three.isEmpty {
                three = Suggestions.ask(kinds: [], vibes: vibes, words: words, farAway: farAway, seen: asks.seen, round: round)
                said = "\(bubble.who) lives far away, so here's what works from there."
            }
            answer(said, three)
        }
    }

    private func answer(_ text: String, _ three: [Suggestion]) {
        withAnimation(motion) {
            thinking = false
            asks.lines.append(ChatLine(fromNudge: true, text: text, cards: three))
            asks.seen.formUnion(three.map(\.text))
        }
    }
}

/// Nudge typing: three dots rising in turn (still with Reduce Motion).
struct TypingDots: View {
    let still: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            NudgeMark(size: 13)
                .frame(width: 30, height: 30)
                .background(Circle().fill(.white))
                .overlay(Circle().stroke(Palette.ink.opacity(0.06), lineWidth: 1))
            TimelineView(.animation(paused: still)) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate
                HStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { i in
                        Circle().fill(Palette.inkSoft.opacity(0.6)).frame(width: 7, height: 7)
                            .offset(y: still ? 0 : -3 * max(0, sin(t * 6 - Double(i) * 0.9)))
                    }
                }
                .padding(.horizontal, 14).frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 17).fill(.white))
            }
        }
        .accessibilityLabel("Nudge is typing")
    }
}
