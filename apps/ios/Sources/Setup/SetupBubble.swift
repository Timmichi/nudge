import NudgeUI
import SwiftUI

/// Step 6: the friend's first bubble, made from what you said. A tap opens what to do about it; once you've done
/// something it bursts, and Nudge says when it brings them up again.
struct SetupBubble: View {
    let flow: SetupFlow
    @State private var showsSheet = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SetupPage(title: title, line: line, main: main, quiet: quiet, back: back) {
            VStack(spacing: NudgeSpace.xl) {
                picture.frame(minHeight: 220)
                SetupAlien()
            }
            .frame(maxHeight: .infinity)
        }
        .sensoryFeedback(.success, trigger: flow.did)
        .nudgeSheet(isPresented: $showsSheet) { SetupDoSheet(flow: flow, done: finish, notNow: skip) }
    }

    private var main: SetupChoice? {
        flow.did == nil ? nil : SetupChoice(title: "Next") { flow.next() }
    }

    private var quiet: SetupChoice? {
        flow.did == nil ? SetupChoice(title: "Not now") { flow.next() } : nil
    }

    private var back: (() -> Void)? {
        flow.did == nil ? { flow.back() } : nil
    }

    /// The bubble, then its stars flying off.
    private var picture: some View {
        ZStack {
            if flow.did == nil {
                Button {
                    showsSheet = true
                } label: {
                    BubbleView(bubble).contentShape(.circle).background { TapRing() }
                }
                .buttonStyle(.plain).modifier(Floating()).transition(.popped)
            } else if !reduceMotion {
                GeometryReader { space in
                    ParticleBurst(origin: CGPoint(x: space.size.width / 2, y: space.size.height / 2), big: true)
                }
                .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }

    private func finish(_ did: CountsAs, asked: Bool) {
        showsSheet = false
        withAnimation(NudgeMotion.settle) { flow.finish(did, asked: asked) }
    }

    private func skip() {
        showsSheet = false
        flow.next()
    }

    private var bubble: Bubble {
        var bubble = Bubble(
            id: "first", kind: .justInTime, eyebrow: "", title: flow.ideas[0].title, stars: CountsAs.mostStars,
            person: .init(name: flow.fullName, shortName: flow.friend.firstName, photo: flow.photo))
        bubble.starsUpTo = true
        return bubble
    }

    private var title: String {
        if let did = flow.didWords { return "You \(did)" }
        return flow.news == nil ? "This is a bubble" : "You told me what’s new"
    }

    private var line: String {
        if flow.did != nil {
            return "That’s what I’m for." + (flow.nextDay.map { " I’ll bring \(flow.name) up again by \($0)." } ?? "")
        }
        return flow.news == nil
            ? "It’s something small to do for a friend. Tap it." : "So here’s something to ask \(flow.name). Tap it."
    }
}

/// "Say hi to Leo", from a tap on the first bubble: an idea, a text or call for real, or what you already did.
struct SetupDoSheet: View {
    let flow: SetupFlow
    /// What you did, and whether it was asking about what's new.
    let done: (CountsAs, Bool) -> Void
    let notNow: () -> Void

    private enum Page: Equatable {
        case ideas, text
        /// Messages or the Phone app opened: Nudge can't see what you did there, so it asks.
        case asking(CountsAs)
    }

    @State private var page = Page.ideas
    @State private var idea = 0
    @State private var text = ""
    @State private var problem: String?
    @FocusState private var editing: Bool
    @Environment(\.openURL) private var openURL

    /// A mobile number first, as for the app's own texts.
    private var number: String? { TextDraftButtons.textable(flow.numbers)?.digits }
    private var callLink: URL? { number.flatMap { ContactNumbers.callLink($0) } }

    var body: some View {
        switch page {
        case .ideas: ideas
        case .text: draft
        case .asking(let kind): asking(kind)
        }
    }

    private var ideas: some View {
        NudgeSheet {
            top("Say hi to \(flow.name)", "Optional. Anything you do counts.")
            SuggestedWords {
                Text(flow.ideas[idea].title)
            } another: {
                Button {
                    idea = (idea + 1) % flow.ideas.count
                } label: {
                    AnotherIdeaLabel()
                }
                .buttonStyle(.plain)
            } reach: {
                if let callLink {
                    TextOrCall(name: flow.name, text: write) {
                        open(callLink, for: .call, orSay: ContactNumbers.refused(number ?? "", .phone))
                    }
                } else {
                    NudgeButton("Text \(flow.name)", systemImage: CountsAs.text.systemImage, action: write)
                }
            }
            problemLine
            SheetGroup("What did you do?") {
                WhatYouDid(stars: CountsAs.worth) { done($0, false) }
            }
        } footer: {
            NudgeButton("Not now", kind: .quiet, action: notNow)
        }
    }

    private func write() {
        text = flow.ideas[idea].text
        problem = nil
        page = .text
    }

    private var draft: some View {
        NudgeSheet {
            top("Text \(flow.name)", hint)
            TextDraft(
                label: "Your text · tap to edit", changesLeft: nil, text: $text, placeholder: "Write your text",
                status: .idle, editing: $editing)
            Text("Nothing goes out until you tap send in Messages.")
                .font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft)
            problemLine
        } footer: {
            NudgeButton("Open Messages", systemImage: CountsAs.text.systemImage) {
                guard let link = TextDraftDesk.messagesLink(to: number, body: text) else { return }
                open(link, for: .text, orSay: "Couldn’t open Messages · Try again")
            }
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            NudgeButton("Back", kind: .quiet) {
                problem = nil
                page = .ideas
            }
        }
    }

    private func asking(_ kind: CountsAs) -> some View {
        NudgeSheet {
            top("Did you \(kind == .call ? "call" : "text") \(flow.name)?", "Nudge can’t see your calls or messages.")
        } footer: {
            NudgeButton("Yes, I did") { done(kind, idea == 0) }
            NudgeButton("Not yet", kind: .quiet) { page = .ideas }
        }
    }

    private func top(_ title: String, _ detail: String) -> some View {
        FriendSheetTop(title, detail: detail, name: flow.fullName, photo: flow.photo)
    }

    /// Your own words can't go in the text by themselves, so they're here to work from.
    private var hint: String {
        if idea == 0, case .typed(let words) = flow.news { return "You told me: “\(words)”. Add it in your own words." }
        return "Change anything you like."
    }

    @ViewBuilder private var problemLine: some View {
        if let problem { Text(problem).font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.inkSoft) }
    }

    private func open(_ link: URL, for kind: CountsAs, orSay refused: String) {
        problem = nil
        openURL(link) { opened in
            if opened { page = .asking(kind) } else { problem = refused }
        }
    }
}

extension CountsAs {
    /// The most any of them earns, for a bubble's "up to 40".
    static let mostStars = allCases.map(\.stars).max() ?? 0

    /// What you did, by itself: "Texted Leo".
    func asAnEntry(with name: String) -> String {
        let words = inASentence(with: name)
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// What you did, in a sentence: "You texted Leo".
    func inASentence(with name: String) -> String {
        switch self {
        case .text: "texted \(name)"
        case .call: "called \(name)"
        case .thinkOfThem: "thought of \(name)"
        case .play: "played with \(name)"
        case .give: "gave \(name) something"
        case .help: "helped \(name)"
        case .meetUp: "met up with \(name)"
        }
    }
}
