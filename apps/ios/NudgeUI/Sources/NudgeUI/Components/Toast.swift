import SwiftUI

/// A pill under the day strip (the Toast card, approved 2026-11-28; one format for every pill, board "Exploring · F4
/// promises", d, picked 2026-12-07): a title, or a title and a quieter line under it; stars only in the done moment,
/// right after the title; Undo, with a ring that runs down for 6 s, and at most one more step in words after the title
/// ("Promised for today · Add a time", board "Exploring · one-tap promise", DECIDED 2026-12-15). Ink for what you did or
/// changed, gold only for Kept your word and "Full week ★", magenta for "Let go" over a done while a bubble is held. As wide as its words, 370 pt at most; longer words wrap. The screen places
/// it centred under the strip and takes it away when `NudgeMotion.undoWindow` ends. One that takes another's place is
/// the same pill with new words (`ToastStack`).
public struct Toast: View {
    public enum Style: Sendable {
        /// What you did or changed: white words on ink.
        case ink
        /// Kept your word: brown words on gold.
        case gold
        /// "Let go" over a done or Promise: white words on magenta (spec F6, frame `UpNext/holding-over`).
        case maroon
    }

    let title: String
    let detail: String?
    let ownWords: Bool
    let systemImage: String?
    let stars: Int?
    let star: Bool
    let streak: Int?
    let style: Style
    let next: Next?
    let undo: (() -> Void)?
    let tap: (() -> Void)?
    /// Which message this is: with a new one the pill stays, its words fade over and Undo's ring starts afresh.
    fileprivate(set) var message = ""

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pillSide) private var side

    /// A next step in words after the title, such as "Add a time": quieter than the title, tapped on its own.
    public struct Next {
        let title: String
        let action: () -> Void

        public init(_ title: String, action: @escaping () -> Void) {
            self.title = title
            self.action = action
        }
    }

    /// The widest a pill gets: the screen less 16 pt each side on the smallest iPhone the app is drawn for.
    public static let maxWidth: CGFloat = 370

    /// - Parameters:
    ///   - detail: a quieter second line, only to say why no stars were added ("Full week of stars"), or what was
    ///     changed ("Basketball with Sam").
    ///   - ownWords: `detail` is what someone typed, however long: one line, ending in "…".
    ///   - stars: the stars just earned, shown after the title; nil for none.
    ///   - star: the star alone after the title, with no number ("Full week ★").
    ///   - streak: the streak after the title, past a thin line, with its flame ("Monday cleared | 🔥 42"; frame
    ///     `UpNext/check-in cleared · still`); nil for none.
    ///   - next: a next step after the title ("· Add a time"); nil for none.
    ///   - undo: puts it back; nil for a pill with nothing to undo ("Reminders are coming soon").
    ///   - tap: what a tap anywhere on the pill does ("Couldn't save · Try again"); nil for none.
    public init(
        _ title: String, detail: String? = nil, ownWords: Bool = false, systemImage: String? = nil, stars: Int? = nil,
        star: Bool = false, streak: Int? = nil, style: Style = .ink, next: Next? = nil,
        undo: (() -> Void)? = nil, tap: (() -> Void)? = nil
    ) {
        self.title = title
        self.detail = detail
        self.ownWords = ownWords
        self.systemImage = systemImage
        self.stars = stars
        self.star = star
        self.streak = streak
        self.style = style
        self.next = next
        self.undo = undo
        self.tap = tap
    }

    /// The star in the title: as tall as the title's capitals, growing with the text size.
    @ScaledMetric(relativeTo: .footnote) private var starSize: CGFloat = 14

    private var isGold: Bool { style == .gold }
    private var words: Color { isGold ? NudgeColor.goldInk : .white }

    /// The title, then a star and "+80", as one text so it wraps as one line of words.
    private var titleLine: Text {
        guard let earned else { return Text(title) }
        // A star alone keeps to the title's last word (no-break space); a star and its number may take the next line.
        return star ? Text("\(title)\u{A0}\(earned)") : Text("\(title)  \(earned)")
    }

    /// The star and its number, with a no-break space so a line never ends between them.
    private var earned: Text? {
        // Text sits an image on the baseline; lowered so the star centres on the words' capitals.
        let starArt = Text(RainbowStar.inline(size: starSize)).baselineOffset(-starSize * 0.16)
        guard let stars, stars > 0 else { return star ? starArt : nil }
        // Only the number takes the pill's tint, so nothing can paint the star one colour.
        let count = Text("+\(stars)").foregroundStyle(isGold ? words : NudgeColor.gold)
        return Text("\(starArt)\u{A0}\(count)")
    }

    /// What VoiceOver says: everything the pill shows, in order ("Met up with Sam, 30 stars").
    var spoken: String {
        [
            title, stars.flatMap { $0 > 0 ? "\($0) stars" : nil }, streak.map { "\($0) day streak" }, detail,
        ].compactMap(\.self).joined(
            separator: ", ")
    }

    private static let shape = RoundedRectangle(cornerRadius: 23, style: .continuous)

    public var body: some View {
        ZStack {
            pill
                // With Reduce Motion the whole pill fades over, with no change of width.
                .id(reduceMotion ? message : "").transition(.opacity)
        }
        .frame(maxWidth: Self.maxWidth, alignment: Alignment(horizontal: side, vertical: .center))
        // Bigger than this, "· Add a time" and Undo leave the title no room at all.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .animation(NudgeMotion.settle, value: message)
        .accessibilityElement(children: .contain)
    }

    private var pill: some View {
        ZStack {
            Group {
                if let tap {
                    Button(action: tap) { row(said).contentShape(Self.shape) }.buttonStyle(.plain)
                } else {
                    content
                }
            }
            .id(message).transition(.wordsSwap)
        }
        // While the width eases, words never show past the pill's sides. Taller than the pill, for Undo's 44 pt.
        .mask { Self.shape.padding(.vertical, -10) }
        .background {
            switch style {
            case .ink: Self.shape.fill(NudgeColor.toast)
            case .maroon: Self.shape.fill(NudgeColor.maroonFill)
            case .gold:
                Self.shape.fill(
                    LinearGradient(
                        colors: [NudgeColor.gold, NudgeColor.goldLight], startPoint: .leading, endPoint: .trailing))
            }
        }
        .overlay(Self.shape.strokeBorder(isGold ? .white : NudgeColor.toastEdge, lineWidth: 1).allowsHitTesting(false))
        .shadow(
            color: isGold ? NudgeColor.goldShadow : NudgeColor.softShadow, radius: isGold ? 10 : 8, y: isGold ? 8 : 6
        )
    }

    /// In the place of a page's name there's less room: where the title's longest word would break beside Undo, Undo
    /// goes under the words.
    @ViewBuilder private var content: some View {
        if side == .leading, undo != nil {
            ViewThatFits(in: .horizontal) {
                ZStack(alignment: .leading) {
                    // The narrowest the row gets with every word whole.
                    row(
                        VStack {
                            Text(longestWord)
                            earned
                        }.font(NudgeFont.pill)
                    ).fixedSize().hidden().frame(height: 0)
                    row(said).frame(idealWidth: 0)
                }
                VStack(alignment: .leading, spacing: NudgeSpace.s) {
                    said
                    HStack(spacing: 10) { steps }
                }
                .foregroundStyle(words).padding(.horizontal, 14).padding(.vertical, NudgeSpace.s)
            }
        } else {
            row(said)
        }
    }

    private var longestWord: String { title.components(separatedBy: " ").max { $0.count < $1.count } ?? "" }

    private func row(_ said: some View) -> some View {
        HStack(spacing: 10) {
            if let systemImage {
                Image(systemName: systemImage).font(NudgeFont.pill).accessibilityHidden(true)
            }
            said
            steps
        }
        .foregroundStyle(words)
        .padding(.leading, isGold ? NudgeSpace.l : 14)
        .padding(.trailing, undo == nil ? (isGold ? NudgeSpace.l : 14) : 5)
        .padding(.vertical, detail == nil ? 5 : 6)
        .frame(minHeight: 34)
    }

    private var said: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                titleLine.font(NudgeFont.pill)
                if let detail {
                    Text(detail).font(NudgeFont.pillDetail).foregroundStyle(words.opacity(0.7))
                        .lineLimit(ownWords ? 1 : nil)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if let streak {
                Rectangle().fill(words.opacity(0.3)).frame(width: 1, height: 14)
                StreakFlame(days: streak, size: 15)
                Text("\(streak)").font(NudgeFont.pill).fixedSize()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    @ViewBuilder private var steps: some View {
        if let next {
            Button(action: next.action) {
                // One line, kept whole: the title wraps instead.
                Text("· \(next.title)").font(NudgeFont.pillDetail).foregroundStyle(words.opacity(0.8))
                    .lineLimit(1).fixedSize()
                    // The words are small; the tap area is the full 44.
                    .frame(minHeight: 44).contentShape(Rectangle()).padding(.vertical, -10)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(next.title)
        }
        if let undo { UndoButton(action: undo) }
    }
}

extension AnyTransition {
    /// New words in the place of old ones. The old are gone before the new show, so they never read as one smudge; the
    /// new wait until the pill is nearly as wide as they need, so its edge never cuts them.
    public static var wordsSwap: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.wordsIn), removal: .opacity.animation(.wordsOut))
    }
}

