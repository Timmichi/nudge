import SwiftUI

/// Where "New day" moves a reminder that's 3 days late (spec F11a, "Still need it?").
public enum ReminderNewDay: CaseIterable, Sendable {
    case tomorrow
    /// The coming Saturday (on a Saturday or Sunday, the next one).
    case thisWeekend
    /// Next Monday.
    case nextWeek
    /// Out of the tray, into Coming up's "No day yet"; it never asks again.
    case noDayYet

    public var title: String {
        switch self {
        case .tomorrow: "Tomorrow"
        case .thisWeekend: "This weekend"
        case .nextWeek: "Next week"
        case .noDayYet: "No day yet"
        }
    }
}

/// The row's colour as a swipe fills it: one colour, since green laid over white shows a pale edge. Animatable and kept
/// between plain and green: the spring home overshoots, which turned the row purple for a moment.
private struct RowFill: View, Animatable {
    var green: Double
    let plain: Color

    nonisolated var animatableData: Double {
        get { green }
        set { green = newValue }
    }

    var body: some View {
        // All green, it's the very green the row uncovers; mixed, it comes out a shade off.
        ReminderRow.shape.fill(
            green >= 1 ? NudgeColor.swipeDone : plain.mix(with: NudgeColor.swipeDone, by: max(green, 0)))
    }
}

/// One reminder in Today's tray (the approved `ReminderRow` design, 2026-11-28; board "Exploring · quick reminders",
/// 2026-12-21): a box to tick, the friend's face (none for Just me), what, with the full width, and under it one quiet
/// line with when and who it's for ("6 PM · Sam"), then a note mark when it has details, then a pencil that opens its
/// whole card (Tim, 2026-12-22). The words, the time, the name, the face and the pencil each say when they're tapped;
/// while the words change, they're a field in a white row at the same height, and Return saves them. The tray's screen
/// adds the swipes, the details bubble (`ReminderDetailsPeek`) and the menu
/// (`ReminderRowMenu`). Ticking acts at once; the screen shows the Undo toast.
///
/// One that repeats says how often at the end of the quiet line, after the repeat icon ("Pings 9 AM · Just me · Every
/// day"; specs/016-repeats, rule 1). It's the first to be cut on a long line, and its tap opens the card.
///
/// As it's swiped right, the row fills with green, its words and icons turn white, and past the line it reads as done
/// (struck through, a filled check), as in the motion prototype (Tim, 2026-12-22); `Swiping` says how far.
///
/// 3 days after its day, still unticked, the row asks "Still need it?" with New day (its four choices), Done and
/// Delete, each acting at once (spec F11a; no frame yet, so this is a proposal in the tray's own language).
public struct ReminderRow: View {
    /// A reminder 3 or more days past its day, with what its answers do. New day and Delete come with it, so a late
    /// row can't be made without them.
    public struct Late {
        let days: Int
        let newDay: (ReminderNewDay) -> Void
        let delete: () -> Void

        /// - Parameter days: how many days past its day; the row asks only from 3 on.
        public init(days: Int, newDay: @escaping (ReminderNewDay) -> Void, delete: @escaping () -> Void) {
            self.days = days
            self.newDay = newDay
            self.delete = delete
        }
    }

    /// What was tapped: the words, the time, the name or face, or the pencil (its whole card).
    public enum Part: Sendable { case words, time, who, card }

    /// Where the note mark is, for the screen that draws the details bubble with its tail at the mark. Every row with
    /// details sends its own; read it on the row.
    public struct NoteMarkKey: PreferenceKey {
        public static let defaultValue: Anchor<CGRect>? = nil

