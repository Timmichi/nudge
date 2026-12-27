import SwiftUI

/// When a note's chips end in the "+" that adds a tag: on a line about nobody, or always (a whole note's chips, on its
/// own page).
public enum NoteAddSpot: Sendable { case whenEmpty, always }

/// One line of a day's note, with what Nudge read from it underneath (spec 015; board "Notes/today · tags appear",
/// "which Sam" and "the date chip", approved 2026-12-20): who it's about, as tags that appear by themselves, and up to
/// 2 dates code read from its words, with a "?" only when the words were vague (Tim, 2026-12-21). A line about nobody
/// shows the empty spot that adds a tag. Tapping a tag or the date opens its menu, anchored to it, never a sheet of its own.
public struct NoteLine<Words: View>: View {
    let words: Words
    let tags: [NoteTag]
    let dates: [NoteDate]
    let offersSplit: Bool
    let addSpot: NoteAddSpot
    let act: ((NoteLineAction) -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - words: the line itself, as text on a friend's page or a text field on today's page.
    ///   - tags: friends, Me, and any "Sam?" or "Who?" Nudge couldn't settle, in the line's order.
    ///   - dates: code's reading of the date words, in the line's order.
    ///   - addSpot: when the "+" that adds a tag shows.
    ///   - offersSplit: shows Split into lines under the chips. The screen decides: only a line of more than one
    ///     sentence with a "Who?" and someone else on it (spec 015, item 8; board "Split into lines", 2026-12-21).
    ///   - act: what a tap in a menu, or on the add spot, asks for; nil draws the same chips with no menus, as the
    ///     snapshot test needs, since menus aren't drawn off screen.
    public init(
        tags: [NoteTag], dates: [NoteDate] = [], offersSplit: Bool = false, addSpot: NoteAddSpot = .whenEmpty,
        act: ((NoteLineAction) -> Void)?, @ViewBuilder words: () -> Words
    ) {
        self.words = words()
        self.tags = tags
        self.dates = dates
        self.offersSplit = offersSplit
        self.addSpot = addSpot
        self.act = act
    }

    private var showsSpot: Bool { addSpot == .always || (addSpot == .whenEmpty && tags.isEmpty) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Every word shown, however tall the line grows: never cut short to fit.
            words.fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            if showsSpot || !tags.isEmpty || !dates.isEmpty {
                ChipFlow(spacing: 6) {
                    ForEach(tags) { tag in self.tag(tag).transition(NudgeMotion.makingRoom) }
                    if showsSpot { spot.transition(NudgeMotion.makingRoom) }
                    ForEach(Array(dates.enumerated()), id: \.element.shown) { place, date in
                        self.date(date, place: place).transition(NudgeMotion.makingRoom)
                    }
                }
                .animation(reduceMotion ? nil : NudgeMotion.settle, value: tags.map(\.id) + dates.map(\.shown))
            }
            if offersSplit { splitButton }
        }
    }

    /// Split into lines: quiet, under the chips, and fine to leave.
    @ViewBuilder private var splitButton: some View {
        let label = Label("Split into lines", systemImage: "list.bullet")
            .labelStyle(SplitLabelStyle())
            .font(NudgeFont.body(14, .medium, relativeTo: .subheadline))
            .foregroundStyle(NudgeColor.inkSoft)
            .padding(.horizontal, 12).frame(minHeight: 28)
            .background(Capsule().fill(NudgeColor.noteTag))
            .contentShape(Capsule())
        if let act {
            Button {
                act(.split)
            } label: {
                label
            }.buttonStyle(.plain)
        } else {
            label
        }
    }

    /// The chip, opening its menu on a tap when the line can be changed.
    @ViewBuilder
    private func menu(
        _ spoken: String, @ViewBuilder items: (@escaping (NoteLineAction) -> Void) -> some View,
        @ViewBuilder label: () -> some View
    ) -> some View {
        if let act {
            Menu {
                items(act)
            } label: {
                label()
            }.buttonStyle(.plain).accessibilityLabel(spoken)
        } else {
            label().accessibilityElement(children: .ignore).accessibilityLabel(spoken)
        }
    }

    // MARK: Tags

