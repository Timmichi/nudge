import SwiftUI

/// Nudge's ideas in the chat (spec 010, item 7; board "Exploring · asking Nudge for ideas, as a conversation", approved
/// by Tim 2026-12-20): three lines in one message, never cards. Each is the idea's words with its kind's icon; tapping
/// one makes its card, and its line keeps a maroon tick. The quick replies under it ask for three more. Ink, not
/// blue: these are answers in the chat, not a rhythm nudge.
public struct ChatIdeas: View {
    /// One idea's line.
    public struct Idea: Identifiable, Sendable {
        public let id: Int
        let text: String
        let systemImage: String
        let picked: Bool

        /// - Parameters:
        ///   - systemImage: its kind's icon (`CountsAs.systemImage`), or the app's for an idea just for you.
        ///   - picked: its card was made: a maroon tick, and a tap does nothing more.
        public init(id: Int, text: String, systemImage: String, picked: Bool = false) {
            self.id = id
            self.text = text
            self.systemImage = systemImage
            self.picked = picked
        }
    }

    /// The quick replies under each set of ideas (spec 010, item 7).
    public static let quickReplies = [
        "Low-key", "Outdoors", "Big gesture", "Only calls", "Only texts", "Something new", "More like the first",
    ]

    let heading: String
    let ideas: [Idea]
    let pick: (Int) -> Void
    let reply: (String) -> Void
    /// Off only for the snapshot test, which can't draw a scroll view: the replies are cut at the edge instead.
    var scrolls = true