        public static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
            value = value ?? nextValue()
        }
    }

    /// How far a swipe to tick it has gone: `fill` is how much green fills the row (0 to 1, all of it once ticked),
    /// `flips` that it's past the line and reads as the other way (done, or not done for a done one).
    public struct Swiping: Equatable, Sendable {
        let fill: Double
        let flips: Bool

        public init(fill: Double, flips: Bool) {
            self.fill = fill
            self.flips = flips
        }

        public static let none = Swiping(fill: 0, flips: false)
    }

    /// A pill, as in the motion prototype; at least its 54 points tall.
    public static let shape = RoundedRectangle(cornerRadius: 27, style: .continuous)
    static let height: CGFloat = 54

    /// The words being changed in the row, and what saves them (Return, or the keyboard going).
    public struct Changing {
        let words: Binding<String>
        let done: () -> Void

        public init(words: Binding<String>, done: @escaping () -> Void) {
            self.words = words
            self.done = done
        }
    }

    let what: String
    let due: String?
    let ping: String?
    let who: String?
    let repeats: String?
    let person: Bubble.Person?
    let late: Late?
    let done: Bool
    let tick: () -> Void
    let peek: (() -> Void)?
    let open: ((Part) -> Void)?
    let changing: Changing?
    let swiping: Swiping
    let lit: Bool
    /// New day was tapped: its four choices show in the row in place of the answers.
    @State private var choosingDay: Bool
    @FocusState private var typing: Bool
    /// The least of a cut name that's worth showing (" · Gra…").
    @ScaledMetric(relativeTo: .caption) private var nameRoom: CGFloat = 44
    /// The least of how often it repeats that's worth showing ("Every…").
    @ScaledMetric(relativeTo: .caption) private var repeatsRoom: CGFloat = 40

    /// - Parameters:
    ///   - due: when it's due, first on the quiet line under it ("Due today", "Was due Mon", "No day yet"); nil when its
    ///     ping says enough (one that repeats, on its day).
    ///   - ping: its ping, after a small bell ("Pings 6 PM", "Pinged Sat 9 AM"); nil for none.
    ///   - who: who it's for, after the time ("Sam", "Just me"); nil while its friend isn't known.
    ///   - repeats: how often it comes back, last on the line ("Every day"); nil when it doesn't.
    ///   - person: the friend whose face shows; nil for Just me.
    ///   - late: how late it is and what New day and Delete do; nil when it isn't late.
    ///   - done: ticked, for the moment before it leaves the tray.
    ///   - peek: it has details: the note mark shows, and tapping it runs this; nil for none.
    ///   - open: the words, the time, the name or face, or the pencil was tapped; nil takes no taps there and shows no
    ///     pencil.
    ///   - changing: the words are being changed; the field gets the keyboard as it shows.
    ///   - swiping: how far a swipe to tick it has gone.
    ///   - lit: its due day and pings are changing in the tray under it: pink with a maroon edge, the due part bold.
    public init(
        what: String, due: String?, ping: String? = nil, who: String?, repeats: String? = nil,
        person: Bubble.Person?, late: Late? = nil, done: Bool = false, tick: @escaping () -> Void,
        peek: (() -> Void)? = nil, open: ((Part) -> Void)? = nil,
        changing: Changing? = nil, swiping: Swiping = .none, lit: Bool = false
    ) {
        self.what = what
        self.due = due
        self.ping = ping
        self.who = who
        self.repeats = repeats
        self.person = person
        self.late = late
        self.done = done
        self.tick = tick
        self.peek = peek
        self.open = open
        self.changing = changing
        self.swiping = swiping
        self.lit = lit
        _choosingDay = State(initialValue: false)
    }

    /// Late, with New day's choices already showing, for the snapshot tests (which can't tap).
    init(lateChoosingDay what: String, due: String, who: String, person: Bubble.Person?) {
        self.init(
            what: what, due: due, who: who, person: person, late: Late(days: 3, newDay: { _ in }, delete: {}),
            tick: {}, open: { _ in })
        _choosingDay = State(initialValue: true)
    }

    /// Ticked, or swiped past the line (a done one, past it, reads as not done).
    private var looksDone: Bool { done != swiping.flips }
    /// Its words and icons are white on the green.
    private var onGreen: Bool { swiping.fill > NudgeMotion.Swipe.whiteAt }
    private var soft: Color { onGreen ? NudgeColor.onFill.opacity(0.85) : NudgeColor.inkSoft }

    /// Late enough to ask, and not ticked (a ticked row is on its way out).
    private var asking: Late? {
        guard let late, late.days >= 3, !done else { return nil }
        return late
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            HStack(spacing: 10) {
                tickBox
                if let person {
                    // The name after the time says it for VoiceOver.
                    tappable(.who) { PersonPhoto(name: person.name, photo: person.photo, size: 26) }
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Group {
                        if let changing {
                            field(changing)
                        } else {
                            tappable(.words) { title.frame(maxWidth: .infinity, alignment: .leading) }
                                .accessibilityHint(open == nil ? "" : "Change the words")
                        }
                    }
                    // Over the quiet line: where the pencil's or note mark's tap area reaches up onto the words, a tap
                    // there is the words'.
                    .zIndex(1)
                    HStack(spacing: 5) {
                        // Too long for the line, how often it repeats is cut first, then the name, which goes when only
                        // a letter of it would show, then the ping gets a line of its own.
                        ViewThatFits(in: .horizontal) {
                            if repeats != nil { quietWords(cutRepeats: false) }
                            quietWords()
                            quietWords(room: nameRoom)
                            quietWords(named: false)
                            quietWords(named: false, stacked: true)
                        }
                        if let peek {
                            Text("·").accessibilityHidden(true)
                            NoteMark(onGreen: onGreen, action: peek)
                                .anchorPreference(key: NoteMarkKey.self, value: .bounds) { $0 }
                        }
                        // Last on the line, at a fixed size: a long name is cut short before it moves.
                        if let open {
                            PencilMark(what: what) { open(.card) }.padding(.leading, NudgeSpace.s)
                        }
                    }
                    .font(quietFont).foregroundStyle(soft)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let asking { stillNeedIt(asking) }
        }
        .padding(.vertical, NudgeSpace.s).padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .leading)
        .background {
            RowFill(green: swiping.fill, plain: changing == nil ? NudgeColor.trayRow : NudgeColor.paper)
            if lit { Self.shape.fill(NudgeColor.openRow) }
        }
        .overlay {
            if changing != nil {
                Self.shape.strokeBorder(NudgeColor.quiet, lineWidth: 1)
            } else if lit {
                Self.shape.strokeBorder(NudgeColor.maroon, lineWidth: 1.5)
            }
        }
        .contentShape(Self.shape)
        // Done, it's faded until a swipe moves it (the prototype's).
        .opacity(done && swiping == .none ? 0.62 : 1)
        // Ticked with the choices open: close them, so Undo brings back "Still need it?".
        .onChange(of: done) { _, ticked in
            if ticked { choosingDay = false }
        }
    }

    /// What it is, and when it's late "· 3 days late" after it in ink soft.
    private var title: some View {
        let ink = onGreen ? NudgeColor.onFill : done ? NudgeColor.inkSoft : NudgeColor.ink
        let words = Text(what).foregroundStyle(ink)
        let lateWords = Text(asking.map { " · \($0.days) days late" } ?? "").foregroundStyle(soft)
        return Text("\(words)\(lateWords)")
            .font(NudgeFont.body(14, .bold, relativeTo: .subheadline))
            .strikethrough(looksDone, color: onGreen ? NudgeColor.onFill : NudgeColor.inkSoft)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The words in a field that wraps as the title does, so the row keeps its height (from /code-review): one line, at
    /// most the server's 140, and Return saves, as on the card. The keyboard going saves too.
    private func field(_ changing: Changing) -> some View {
        TextField("What", text: changing.words, axis: .vertical)
            .submitLabel(.done)
            .font(NudgeFont.body(14, .bold, relativeTo: .subheadline)).foregroundStyle(NudgeColor.ink)
            .tint(NudgeColor.maroon)
            .focused($typing)
            .oneLine(changing.words, limit: reminderWhatLimit, onReturn: changing.done)
            .onAppear { typing = true }
            .onChange(of: typing) { _, now in
                if !now { changing.done() }
            }
    }

    /// When it's due, its ping, who it's for and how often it repeats. `room`: the least width a name too long for the
    /// line is cut to. Not `named`, only VoiceOver says the name. `stacked`: each on a line of its own.
    private func quietWords(
        named: Bool = true, room: CGFloat? = nil, stacked: Bool = false, cutRepeats: Bool = true
    ) -> some View {
        let name = who.flatMap { $0.isEmpty ? nil : $0 }
        let line =
            stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 1)) : AnyLayout(HStackLayout(spacing: 0))
        return line {
            HStack(spacing: 0) {
                tappable(.time) {
                    line {
                        if let due { Text(due).font(timeFont).foregroundStyle(timeInk) }
                        if let ping {
                            HStack(spacing: 0) {
                                if due != nil, !stacked { Text(" · ") }
                                Image(systemName: "bell").padding(.trailing, 3)
                                Text(ping)
                            }
                            .font(due == nil ? timeFont : quietFont).foregroundStyle(due == nil ? timeInk : soft)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel([due, ping, named ? nil : name].compactMap { $0 }.joined(separator: ", "))
                }
                .layoutPriority(1)
                .accessibilityHint(open == nil ? "" : "Change the due day and pings")
                .accessibilityIdentifier("reminder-row-time")
                .accessibilityActions {
                    if !named, name != nil, let open {
                        Button("Change who it's for") { open(.who) }
                    }
                }
                if named, let name {
                    tappable(.who) {
                        Text(" · \(name)").frame(minWidth: room, idealWidth: room, alignment: .leading)
                    }
                    .accessibilityLabel(name)
                }
            }
            .layoutPriority(1)
            if let repeats {
                tappable(.card) {
                    HStack(spacing: 0) {
                        if !stacked { Text(" · ") }
                        Image(systemName: "repeat").padding(.trailing, 3)
                        Text(repeats).frame(
                            minWidth: cutRepeats && !stacked ? repeatsRoom : nil,
                            idealWidth: cutRepeats && !stacked ? repeatsRoom : nil, alignment: .leading)
                    }
                    .accessibilityElement(children: .ignore).accessibilityLabel("Repeats, \(repeats)")
                }
                .accessibilityHint(open == nil ? "" : "Opens the reminder")
            }
        }
        // At the largest text a ping can need more than its line.
        .lineLimit(stacked ? 2 : 1)
        // Without this the row keeps the height for both lines, yet cuts the ping to one ("Pinged Nov 13…").
        .fixedSize(horizontal: false, vertical: true)
        // On more than one line, what follows sits beside the last.
        .alignmentGuide(VerticalAlignment.center) { size in
            let lines = stacked ? Double([due, ping, repeats].compactMap { $0 }.count) : 1
            return size.height * (lines - 0.5) / lines
        }
    }

    private var quietFont: Font { NudgeFont.body(12, .regular, relativeTo: .caption) }

    /// The first words on the quiet line, what a change of day or ping is about: bold while the tray under it is open.
    private var timeFont: Font { lit ? NudgeFont.body(12, .bold, relativeTo: .caption) : quietFont }
    private var timeInk: Color { lit && !onGreen ? NudgeColor.ink : soft }

    /// Tappable when the screen takes taps: drawn as it is, the tap area a little taller than the small words. What
    /// it is doesn't reach down over the quiet line, whose own taps are there (from /code-review).
    @ViewBuilder private func tappable(_ part: Part, @ViewBuilder label: () -> some View) -> some View {
        if let open {
            let below: CGFloat = part == .words ? 0 : 6
            Button {
                open(part)
            } label: {
                label().padding(.top, 6).padding(.bottom, below).contentShape(Rectangle())
                    .padding(.top, -6).padding(.bottom, -below)
            }
            .buttonStyle(.plain)
        } else {
            label()
        }
    }

    /// The round box (the prototype's): an empty circle, or a filled check, white on the green, green once done.
    private var tickBox: some View {
        Button {
            // Ticked, it waits to leave; a second tap mustn't tick it again (Undo is on the toast). Not `.disabled`,
            // which would fade the tick.
            if !done { tick() }
        } label: {
            Image(systemName: looksDone ? "checkmark.circle.fill" : "circle")
                .font(NudgeFont.body(22, .regular, relativeTo: .title3))
                .foregroundStyle(
                    onGreen || swiping.flips ? NudgeColor.onFill : done ? NudgeColor.swipeDone : NudgeColor.inkSoft
                )
                // The tick draws itself in; put back, it fades, so no half-drawn tick shows.
                .contentTransition(looksDone ? .symbolEffect(.replace) : .opacity)
                // Drawn 22 pt; the tap area is the full 44.
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-11)
        .accessibilityLabel(done ? "Done" : "Mark done")
        .accessibilityValue(what)
    }

    /// "Still need it?" then New day, Done and Delete: links in ink soft (controls, 2026-12-07), Delete quiet, as setting
    /// aside is. New day opens its four choices right in the row, as compact pills (the check-in's answers), and the
    /// one tapped acts at once; Back closes them.
    @ViewBuilder private func stillNeedIt(_ late: Late) -> some View {
        if choosingDay {
            VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                Text("Pick a new day").font(NudgeFont.link).foregroundStyle(NudgeColor.ink)
                FlowLine(spacing: NudgeSpace.s) {
                    ForEach(ReminderNewDay.allCases, id: \.self) { day in
                        ChoicePill(day.title, selected: false, size: .compact) {
                            choosingDay = false
                            late.newDay(day)
                        }
                    }
                    answer("Back", ink: NudgeColor.inkSoft) { choosingDay = false }
                }
            }
            .padding(.leading, 32)
        } else {
            FlowLine(spacing: NudgeSpace.m) {
                Text("Still need it?").font(NudgeFont.link).foregroundStyle(NudgeColor.ink).frame(minHeight: 44)
                answer("New day", ink: NudgeColor.inkSoft) { choosingDay = true }
                answer("Done", ink: NudgeColor.inkSoft, action: tick)
                answer("Delete", ink: NudgeColor.quiet, action: late.delete)
            }
            .padding(.leading, 32).padding(.vertical, -NudgeSpace.s)
        }
    }

    private func answer(_ title: String, ink: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(NudgeFont.link).foregroundStyle(ink)
                // Drawn as a word; the tap area is the full 44.
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The pencil at the end of the quiet line: the whole card, for more than one quick change (Tim, 2026-12-22). Drawn
/// as a small quiet glyph, no pill, so the row gains no bubble. In the line's own colour, so a swipe turns it white too.
private struct PencilMark: View {
    let what: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "pencil").font(NudgeFont.body(12, .semibold, relativeTo: .caption))
                .frame(width: 22, height: 16)
                // Drawn 22 by 16; the tap area is the full 44.
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -11).padding(.vertical, -14)
        .accessibilityLabel("Edit \(what)")
        .accessibilityHint("Opens the reminder")
    }
}