extension Animation {
    static let wordsIn = easeOut(duration: 0.18).delay(0.13)
    static let wordsOut = easeOut(duration: 0.1)
}

/// Undo on a pill: white, with a thin ring round it that runs down while Undo is still possible.
private struct UndoButton: View {
    let action: () -> Void
    @State private var left = 1.0

    var body: some View {
        Button(action: action) {
            Text("Undo").font(NudgeFont.pill).foregroundStyle(NudgeColor.toastActionInk)
                // Kept whole: over a short pill ("Done", "Buy milk") it broke into "Und" and "o".
                .lineLimit(1).fixedSize()
                .padding(.horizontal, NudgeSpace.m).frame(minHeight: 24)
                .background(.white, in: Capsule())
                .overlay {
                    Capsule().inset(by: -3).trim(from: 0, to: left)
                        .stroke(.white.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                }
                // Drawn 24 pt tall; the tap area is the full 44.
                .frame(minHeight: 44).contentShape(Rectangle()).padding(.vertical, -10)
        }
        .buttonStyle(.plain)
        .onAppear {
            withAnimation(.linear(duration: NudgeMotion.undoWindow / .seconds(1))) { left = 0 }
        }
    }
}

/// What a bubble counts as: the seven kinds, with the icon and the done words each shows. The raw values are the
/// API's.
public enum CountsAs: String, CaseIterable, Sendable {
    case text, call
    case thinkOfThem = "think_of_them"
    case play, give, help
    case meetUp = "meet_up"