    @ViewBuilder private func tag(_ tag: NoteTag) -> some View {
        switch tag.kind {
        case .friend(let person, let pips):
            menu("About \(person.calledBy)") { act in
                Button("Change who it's about", systemImage: "person.2") { act(.change(tag.id)) }
                Button("Not about \(person.calledBy)", systemImage: "xmark") { act(.remove(tag.id)) }
            } label: {
                pill(person.calledBy) {
                    PersonPhoto(name: person.name, photo: person.photo, size: 22)
                        .overlay {
                            if let pips { Circle().strokeBorder(Pips.color(for: pips), lineWidth: 2) }
                        }
                }
            }
        case .me:
            menu("About you") { act in
                Button("Not about me", systemImage: "xmark") { act(.remove(tag.id)) }
            } label: {
                pill("Me", leading: 4) {
                    Image(systemName: "person.fill").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(NudgeColor.paper)
                        .frame(width: 20, height: 20).background(Circle().fill(NudgeColor.ink))
                }
            }
        case .unsure(let said, let choices):
            unsure(tag.id, chip: "\(said)?", title: "Which \(said)?", choices: choices)
        case .who(let said, let choices):
            unsure(tag.id, chip: "Who?", title: "Who is \"\(said)\"?", choices: choices)
        case .whoNoGuess(let said):
            whoNoGuess(tag.id, said: said)
        }
    }

    /// "Who?" with no friend to guess: the same chip, and a tap opens the screen's friend tray instead of a menu.
    @ViewBuilder private func whoNoGuess(_ id: String, said: String) -> some View {
        let spoken = "Who? Who is \"\(said)\"? Pick one."
        if let act {
            Button {
                act(.answer(id))
            } label: {
                dottedChip("Who?")
            }.buttonStyle(.plain).accessibilityLabel(spoken)
        } else {
            dottedChip("Who?").accessibilityElement(children: .ignore).accessibilityLabel(spoken)
        }
    }

    /// A dotted chip Nudge couldn't settle ("Sam?", "Who?"): its menu lists the friends it could be, then Someone
    /// else… and Not a friend (board "note dates without a ?, and one long block", 2026-12-21).
    private func unsure(_ id: String, chip: String, title: String, choices: [Bubble.Person]) -> some View {
        menu("\(chip) \(title) Pick one.") { act in
            Section(title) {
                ForEach(Array(choices.enumerated()), id: \.offset) { index, person in
                    Button(person.name) { act(.pick(id, index)) }
                }
                Button("Someone else…", systemImage: "person.2") { act(.change(id)) }
                Button("Not a friend", systemImage: "xmark") { act(.remove(id)) }
            }
        } label: {
            dottedChip(chip)
        }
    }

    private func dottedChip(_ words: String) -> some View {
        Text(words).font(NudgeFont.body(14, .bold, relativeTo: .subheadline))
            .foregroundStyle(NudgeColor.inkSoft)
            .padding(.horizontal, 10).frame(minHeight: 26)
            .overlay(Capsule().strokeBorder(NudgeColor.inkSoft, style: dotted))
            .contentShape(Capsule())
    }

    /// A tag's pill: its picture, then the name.
    private func pill(_ name: String, leading: CGFloat = 2, @ViewBuilder picture: () -> some View) -> some View {
        HStack(spacing: 4) {
            picture()
            // No line limit: at the largest text sizes a long name wraps inside its chip, never cut with "…".
            Text(name).font(NudgeFont.body(14, .bold, relativeTo: .subheadline)).foregroundStyle(NudgeColor.ink)
        }
        .padding(.leading, leading).padding(.trailing, 9).padding(.vertical, 2)
        .frame(minHeight: 26)
        .background(Capsule().fill(NudgeColor.noteTag))
        .contentShape(Capsule())
    }

    /// The empty spot at the end of a line about nobody: tap it to tag a friend or Me.
    @ViewBuilder private var spot: some View {
        let spot = Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(NudgeColor.quiet)
            .frame(width: 26, height: 26)
            .overlay(Circle().strokeBorder(NudgeColor.noteTagSpot, style: dotted))
            .contentShape(Circle())
        if let act {
            Button {
                act(.add)
            } label: {
                spot
            }.buttonStyle(.plain).accessibilityLabel("Add a tag")
        } else {
            spot.accessibilityHidden(true)
        }
    }

    private var dotted: StrokeStyle { StrokeStyle(lineWidth: 1.2, dash: [3, 3]) }

    // MARK: Date

    /// A date chip; `place` is its order on the line (0 or 1). Guessed and sure look the same apart from the "?".
    private func date(_ date: NoteDate, place: Int) -> some View {
        menu(date.sure ? "Date, \(date.shown)" : "Date, \(date.shown), not checked yet") { act in
            Section(date.reading) {
                if !date.sure { Button("That's right", systemImage: "checkmark") { act(.confirmDate(place)) } }
                Button("Pick another day or week", systemImage: "calendar") { act(.pickDate(place)) }
                Button("No date", systemImage: "xmark") { act(.noDate(place)) }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "calendar").font(.system(size: 11, weight: .semibold))
                Text(date.sure ? date.shown : "\(date.shown)?")
            }
            .font(NudgeFont.body(13, .bold, relativeTo: .footnote))
            .foregroundStyle(NudgeColor.inkSoft)
            .padding(.leading, 8).padding(.trailing, 10).frame(minHeight: 26)
            .background(Capsule().fill(NudgeColor.paper))
            .overlay(Capsule().strokeBorder(NudgeColor.chipEdge, lineWidth: 1))
            .contentShape(Capsule())
        }
    }
}