/// The note mark on a row with details: a small pill with a note, tapped to see them (Tim, 2026-12-21). On a
/// swipe's green it's the line's white on a faint white pill, the same in light and dark.
private struct NoteMark: View {
    let onGreen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "note.text").font(NudgeFont.body(10, .semibold, relativeTo: .caption2))
                .frame(width: 22, height: 16)
                .background(onGreen ? NudgeColor.onFill.opacity(0.2) : NudgeColor.field, in: Capsule())
                // Drawn 22 by 16; the tap area is the full 44.
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -11).padding(.vertical, -14)
        .accessibilityLabel("Details")
        .accessibilityHint("Shows the details")
    }
}

/// A row's details at a glance (Tim, 2026-12-21): a small white bubble under the row, its tail pointing up at the note
/// mark, in the reminder menu's white style. The tray shows one at a time; a tap anywhere else closes it.
public struct ReminderDetailsPeek: View {
    /// The bubble's words changing right in it (spec 012, "Change it in the row"): a tap on them gives the keyboard.
    public struct Words {
        let words: Binding<String>
        let typing: Binding<Bool>

        /// - Parameters:
        ///   - words: the details as they're changed.
        ///   - typing: the words have the keyboard; set false to put it away.
        public init(words: Binding<String>, typing: Binding<Bool>) {
            self.words = words
            self.typing = typing
        }
    }