    /// - Parameters:
    ///   - heading: Nudge's line for them: "3 ideas for Noah", "3 texts for Noah", "3 ideas for you". It carries the AI
    ///     tag.
    ///   - pick: an idea's line was tapped.
    ///   - reply: a quick reply was tapped: it's sent as your words.
    public init(heading: String, ideas: [Idea], pick: @escaping (Int) -> Void, reply: @escaping (String) -> Void) {
        self.heading = heading
        self.ideas = ideas
        self.pick = pick
        self.reply = reply
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            HStack(alignment: .top, spacing: NudgeSpace.s) {
                ChatMark()
                message
            }
            .padding(.trailing, NudgeSpace.s)
            replies.padding(.leading, ChatMark.width + NudgeSpace.s)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var message: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.s) {
                Text(heading).font(NudgeFont.text).foregroundStyle(NudgeColor.ink)
                AITag()
            }
            .padding(.bottom, NudgeSpace.xs)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Nudge, written by AI: \(heading)")
            ForEach(Array(ideas.enumerated()), id: \.element.id) { index, idea in
                if index > 0 { Divider().overlay(NudgeColor.chipEdge) }
                line(idea)
            }
        }
        .padding(.leading, NudgeSpace.l).padding(.trailing, NudgeSpace.s).padding(.vertical, NudgeSpace.m)
        .background(NudgeColor.paper, in: RoundedRectangle(cornerRadius: NudgeRadius.field))
        .overlay(RoundedRectangle(cornerRadius: NudgeRadius.field).strokeBorder(NudgeColor.cardEdge))
    }

    private func line(_ idea: Idea) -> some View {
        Button {
            if !idea.picked { pick(idea.id) }
        } label: {
            HStack(spacing: NudgeSpace.m) {
                Image(systemName: idea.systemImage).font(.system(size: 17)).foregroundStyle(NudgeColor.inkSoft)
                    .frame(width: 22).accessibilityHidden(true)
                Text(idea.text).font(NudgeFont.body(16, .semibold, relativeTo: .body)).foregroundStyle(NudgeColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: idea.picked ? "checkmark.circle" : "chevron.right")
                    .font(.system(size: idea.picked ? 19 : 13, weight: idea.picked ? .regular : .semibold))
                    .foregroundStyle(idea.picked ? NudgeColor.maroon : NudgeColor.inkSoft)
                    // One box for the chevron and the taller tick, so a pick never grows its line (the journey caught
                    // 1.3 points).
                    .frame(width: 24, height: 24).accessibilityHidden(true)
            }
            .padding(.vertical, NudgeSpace.m).frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Picked stays ink, as the board draws it: a second tap does nothing (the app's pick ignores it).
        .accessibilityLabel(idea.text)
        .accessibilityValue(idea.picked ? "Picked" : "")
        .accessibilityHint(idea.picked ? "" : "Makes a promise card for it")
    }

    /// Scrolls sideways: they never wrap, so every set of ideas ends the same height.
    @ViewBuilder private var replies: some View {
        let row = HStack(spacing: NudgeSpace.s) {
            ForEach(Self.quickReplies, id: \.self) { words in
                ChatReplyChip(words) { reply(words) }.accessibilityHint("Asks Nudge for 3 more")
            }
        }
        if scrolls {
            ScrollView(.horizontal, showsIndicators: false) { row }.scrollClipDisabled()
        } else {
            // The row at its own width, cut at the edge, as the scroll view shows it before a swipe.
            Color.clear.frame(height: 36).overlay(alignment: .leading) { row.fixedSize() }.clipped()
        }
    }

    func scrolling(_ scrolls: Bool) -> ChatIdeas {
        var ideas = self
        ideas.scrolls = scrolls
        return ideas
    }
}

/// "Who's it for?" answered with a tap (spec 010, item 7): your friends' chips, the one most due first, then Just me.
/// A chip answers as if you'd typed its name.
public struct ChatWhoChips: View {
    let friends: [Bubble.Person]
    let pick: (String) -> Void

    /// The words Just me sends.
    public static let justMe = "Just me"

    /// - Parameters:
    ///   - friends: in the order offered; each sends what its chip calls them ("Noah", "Sam K.").
    ///   - pick: the words to send.
    public init(_ friends: [Bubble.Person], pick: @escaping (String) -> Void) {
        self.friends = friends
        self.pick = pick
    }

    public var body: some View {
        ChipFlow(spacing: NudgeSpace.s) {
            ForEach(Array(friends.enumerated()), id: \.offset) { _, friend in
                Button {
                    pick(friend.calledBy)
                } label: {
                    PersonChip([friend], size: .card).contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(friend.calledBy)
                .accessibilityHint("Ideas for \(friend.calledBy)")
            }
            Button {
                pick(Self.justMe)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "person").font(.system(size: 15)).foregroundStyle(NudgeColor.inkSoft)
                        .frame(width: 28, height: 28)
                    Text(Self.justMe).font(NudgeFont.body(15, .medium, relativeTo: .body))
                        .foregroundStyle(NudgeColor.inkSoft)
                }
                .padding(3).padding(.trailing, 9)
                .background(NudgeColor.paper, in: Capsule())
                .overlay(Capsule().strokeBorder(NudgeColor.chipEdge, lineWidth: 1))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Ideas just for you")
        }
        .padding(.leading, ChatMark.width + NudgeSpace.s)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A quick reply under Nudge's ideas: ink soft, medium weight, on a white pill.
private struct ChatReplyChip: View {
    let words: String
    let action: () -> Void

    init(_ words: String, action: @escaping () -> Void) {
        self.words = words
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(words).font(NudgeFont.body(15, .medium, relativeTo: .subheadline))
                .foregroundStyle(NudgeColor.inkSoft)
                .padding(.horizontal, 14).frame(minHeight: 36)
                .background(NudgeColor.paper, in: Capsule())
                .overlay(Capsule().strokeBorder(NudgeColor.chipEdge))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// "Who's it for?" with its chips, three ideas, and the same with one picked and for you, for previews, the gallery and
/// the snapshot tests.
public struct ChatIdeasStates: View {
    let scrolls: Bool

    /// - Parameter scrolls: off for the snapshot test, which can't draw a scroll view.
    public init(scrolls: Bool = true) { self.scrolls = scrolls }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            NudgeSaid("Who's it for?", fromAI: false)
            ChatWhoChips(
                [
                    .init(name: "Noah Kim"), .init(name: "Priya Shah"), .init(name: "Leo Park"),
                    .init(name: "Sam Lee"), .init(name: "Mom"),
                ]
            ) { _ in }
            ChatIdeas(
                heading: "3 ideas for Noah",
                ideas: [
                    .init(id: 0, text: "Get tacos with Noah", systemImage: CountsAs.meetUp.systemImage),
                    .init(id: 1, text: "Call Noah on his walk home", systemImage: CountsAs.call.systemImage),
                    .init(id: 2, text: "Send Noah the road trip playlist", systemImage: CountsAs.text.systemImage),
                ], pick: { _ in }, reply: { _ in }
            ).scrolling(scrolls)
            ChatIdeas(
                heading: "3 ideas for you",
                ideas: [
                    .init(id: 0, text: "Go for a walk", systemImage: ChatIdeas.forYouImage, picked: true),
                    .init(id: 1, text: "Read for 20 minutes", systemImage: ChatIdeas.forYouImage),
                    .init(id: 2, text: "Cook something new", systemImage: ChatIdeas.forYouImage),
                ], pick: { _ in }, reply: { _ in }
            ).scrolling(scrolls)
        }
    }
}

extension ChatIdeas {
    /// The icon of an idea just for you: it has no Counts as, so no kind's icon (spec 010, item 7).
    public static let forYouImage = "sparkle"
}

#Preview("Chat ideas") {
    ScrollView { ChatIdeasStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
}

#Preview("Chat ideas, dark") {
    ScrollView { ChatIdeasStates().padding(NudgeSheetSpace.side) }.background(NudgeColor.background)
        .preferredColorScheme(.dark)
}