extension NoteLine where Words == Text {
    /// A line shown as text: on a friend's page, or in the gallery.
    public init(
        _ text: String, tags: [NoteTag], dates: [NoteDate] = [], offersSplit: Bool = false,
        act: ((NoteLineAction) -> Void)?
    ) {
        self.init(tags: tags, dates: dates, offersSplit: offersSplit, act: act) {
            Text(text).font(NoteLineFont.words).foregroundStyle(NudgeColor.ink)
        }
    }
}

/// A note's words: 17 pt on its own page, and the app's regular 15 pt in the list (Tim, 2026-12-24).
public enum NoteLineFont {
    public static let words = NudgeFont.body(17, .regular, relativeTo: .body)
    /// A note's words in the list.
    static let row = NudgeFont.text
    /// Between the rows of a line that wraps, on a note's own page.
    public static let pageSpacing: CGFloat = 3
}

/// Who a line is tagged to.
public struct NoteTag: Identifiable, Sendable {
    public enum Kind: Sendable {
        /// A friend, with their pips for the ring round their face; nil for no ring, as in the running list.
        case friend(Bubble.Person, pips: Int?)
        /// You: a practical fact about yourself (spec 015, decision 2).
        case me
        /// Nudge couldn't tell which friend the name means ("Sam", with two Sams): the friends it could be.
        case unsure(said: String, choices: [Bubble.Person])
        /// Nudge couldn't tell who the words mean ("she", "her sister"): the friends it thinks likely, at least one.
        case who(said: String, choices: [Bubble.Person])
        /// The same with no likely friend: every friend is offered, in a tray.
        case whoNoGuess(said: String)
    }

    public let id: String
    public let kind: Kind

    public init(id: String, _ kind: Kind) {
        self.id = id
        self.kind = kind
    }
}

/// The date code read from a line's words.
public struct NoteDate: Sendable {
    /// On the chip: "Mon Jan 4", "Week of Dec 28", "Jan 3 to 10".
    public let shown: String
    /// Over the menu: what was read and against which day ("\"Next week\", written Mon Dec 21, reads as the week of
    /// Mon Dec 28.").
    public let reading: String
    /// The words named the day ("Jan 3 to 10", "Friday"), or you confirmed it: no "?" on the chip and no That's right
    /// in the menu. Vague words ("next week", "this weekend", "March") are Nudge's guess and keep the "?" until a tap.
    public let sure: Bool

    public init(shown: String, reading: String, sure: Bool = false) {
        self.shown = shown
        self.reading = reading
        self.sure = sure
    }
}

/// What a tap on a note line asks for. Tag ids are `NoteTag.id`.
public enum NoteLineAction: Equatable, Sendable {
    /// Not about this friend, Me, or ("Not a friend") anyone Nudge wasn't sure of.
    case remove(String)
    /// Another friend instead of this one; on "Sam?" or "Who?", Someone else….
    case change(String)
    /// The friend picked for a "Sam?", by their place in its choices.
    case pick(String, Int)
    /// A "Who?" with no friend to guess: pick from every friend, or Not a friend.
    case answer(String)
    /// The empty spot: tag a friend or Me.
    case add
    /// Split into lines: the screen cuts the line at its sentence ends and shows "Split into 5 lines" with Undo.
    case split
    /// The date chip at this place on the line (0 or 1).
    case confirmDate(Int)
    case pickDate(Int)
    case noDate(Int)
}

/// The board's lines (Notes/today · tags appear), for the gallery, the previews and the snapshot test.
public struct NoteLineStates: View {
    let act: ((NoteLineAction) -> Void)?
    let longestOnly: Bool

    /// - Parameters:
    ///   - act: nil draws the chips with no menus, as the snapshot test needs.
    ///   - longestOnly: only the lines with the widest chips, for the large text snapshot (every line at that size is
    ///     a picture over the 200 KB limit for images in git).
    public init(act: ((NoteLineAction) -> Void)? = nil, longestOnly: Bool = false) {
        self.act = act
        self.longestOnly = longestOnly
    }