    let details: String
    let words: Words?
    let tailAt: CGFloat?
    @FocusState private var focused: Bool

    /// - Parameters:
    ///   - tailAt: from the bubble's left edge to the middle of its tail, so the tail points at the note mark wherever
    ///     the bubble has to sit to stay on screen; nil for near its left corner.
    public init(details: String, tailAt: CGFloat? = nil) {
        self.details = details
        words = nil
        self.tailAt = tailAt
    }

    /// The bubble whose words can change in it.
    public init(words: Words, tailAt: CGFloat? = nil) {
        details = words.words.wrappedValue
        self.words = words
        self.tailAt = tailAt
    }

    /// The tail's width, and the most a bubble is wide.
    public static let tailWidth: CGFloat = 18
    public static let widest: CGFloat = 280

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: NudgeRadius.row)
        VStack(alignment: .leading, spacing: NudgeSpace.xs) {
            HStack {
                Text("Details").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                Spacer()
                // As on the card: up to 2,000, the server's limit.
                if let words, let counter = ReminderTextField.counter(for: words.words.wrappedValue) {
                    Text(counter).font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft)
                }
            }
            if let words {
                TextField("Add details", text: words.words, axis: .vertical)
                    // Long details scroll inside it, so it stays on screen and above the keyboard.
                    .lineLimit(1...Self.mostLines)
                    .font(Self.font).foregroundStyle(NudgeColor.ink).tint(NudgeColor.maroon)
                    .focused($focused)
                    .onChange(of: words.words.wrappedValue) { _, typed in
                        let fitted = ReminderTextField.fittedDetails(typed)
                        if fitted != typed { words.words.wrappedValue = fitted }
                    }
                    .onChange(of: focused) { _, now in
                        if words.typing.wrappedValue != now { words.typing.wrappedValue = now }
                    }
                    .onChange(of: words.typing.wrappedValue) { _, now in focused = now }
                    // Opened to add details: the keyboard comes with it.
                    .onAppear { focused = words.typing.wrappedValue }
                    .accessibilityLabel("Details")
            } else {
                Text(details).font(Self.font).foregroundStyle(NudgeColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, NudgeSpace.m).padding(.horizontal, 14)
        .frame(maxWidth: Self.widest, alignment: .leading)
        .background(NudgeColor.paper, in: shape)
        .overlay(shape.strokeBorder(focused ? NudgeColor.quiet : NudgeColor.chipEdge))
        .overlay(alignment: .topLeading) {
            Tail().fill(NudgeColor.paper).frame(width: Self.tailWidth, height: 10)
                .offset(x: (tailAt ?? NudgeSpace.xl + Self.tailWidth / 2) - Self.tailWidth / 2, y: -9)
        }
        .shadow(color: NudgeColor.dropShadow, radius: 12, y: 4)
        .accessibilityElement(children: words == nil ? .combine : .contain)
    }

    private static let font = NudgeFont.body(14, .regular, relativeTo: .subheadline)
    /// The most lines it shows; past them its words scroll. Under a full tray's bottom row it still ends above the
    /// tabs.
    static let mostLines = 5

    private struct Tail: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}