    public var systemImage: String {
        switch self {
        case .text: "message"
        case .call: "phone"
        case .thinkOfThem: "heart"
        case .play: "gamecontroller"
        case .give: "gift"
        case .help: "hand.raised"
        case .meetUp: "cup.and.saucer"
        }
    }

    /// The kind in words, as its chip and a promise's card say it: "Meet up".
    public var title: String {
        switch self {
        case .text: "Text"
        case .call: "Call"
        case .thinkOfThem: "Think of them"
        case .play: "Play"
        case .give: "Give"
        case .help: "Help"
        case .meetUp: "Meet up"
        }
    }

    /// What the done pill says you did: "Met up with Sam".
    public func done(with name: String) -> String {
        switch self {
        case .text: "Texted \(name)"
        case .call: "Called \(name)"
        case .thinkOfThem: "Thought of \(name)"
        case .play: "Played with \(name)"
        case .give: "Gave to \(name)"
        case .help: "Helped \(name)"
        case .meetUp: "Met up with \(name)"
        }
    }
}

/// The done moment (spec F7, the done pills, 2026-12-07): the first pill says what you did, with its stars and Undo
/// ("Met up with Sam ★ +80"). When Kept your word is earned, a gold
/// pill slides in 8 pt under it 0.4 s later ("Kept your word ★ +40"). When no stars were added the first pill says why
/// on a second line, never a bare zero. Under the one that reaches the week's 800 ("Met up with Sam ★ +30") a gold
/// "Full week ★" slides in, with Kept your word's beat (main spec F7: the limit reads as a win, not a wall; it alone
/// says the week is full, Tim 2026-12-15).
public struct DoneToast: View {
    let kind: CountsAs
    let name: String
    let stars: Int?
    let noStarsBecause: String?
    let keptYourWord: Int?
    let weekFull: Bool
    let undo: () -> Void

    /// - Parameters:
    ///   - kind: what was done.
    ///   - name: the friend's short name, or the friends' ("Noah & Priya").
    ///   - stars: the stars it earned; nil when none were added, with `noStarsBecause` saying why.
    ///   - keptYourWord: the bonus, only when earned.
    ///   - weekFull: this one reached the week's 800.
    public init(
        _ kind: CountsAs, with name: String, stars: Int?, noStarsBecause: String? = nil, keptYourWord: Int? = nil,
        weekFull: Bool = false, undo: @escaping () -> Void
    ) {
        self.kind = kind
        self.name = name
        self.stars = stars
        self.noStarsBecause = noStarsBecause
        self.keptYourWord = keptYourWord
        self.weekFull = weekFull
        self.undo = undo
    }

    /// The first pill: what was done, its stars and Undo.
    var first: Toast {
        Toast(
            kind.done(with: name), detail: noStarsBecause, systemImage: kind.systemImage, stars: stars, undo: undo)
    }

    public var body: some View { stack(message: "") }

    /// The same pills where another message can take their place.
    public func stack(message: String) -> ToastStack {
        ToastStack(first, message: message, keptYourWord: keptYourWord, weekFull: weekFull)
    }
}

/// Where one message can take another's place ("Reminder saved", then "Promised for today · Undo"): the pill stays put,
/// its words fade over and its width eases (Tim, 2026-12-22). The gold pills of a done come in under it.
public struct ToastStack: View {
    var first: Toast
    let keptYourWord: Int?
    let weekFull: Bool
    /// The message whose gold pills are in.
    @State private var bonusFor: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pillSide) private var side