    private static let samKim = Bubble.Person(name: "Sam Kim")
    private static let samOrtiz = Bubble.Person(name: "Sam Ortiz", photo: SampleFace.named("sam"))

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            if !longestOnly {
                NoteLine(
                    "Priya got the Figma job, starts Jan 4.", tags: [.init(id: "1", .friend(.priya, pips: 4))],
                    dates: [.init(shown: "Mon Jan 4", reading: "\"Jan 4\", written Mon Dec 21.", sure: true)],
                    act: act)
                NoteLine(
                    "She's been vegetarian since last year.", tags: [.init(id: "2", .friend(.priya, pips: 4))],
                    act: act)
            }
            NoteLine(
                "Noah has an interview next week, he's nervous.", tags: [.init(id: "3", .friend(.noah, pips: 2))],
                dates: [
                    .init(
                        shown: "Week of Dec 28",
                        reading: "\"Next week\", written Mon Dec 21, reads as the week of Mon Dec 28.")
                ],
                act: act)
            NoteLine(
                "Sam said he'd bring the tent for the camping trip.",
                tags: [.init(id: "4", .unsure(said: "Sam", choices: [Self.samOrtiz, Self.samKim]))], act: act)
            if !longestOnly {
                NoteLine(
                    "I'm away Jan 3 to 10.", tags: [.init(id: "5", .me)],
                    dates: [.init(shown: "Jan 3 to 10", reading: "\"Jan 3 to 10\", written Mon Dec 21.", sure: true)],
                    act: act)
                NoteLine("Need to try that lemon pasta recipe.", tags: [], act: act)
            }
            NoteLine(
                "Dinner with Priya and Noah on Friday, and his sister visits sometime next month.",
                tags: [.init(id: "6", .friend(.priya, pips: 4)), .init(id: "7", .friend(.noah, pips: 2))],
                dates: [
                    .init(shown: "Fri Dec 25", reading: "\"Friday\", written Mon Dec 21.", sure: true),
                    .init(
                        shown: "January",
                        reading: "\"Sometime next month\", written Mon Dec 21, reads as January."),
                ],
                act: act)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The board's "Who?" lines (note dates without a ?, and one long block, 2026-12-21): one paragraph where "she" could
/// be Priya or Maya, then the same words as lines, for the gallery, the previews and the snapshot test.
public struct NoteLineWhoStates: View {
    let act: ((NoteLineAction) -> Void)?
    let offersSplit: Bool

    /// - Parameters:
    ///   - act: nil draws the chips with no menus, as the snapshot test needs.
    ///   - offersSplit: the paragraph shows Split into lines, as on the board "Split into lines".
    public init(act: ((NoteLineAction) -> Void)? = nil, offersSplit: Bool = false) {
        self.act = act
        self.offersSplit = offersSplit
    }

    private static let maya = Bubble.Person(name: "Maya")
    private static let saturday = NoteDate(
        shown: "Sat Dec 26", reading: "\"Saturday\", written Mon Dec 21.", sure: true)
    private static let january = NoteDate(
        shown: "January", reading: "\"Sometime next month\", written Mon Dec 21, reads as January.")

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            NoteLine(
                "Had coffee with Noah today. He's finally moving into the new place on Saturday and she said she'd come "
                    + "help, which would be nice. Her sister is in town sometime next month and wants to meet everyone.",
                tags: [
                    .init(id: "1", .friend(.noah, pips: 2)),
                    .init(id: "2", .who(said: "she", choices: [.priya, Self.maya])),
                ],
                dates: [Self.saturday, Self.january], offersSplit: offersSplit, act: act)
            NoteLine(
                "Her sister is in town sometime next month and wants to meet everyone.",
                tags: [.init(id: "3", .who(said: "her sister", choices: [.priya, Self.maya]))], dates: [Self.january],
                act: act)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The icon a little smaller than the words, as on the board.
private struct SplitLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

#Preview("Split into lines") {
    VStack(spacing: NudgeSpace.l) {
        NoteLineWhoStates(act: { _ in }, offersSplit: true)
        Toast("Split into 5 lines", style: .ink, undo: {})
    }.padding(22).nudgeSoftPage()
}

#Preview("Who?") {
    NoteLineWhoStates { _ in }.padding(22).nudgeSoftPage()
}

#Preview("Note lines") {
    NoteLineStates { _ in }.padding(22).nudgeSoftPage()
}

#Preview("Note lines, dark") {
    NoteLineStates { _ in }.padding(22).nudgeSoftPage().preferredColorScheme(.dark)
}

#Preview("Note lines, large text") {
    NoteLineStates { _ in }.padding(22).nudgeSoftPage().dynamicTypeSize(.accessibility2)
}