/// Lays its views out left to right, starting a new line when the next doesn't fit (the late row's answers, and a
/// promise's pings).
struct FlowLine: Layout {
    /// Between views on a line.
    var spacing: CGFloat
    /// Between lines; 0 when each view's tap area (44) already spaces them.
    var lineSpacing: CGFloat = 0

    private struct Row {
        var items: [Int] = []
        var width: CGFloat = 0
        var y: CGFloat = 0
        var height: CGFloat = 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.items {
                let size = Self.size(of: subviews[index], width: bounds.width)
                subviews[index].place(
                    at: CGPoint(x: x, y: bounds.minY + row.y + (row.height - size.height) / 2), anchor: .topLeading,
                    proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    /// Its size on one line, or wrapped to `width` when it's wider (a long word at the largest text sizes).
    private static func size(of view: LayoutSubview, width: CGFloat) -> CGSize {
        let ideal = view.sizeThatFits(.unspecified)
        return ideal.width <= width ? ideal : view.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = Self.size(of: subviews[index], width: width)
            let needed = row.items.isEmpty ? size.width : row.width + spacing + size.width
            if needed > width && !row.items.isEmpty {
                rows.append(row)
                row = Row(items: [index], width: size.width, y: row.y + row.height + lineSpacing, height: size.height)
            } else {
                row.items.append(index)
                row.width = needed
                row.height = max(row.height, size.height)
            }
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}

/// A reminder's menu in the tray (frame `UpNext/reminder-menu · make it a promise`): Make it a promise, Done, Edit,
/// Delete. Put it in the row's `.contextMenu`.
public struct ReminderRowMenu: View {
    let makePromise: () -> Void
    let done: () -> Void
    let edit: () -> Void
    let changeDay: () -> Void
    let addDetails: (() -> Void)?
    let delete: () -> Void

    /// - Parameters:
    ///   - changeDay: Change the day (design A, Tim 2026-12-22): its pings move with it.
    ///   - addDetails: for one with no details yet; nil leaves it out.
    public init(
        makePromise: @escaping () -> Void, done: @escaping () -> Void, edit: @escaping () -> Void,
        changeDay: @escaping () -> Void, addDetails: (() -> Void)? = nil, delete: @escaping () -> Void
    ) {
        self.makePromise = makePromise
        self.done = done
        self.edit = edit
        self.changeDay = changeDay
        self.addDetails = addDetails
        self.delete = delete
    }

    public var body: some View {
        Button("Make it a promise", systemImage: "hand.raised", action: makePromise)
        Button("Done", systemImage: "checkmark.circle", action: done)
        Button("Edit", systemImage: "pencil", action: edit)
        Button("Change the day", systemImage: "calendar", action: changeDay)
        if let addDetails { Button("Add details", systemImage: "note.text", action: addDetails) }
        Button("Delete", systemImage: "trash", role: .destructive, action: delete)
    }
}

/// Every state of the tray and its rows, for previews, the gallery and the snapshot tests: today's tray with a friend's
/// reminder at its time and its note mark, one on another day ("Sun 9 AM"), Just me, both "Still need it?" steps, and
/// one just ticked, each still to do with its pencil; a row with its details bubble open; long words wrapping; then the
/// empty tray with notifications off. `.lateRow` is the late row alone, for a snapshot small enough to see one
/// word's colour.
public struct ReminderTrayStates: View {
    /// The snapshots take the tray in two parts, so each picture stays under the 200 KB image limit: `rows`, the tray
    /// with its rows; `others`, a details bubble and the empty tray. `repeating`: rows of ones that repeat.
    public enum Part: Sendable { case all, rows, others, lateRow, repeating }

    let part: Part

    public init(_ part: Part = .all) { self.part = part }

    public var body: some View {
        switch part {
        case .all:
            VStack(spacing: NudgeSpace.xl) {
                rows
                others
                repeating
            }
        case .rows: rows
        case .others: others
        case .lateRow:
            lateRow.padding(NudgeSpace.m)
        case .repeating: repeating
        }
    }

    private var rows: some View {
        ReminderTray(
            count: 5, done: 1, add: {}, onClose: {},
            rows: {
                jersey
                ReminderRow(
                    what: "Buy a card for Mom", due: "Due Sun", ping: "Pinged 9 AM", who: "Mom", person: .mom,
                    tick: {}, open: { _ in })
                // A day and no ping: no bell, just its day.
                ReminderRow(
                    what: "Water the plants", due: "Due today", who: "Just me", person: nil, tick: {}, open: { _ in })
                lateRow
                ReminderRow(lateChoosingDay: "Water Mom's plants", due: "Was due Sat", who: "Mom", person: .mom)
                ReminderDoneSection(count: 1, open: .constant(true)) {
                    ReminderRow(
                        what: "Call the dentist", due: "Due today", who: "Just me", person: nil, done: true, tick: {})
                }
            })
    }

    private var others: some View {
        VStack(spacing: NudgeSpace.xl) {
            VStack(alignment: .leading, spacing: NudgeSpace.l) {
                jersey
                ReminderDetailsPeek(details: "Size M, number 23. The shop on Elm St closes at 7 PM.")
            }
            // Long words wrap; the quiet line and its pencil stay under them.
            ReminderRow(
                what: "Ask Sam which size he wants, and if the shop on Elm St can print his name on the back",
                due: "Due Sun", ping: "Pings Sat 9 AM", who: "Sam", person: .sam, tick: {}, peek: {}, open: { _ in })
            // Too long for the line: the name is cut, then the ping, never the due day.
            ReminderRow(
                what: "Order the cake", due: "Due Dec 28", ping: "Pings Dec 21 11:30 PM", who: "Grandma Rosalind",
                person: .mom, tick: {}, peek: {}, open: { _ in })
            // Its due day and pings changing in the tray under it.
            ReminderRow(
                what: "Pick up Sam's jersey", due: "Due Thu", ping: "Pings Wed 6 PM", who: "Sam", person: .sam,
                tick: {}, open: { _ in }, lit: true)
            // Swiped right: past the line, and filling with green, its marks white too.
            ReminderRow(
                what: "Gym", due: "Due today", ping: "Pings 7 PM", who: "Just me", person: nil, tick: {}, peek: {},
                open: { _ in },
                swiping: .init(fill: NudgeMotion.Swipe.fill, flips: true))
            ReminderTray(count: 0, notificationsOff: true, add: {}, onClose: {}) { EmptyView() }
            // Only done ones, folded.
            ReminderTray(count: 0, done: 2, add: {}, onClose: {}) {
                ReminderDoneSection(count: 2, open: .constant(false)) { EmptyView() }
            }
        }
    }

    /// Ones that repeat (specs/016-repeats, picture 5): short, for a friend on another day with a note mark, too long
    /// for the line, with no ping, its day and pings changing in the tray, and ticked.
    private var repeating: some View {
        VStack(spacing: NudgeSpace.s) {
            ReminderRow(
                what: "Take vitamins", due: nil, ping: "Pings 9 AM", who: "Just me", repeats: "Every day", person: nil,
                tick: {}, open: { _ in })
            ReminderRow(
                what: "Check in on Mom", due: "Due Sun", ping: "Pings 6 PM", who: "Mom", repeats: "Every Sun",
                person: .mom, tick: {}, peek: {}, open: { _ in })
            ReminderRow(
                what: "Ask Grandma how the physio went, and if she needs a lift there next week", due: nil,
                ping: "Pings 11:30 AM", who: "Grandma Rosalind", repeats: "Every 2 weeks on Mon, Wed, Fri",
                person: .mom, tick: {}, peek: {}, open: { _ in })
            ReminderRow(
                what: "Water the plants", due: "Due today", who: "Just me", repeats: "Mon, Wed, Fri", person: nil,
                tick: {}, open: { _ in })
            ReminderRow(
                what: "Pay the rent", due: nil, ping: "Pings 9 AM", who: "Just me",
                repeats: "Every month on the 22nd", person: nil, tick: {}, open: { _ in }, lit: true)
            ReminderRow(
                what: "Stretch", due: "Due today", who: "Just me", repeats: "Weekdays", person: nil, done: true,
                tick: {})
        }
    }

    private var lateRow: ReminderRow {
        ReminderRow(
            what: "Send Sam the photos", due: "Was due Sat", who: "Sam", person: .sam,
            late: ReminderRow.Late(days: 3, newDay: { _ in }, delete: {}), tick: {}, open: { _ in })
    }

    private var jersey: ReminderRow {
        ReminderRow(
            what: "Pick up Sam's jersey", due: "Due today", ping: "Pings 6 PM", who: "Sam", person: .sam, tick: {},
            peek: {}, open: { _ in })
    }
}

#Preview("Reminders tray") {
    ScrollView { ReminderTrayStates().padding(NudgeChrome.side) }.nudgeSky()
}

#Preview("Reminders tray, dark") {
    ScrollView { ReminderTrayStates().padding(NudgeChrome.side) }.nudgeSky().preferredColorScheme(.dark)
}

#Preview("Reminders tray, largest text") {
    ScrollView { ReminderTrayStates().padding(NudgeChrome.side) }.nudgeSky().dynamicTypeSize(.accessibility3)
}

#Preview("A row's menu") {
    ReminderRow(
        what: "See Noah before he leaves", due: "Due today", ping: "Pings 9 AM", who: "Noah", person: .noah, tick: {}
    )
    .contextMenu { ReminderRowMenu(makePromise: {}, done: {}, edit: {}, changeDay: {}, delete: {}) }
    .padding(NudgeChrome.side).nudgeSky()
}