    /// Which message this is.
    public var message: String { first.message }

    /// - Parameter message: the change's id, new for each message.
    public init(_ first: Toast, message: String, keptYourWord: Int? = nil, weekFull: Bool = false) {
        self.first = first
        self.first.message = message
        self.keptYourWord = keptYourWord
        self.weekFull = weekFull
    }

    public var body: some View {
        let bonusShown = bonusFor == first.message
        VStack(alignment: side, spacing: NudgeSpace.s) {
            first.alignmentGuide(.titleRow) { min(($0.height - NudgeChrome.menuSide) / 2, 0) }
            if bonusShown, let keptYourWord {
                Toast("Kept your word", stars: keptYourWord, style: .gold).transition(bonusSwap)
            }
            if bonusShown, weekFull {
                Toast("Full week", star: true, style: .gold).transition(bonusSwap)
            }
        }
        .task(id: keptYourWord != nil || weekFull ? first.message : nil) {
            guard keptYourWord != nil || weekFull else { return }
            guard (try? await Task.sleep(for: NudgeMotion.bonusDelay)) != nil else { return }
            withAnimation(NudgeMotion.settle) { bonusFor = first.message }
        }
    }

    /// In from under the first pill; out where it is, so it never crosses the next message.
    private var bonusSwap: AnyTransition {
        reduceMotion
            ? .opacity : .asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity)
    }
}

/// Every pill, for previews and the gallery: the done cases from the board, then the other pills.
struct ToastStates: View {
    var body: some View {
        VStack(spacing: NudgeSpace.m) {
            DoneToast(.meetUp, with: "Sam", stars: 80, keptYourWord: 40) {}
            DoneToast(.meetUp, with: "Sam", stars: 80, keptYourWord: 5) {}
            DoneToast(.text, with: "Priya", stars: 10) {}
            DoneToast(.call, with: "Leo", stars: 40) {}
            DoneToast(.call, with: "Noah", stars: nil, noStarsBecause: "Already got stars for Noah today") {}
            DoneToast(.call, with: "Noah", stars: nil, noStarsBecause: "Full week of stars") {}
            // The one that reaches the week's 800, then "Full week ★" under it (shown here at once).
            Toast("Met up with Sam", systemImage: CountsAs.meetUp.systemImage, stars: 30) {}
            Toast("Full week", star: true, style: .gold)
            Toast("Moved to Sat", detail: "No Kept your word bonus") {}
            Toast("Called off", detail: "Basketball with Sam") {}
            Toast("Reminders are coming soon")
            // After the check-in (specs/008-stars-streak, "Finishing the check-in").
            Toast("Monday cleared", streak: 42)
            Toast("Monday missed · clear today to keep your streak")
            // After a done, once Undo is gone: the rhythm it renewed (title only, the rhythm's icon, no button).
            Toast("Rhythm with Noah renewed · next due Dec 16", systemImage: "arrow.triangle.2.circlepath")
            Toast("Moved ‘Basketball at the park after work’ to Sat", detail: "No Kept your word bonus") {}
            // One tap on Promise (2026-12-15): a next step in words, then Undo.
            Toast("Promised for today", systemImage: "calendar.badge.checkmark", next: .init("Add a time") {}) {}
            Toast("Promised for Wed · renews rhythm", systemImage: "arrow.triangle.2.circlepath") {}
            // The top while a held bubble is over an action: a done, or setting aside.
            Toast("Let go: did it", systemImage: "checkmark", style: .maroon)
            Toast("Let go: call it off · counts as broken", systemImage: "xmark")
            Toast("Done", detail: ToastOwnWordsStates.long, ownWords: true) {}
            ToastOwnWordsStates()
        }
        .frame(maxWidth: .infinity)
    }
}

/// A long sentence of someone's own on one line, beside a line of the app's own, which wraps. Without Undo, so the
/// snapshot can lock it: Undo's ring runs down from when it appears.
public struct ToastOwnWordsStates: View {
    static let long = "Order a cake for Priya's birthday from the bakery by the station, chocolate with raspberries"

    public init() {}

    public var body: some View {
        VStack(spacing: NudgeSpace.m) {
            Toast("Done", detail: Self.long, ownWords: true)
            Toast(
                "Couldn't save that",
                detail: "That friend isn't on your list anymore. Tap × by their name, then save.")
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview("Toasts") {
    ToastStates().padding(NudgeSpace.l).background(NudgeColor.sky)
}

#Preview("Toasts, dark") {
    ToastStates().padding(NudgeSpace.l).background(NudgeColor.sky).preferredColorScheme(.dark)
}
