import SwiftUI

/// The top of Today (spec 009): the menu, the day's name, and the streak and stars' pill, all on one row.
public struct TodayHeader: View {
    /// "Today", or another day's date ("Nov 25"): the strip under it says the weekday.
    let title: String
    let spokenTitle: String?
    let onMenu: () -> Void
    let pill: StreakPill
    @State private var narrow = false

    /// - Parameters:
    ///   - spokenTitle: what VoiceOver reads for `title`, when that's more ("Wednesday, November 25").
    ///   - onMenu: tapping ≡ (opens the drawer).
    ///   - onStreak: tapping the pill (opens the streak and stars page on the side that was tapped).
    ///   - week, starsLanded, streakGlow, flame, daysLate: see `StreakPill`.
    public init(
        title: String = "Today", spokenTitle: String? = nil, streak: Int, stars: Int,
        week: (stars: Int, limit: Int)? = nil, starsLanded: Date? = nil, onMenu: @escaping () -> Void = {},
        onStreak: @escaping (StreakStarsSide) -> Void = { _ in }, streakGlow: Bool = false, flame: FlameState? = nil,
        daysLate: Int = 1
    ) {
        self.title = title
        self.spokenTitle = spokenTitle
        self.onMenu = onMenu
        self.pill = StreakPill(
            streak: streak, stars: stars, week: week, starsLanded: starsLanded, glow: streakGlow, flame: flame,
            daysLate: daysLate, action: onStreak)
    }

    public var body: some View {
        HStack(spacing: 10) {
            MenuButton(onSoftPage: false, action: onMenu)
            ZStack(alignment: .leading) {
                PageName(title, spoken: spokenTitle)
                    .id(title)
                    .transition(.pageName)
            }
            .animation(.easeOut(duration: 0.2), value: title)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Past this size the row has no room for both, and "41" was cut to "4".
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            // "770 / 800" is wider than any total, so it stays at the usual size; so does any pill on a narrow screen.
            shownPill.dynamicTypeSize(...(narrow || pill.week != nil ? DynamicTypeSize.large : .xxxLarge))
        }
        .frame(minHeight: 46)
        .padding(.horizontal, NudgeChrome.headerSide)
        .onGeometryChange(for: Bool.self) {
            $0.size.width < NudgeChrome.narrowScreen
        } action: {
            narrow = $0
        }
    }

    /// "770 / 800" left "Today" no room on a narrow screen ("To…"), so the total stays there.
    private var shownPill: StreakPill {
        var shown = pill
        if narrow { shown.week = nil }
        return shown
    }
}

/// Where each later day's pill is in the strip, by the day's id, so a screen can send a bubble floating into one (Not
/// today). Changes nothing about how the strip looks.
public struct StripDayAnchor: PreferenceKey {
    public static var defaultValue: [String: Anchor<CGRect>] { [:] }
    public static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// One day in the strip.
public struct StripDay: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let faces: [StripFace]
    public init(id: String, name: String, faces: [StripFace]) {
        self.id = id
        self.name = name
        self.faces = faces
    }
}

/// The day strip (approved 2026-11-28; photo circles 2026-12-06), as the motion prototype draws it (Tim, 2026-12-14:
/// "the prototype is the spec"): today as a wide dark card with its friends' photos and done / total ("Nothing today"
/// when empty), then the next days as glass pills with who's on them. A friend's photo on today is grey and faded until
/// everything for them is answered, then lights up with a check.
public struct DayStrip: View {
    /// Today's date on its card ("Tue, Nov 24"): the bar already says "Today".
    let date: String
    let todayFaces: [StripFace]
    let done: Int
    let total: Int
    let days: [StripDay]
    /// The day showing: 0 is today, 1 the first of `days`. On another day today's card contracts to a pill like the
    /// others, still saying "0 / 6", and the picked day's pill turns dark (spec F3, Q24).
    let selected: Int
    let onSelect: ((Int) -> Void)?
    /// How many times something has landed in each later day's pill, by the day's id: each new one pops it once (Not
    /// today, Tim 2026-12-22). Still with Reduce Motion.
    let landed: [String: Int]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Every day in the strip is exactly this tall, today's wide card and the pills alike, picked or not and whoever is
    /// on them, so changing day never changes the strip's height (Tim, 2026-12-14; the motion prototype's 64 pt). It
    /// grows with larger text.
    @ScaledMetric(relativeTo: .footnote) private var dayHeight: CGFloat = 64
    /// The picked day as drawn: it follows `selected` with its own spring, so today's card visibly contracts into its
    /// pill and grows back, and the dark pill moves, even when the day itself changes in one frame (the board's swap
    /// turns animations off; the prototype's `shown`).
    @State private var shown: Int?

    public init(
        date: String, todayFaces: [StripFace], done: Int, total: Int, days: [StripDay], selected: Int = 0,
        onSelect: ((Int) -> Void)? = nil, landed: [String: Int] = [:]
    ) {
        self.date = date
        self.todayFaces = todayFaces
        self.done = done
        self.total = total
        self.days = days
        self.selected = selected
        self.onSelect = onSelect
        self.landed = landed
    }

    public var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    day(
                        0,
                        label: Self.todayLabel(date: date, done: done, total: total, friends: todayFaces.count)
                    ) { on in
                        // Both stay drawn, one faded out: the slot's width moves from one to the other in the same
                        // spring as the fade, so the days after it slide along with it. Swapped with a fade, the
                        // slot kept the card's width until the fade ended, then jumped (Tim, 2026-12-22). One is gone
                        // before the other comes in, so the date never shows through "Today".
                        CardOrPill(card: on ? 1 : 0) {
                            todayCard.modifier(SecondHalfFade(shown: on ? 1 : 0)).accessibilityHidden(!on)
                            todayPill.modifier(SecondHalfFade(shown: on ? 0 : 1)).accessibilityHidden(on)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: NudgeRadius.card))
                    }
                    ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                        self.day(index + 1, label: "\(day.name), \(Self.friends(day.faces.count))") { on in
                            pill(day, on: on)
                        }
                        .anchorPreference(key: StripDayAnchor.self, value: .bounds) { [day.id: $0] }
                        // A small pop as something lands in it, on the landing spring.
                        .phaseAnimator([1, NudgeMotion.landedPop], trigger: reduceMotion ? 0 : landed[day.id] ?? 0) {
                            pill, scale in
                            pill.scaleEffect(scale)
                        } animation: { _ in
                            NudgeMotion.land
                        }
                    }
                }
                // 10 pt under the title, the prototype's.
                .padding(.top, 10).padding(.bottom, NudgeChrome.underDays)
            }
            // Lined up with the header above it.
            .contentMargins(.horizontal, NudgeChrome.headerSide, for: .scrollContent)
            // The glass shadows reach past the strip; don't cut them off.
            .scrollClipDisabled()
            // Also on opening, so a later day picked from the start is on screen; only a change springs and glides.
            .onChange(of: selected, initial: true) { old, day in
                guard old != day, shown != nil else {
                    shown = day
                    return proxy.scrollTo(day)
                }
                withAnimation(.spring(response: 0.38, dampingFraction: 0.85)) { shown = day }
                withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) { proxy.scrollTo(day) }
            }
        }
    }

    /// One day: its glass, its words and photos, and a button when the screen can change day.
    @ViewBuilder private func day(
        _ index: Int, label: String, @ViewBuilder content: (Bool) -> some View
    ) -> some View {
        let on = index == (shown ?? selected)
        let shape = RoundedRectangle(cornerRadius: NudgeRadius.card)
        let face = content(on).frame(height: dayHeight).contentShape(shape)
        Group {
            if let onSelect {
                Button {
                    onSelect(index)
                } label: {
                    face
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected == index ? .isSelected : [])
            } else {
                face.accessibilityElement(children: .ignore)
            }
        }
        .modifier(DayGlass(on: on, pressable: onSelect != nil, shape: shape))
        .accessibilityLabel(label)
        .id(index)
    }

    /// Today picked: the wide card, its date and done / total on top, its friends' photos below.
    private var todayCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Text(date).font(NudgeFont.body(16, .bold, relativeTo: .callout)).foregroundStyle(.white)
                    .lineLimit(1).fixedSize()
                Spacer(minLength: 4)
                if total > 0 { count(on: true) }
            }
            if todayFaces.isEmpty {
                Text("Nothing today").font(NudgeFont.body(12, .semibold, relativeTo: .caption))
                    .foregroundStyle(.white.opacity(0.7))
            } else {
                FaceStack(todayFaces, size: 22, limit: 5, onDark: true)
            }
        }
        .padding(.horizontal, 14)
        .frame(minWidth: 184, maxHeight: .infinity, alignment: .leading)
    }

    /// Today on another day: a pill like the others, "Today 0 / 6", its photos small and stacked, still grey until done.
    private var todayPill: some View {
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                Text("Today").font(NudgeFont.body(13, .bold, relativeTo: .footnote)).foregroundStyle(NudgeColor.ink)
                    .lineLimit(1).fixedSize()
                if total > 0 { count(on: false) }
            }
            StackedFaces(faces: todayFaces, limit: 3, dimOpen: true)
        }
        .padding(.horizontal, 12)
        .frame(maxHeight: .infinity)
    }

    /// "1 / 3": gold on the dark card, ink on the pill, and green with a check once all of today is answered. It rolls
    /// to its new number.
    private func count(on: Bool) -> some View {
        let all = total > 0 && done >= total
        return HStack(spacing: 2) {
            if all { Image(systemName: "checkmark").font(NudgeFont.body(10, .heavy, relativeTo: .caption2)) }
            Text("\(done) / \(total)").contentTransition(.numericText(value: Double(done)))
        }
        .font(NudgeFont.body(13, .bold, relativeTo: .footnote))
        .foregroundStyle(all ? NudgeColor.sage : on ? NudgeColor.nightCount : NudgeColor.ink)
        // Always one line: on today's pill the check beside it squeezed "4 / 4" onto two (Tim, 2026-12-15). The pill
        // grows to fit it instead.
        .lineLimit(1)
        .fixedSize()
        .animation(.snappy, value: done)
    }

    private func pill(_ day: StripDay, on: Bool) -> some View {
        VStack(spacing: 6) {
            Text(day.name).font(NudgeFont.body(13, .bold, relativeTo: .footnote))
                .foregroundStyle(on ? .white : NudgeColor.ink)
            if day.faces.isEmpty {
                // A day with nobody on it yet keeps the row, so its name sits where every other day's does.
                Text("–").font(NudgeFont.body(13, .semibold, relativeTo: .footnote))
                    .foregroundStyle(on ? .white.opacity(0.7) : NudgeColor.inkSoft)
                    .frame(height: 20)
            } else {
                StackedFaces(faces: day.faces, limit: 2, countColor: on ? .white : NudgeColor.inkSoft)
            }
        }
        .frame(minWidth: 62, maxHeight: .infinity)
    }

    /// What VoiceOver reads for today: its date too, which is written only on the card.
    public static func todayLabel(date: String, done: Int, total: Int, friends: Int) -> String {
        if friends == 0 { return "Today, nothing today, \(date)" }
        // Only an optional nudge: the card shows no count either.
        let count = total == 0 ? "" : "\(done) of \(total) done, "
        return "Today, \(count)\(Self.friends(friends)), \(date)"
    }

    private static func friends(_ count: Int) -> String {
        count == 1 ? "1 friend" : "\(count) friends"
    }
}

/// Today's card and today's pill in one slot of the strip: the card left-aligned, the pill centred, and the slot as
/// wide as the one showing. `card` is 1 for the card and 0 for the pill; animated, the width passes smoothly between
/// the two, so the days after it move with it.
private struct CardOrPill: Layout {
    var card: CGFloat

    var animatableData: CGFloat {
        get { card }
        set { card = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return subviews.first?.sizeThatFits(proposal) ?? .zero }
        let wide = subviews[0].sizeThatFits(proposal)
        let narrow = subviews[1].sizeThatFits(proposal)
        return CGSize(
            width: narrow.width + (wide.width - narrow.width) * card, height: max(wide.height, narrow.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(proposal)
            let at = index == 0 ? CGPoint(x: bounds.minX, y: bounds.midY) : CGPoint(x: bounds.midX, y: bounds.midY)
            subview.place(at: at, anchor: index == 0 ? .leading : .center, proposal: ProposedViewSize(size))
        }
    }
}

/// Clear until halfway through the change, then in; and the other way, gone by halfway. Two of these passing from one to
/// the other never show together.
struct SecondHalfFade: ViewModifier, Animatable {
    var shown: CGFloat

    nonisolated var animatableData: CGFloat {
        get { shown }
        set { shown = newValue }
    }

    func body(content: Content) -> some View { content.opacity(min(max(shown * 2 - 1, 0), 1)) }
}

/// A day's glass in the strip, as the motion prototype draws it: Liquid Glass on each day, tinted night on the picked
/// one, flexing under the finger when it's a button (`.interactive()`). In dark mode and with Reduce Transparency the
/// chips' own recipe, the picked day filled night.
private struct DayGlass<S: InsettableShape>: ViewModifier {
    let on: Bool
    let pressable: Bool
    let shape: S
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if scheme == .light && !reduceTransparency {
            let glass: Glass = on ? .regular.tint(NudgeColor.night) : .regular
            content.glassEffect(pressable ? glass.interactive() : glass, in: shape)
        } else {
            content
                .background {
                    if on { shape.fill(NudgeColor.night).overlay(shape.strokeBorder(NudgeColor.nightRim)) }
                }
                .nudgeGlass(.chip, in: shape)
        }
    }
}

/// Today's reminders tray (spec 009, F11; frame "ReminderTray · open", 2026-12-14): it rises from the reminders
/// button beside the action bar and folds back into it, with the chevron or a drag down on its top. A bell and
/// "Reminders · 3", the hint, today's `ReminderRow`s soonest first (then `ReminderDoneSection`), then "Add reminder".
/// With only done ones, "All done"; with none, "Reminders" and one quiet line. With iOS's notifications off for Nudge, "Notifications are off · Turn on" (spec F11, decision 7).
public struct ReminderTray<Rows: View>: View {
    let title: String
    let detail: String?
    let notificationsOff: Bool
    let turnOn: () -> Void
    let add: (() -> Void)?
    let onClose: () -> Void
    let rows: Rows?
    /// "Tap the words to change them · swipe right when done", while some are left to do.
    let hint: Bool
    let rowsShown: Int?
    /// A one-line row's height (`ReminderRow.height`, and 1 to spare so the last row shows whole), growing with the
    /// text size.
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = ReminderRow.height + 1
    @Environment(\.reminderTrayMost) private var most
    @Environment(\.reminderTrayReach) private var reach

    /// - Parameters:
    ///   - count: how many are left to do, ticked ones included until they move under Done.
    ///   - done: how many are done today; with none left to do either, it's the empty tray.
    ///   - add: "Add reminder" was tapped: open the reminder card.
    ///   - turnOn: "Turn on" was tapped: open iOS Settings.
    ///   - rowsShown: how many one-line rows show before the rest scroll, or fewer where `reminderTrayMost` leaves less
    ///     room; nil shows them all.
    public init(
        count: Int, done: Int = 0, notificationsOff: Bool = false, turnOn: @escaping () -> Void = {},
        add: @escaping () -> Void,
        onClose: @escaping () -> Void, rowsShown: Int? = nil, @ViewBuilder rows: () -> Rows
    ) {
        self.title = count > 0 ? "Reminders · \(count)" : done > 0 ? "All done" : "Reminders"
        self.detail = count + done > 0 ? nil : "Nothing to remember today."
        self.hint = count > 0
        self.notificationsOff = notificationsOff
        self.turnOn = turnOn
        self.add = add
        self.onClose = onClose
        self.rows = count + done > 0 ? rows() : nil
        self.rowsShown = rowsShown
    }

    public var body: some View {
        let glass = ReachingCard(reach: reach)
        let column =
            rowsShown.map { shown in
                // Less the card's padding, above and below.
                AnyLayout(TrayColumn(most: most.map { $0 - 2 * NudgeSpace.s }, row: rowHeight, shown: CGFloat(shown)))
            } ?? AnyLayout(VStackLayout(alignment: .leading, spacing: NudgeSpace.s))
        column {
            top
            if let detail { Text(detail).font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft) }
            if notificationsOff { NotificationsOffLine(turnOn: turnOn) }
            if let rows {
                if hint {
                    Text("Tap the words to change them · swipe right when done")
                        .font(NudgeFont.body(12, .regular, relativeTo: .caption)).foregroundStyle(NudgeColor.inkSoft)
                }
                rowList(rows)
                    // A row's details bubble hangs over "Add reminder" too.
                    .zIndex(1)
            }
            if let add {
                Button(action: add) {
                    HStack(spacing: 10) {
                        Image(systemName: "plus").font(NudgeFont.body(12, .heavy, relativeTo: .caption))
                            .foregroundStyle(NudgeColor.onFill)
                            .frame(width: 22, height: 22).background(NudgeColor.maroonFill, in: Circle())
                        Text("Add reminder").font(NudgeFont.body(14, .bold, relativeTo: .subheadline))
                            .foregroundStyle(NudgeColor.ink)
                    }
                    .padding(.horizontal, 10).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, NudgeSpace.l).padding(.vertical, NudgeSpace.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nudgeChromeGlass(in: glass, onSoftPage: false, interactive: false)
        // A tap on the part that reaches down is a tap on the tray, not on the page.
        .contentShape(glass)
    }

    /// With `rowsShown`, as tall as its rows, up to the height `TrayColumn` gives, then they scroll; the same scroll
    /// view throughout. Choosing between it and a plain stack as they changed (`ViewThatFits`) took the scroll view,
    /// four rows tall, for one row being typed in, and the swap dropped the keyboard (Tim, 2026-12-22). Without it, a
    /// plain stack of them all, which the snapshot tests can draw (they draw a scroll view empty).
    @ViewBuilder private func rowList(_ rows: Rows) -> some View {
        if rowsShown != nil {
            ScrollView { VStack(spacing: NudgeSpace.s) { rows } }.scrollBounceBehavior(.basedOnSize)
                .dissolvingEdges()
                .layoutValue(key: TrayColumn.Scrolls.self, value: true)
        } else {
            VStack(spacing: NudgeSpace.s) { rows }
        }
    }

    /// The grabber, the bell, the title and the chevron. A drag down here folds the tray back into the button; only
    /// here, so the rows keep their own swipes.
    private var top: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            Capsule().fill(NudgeColor.inkSoft.opacity(0.35)).frame(width: 36, height: 5)
                .frame(maxWidth: .infinity).frame(height: NudgeSpace.s)
                .accessibilityHidden(true)
            HStack(spacing: NudgeSpace.s) {
                Image(systemName: "bell").font(NudgeFont.label).accessibilityHidden(true)
                Text(title).font(NudgeFont.body(15, .bold, relativeTo: .subheadline)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "chevron.down").font(NudgeFont.caption.weight(.heavy))
                        .foregroundStyle(NudgeColor.inkSoft)
                        .frame(width: 34, height: 34).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close reminders")
            }
            .foregroundStyle(NudgeColor.ink)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 10).onEnded { swipe in
                if swipe.translation.height > 30 { onClose() }
            }
        )
    }
}

extension EnvironmentValues {
    /// The tallest the reminders tray may be, so it stops under the pill's place (specs/012-reminders, the four rows);
    /// nil for no limit. It never says whether a pill is showing, so the tray keeps its height as one comes or goes.
    @Entry public var reminderTrayMost: CGFloat?
    /// How far the reminders tray's glass reaches below its content, behind the keyboard or small tray it rides on. Only
    /// drawn: the tray keeps its size and its place.
    @Entry public var reminderTrayReach: CGFloat = 0
}

/// The reminders tray's card, its bottom `reach` lower than the view.
private struct ReachingCard: Shape {
    var reach: CGFloat

    var animatableData: CGFloat {
        get { reach }
        set { reach = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let tall = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: max(rect.height + reach, 0))
        return RoundedRectangle(cornerRadius: NudgeRadius.card).path(in: tall)
    }
}

/// The reminders tray's lines, one under another. The rows, which scroll, get the height the other lines leave them.
private struct TrayColumn: Layout {
    /// The tallest it may be; nil for no limit.
    let most: CGFloat?
    /// A one-line row's height, and how many show when there's room.
    let row: CGFloat
    let shown: CGFloat

    /// Marks the line that is the rows.
    struct Scrolls: LayoutValueKey { static let defaultValue = false }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(
            width: proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0,
            height: heights(proposal, subviews).reduce(-NudgeSpace.s) { $0 + $1 + NudgeSpace.s })
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var top = bounds.minY
        for (line, height) in zip(subviews, heights(ProposedViewSize(bounds.size), subviews)) {
            line.place(
                at: CGPoint(x: bounds.minX, y: top), proposal: ProposedViewSize(width: bounds.width, height: height))
            top += height + NudgeSpace.s
        }
    }

    /// Each line at its own height, but the rows no taller than the limit and the room offered leave them.
    private func heights(_ offered: ProposedViewSize, _ lines: Subviews) -> [CGFloat] {
        // A scroll view asked for its own height answers with its content's.
        var heights = lines.map { $0.sizeThatFits(ProposedViewSize(width: offered.width, height: nil)).height }
        guard let rows = lines.firstIndex(where: { $0[Scrolls.self] }) else { return heights }
        let others = heights.reduce(-NudgeSpace.s) { $0 + $1 + NudgeSpace.s } - heights[rows]
        let room = max((offered.height ?? .infinity) - others, 0)
        heights[rows] = min(tall(heights[rows], within: most.map { $0 - others }), room)
        return heights
    }

    /// How tall the rows are: all of them, or `shown`. Where the limit leaves less, what it leaves, a little shorter if
    /// that would end between two rows: the last one is cut part-way, so it's clear there are more. Never less than a row
    /// and a half.
    private func tall(_ content: CGFloat, within limit: CGFloat?) -> CGFloat {
        let whole = min(content, shown * row + (shown - 1) * NudgeSpace.s)
        guard let limit, limit < whole else { return whole }
        // How far into the last row the limit comes.
        let into = limit.truncatingRemainder(dividingBy: row + NudgeSpace.s)
        let spare = into < row / 4 ? into + NudgeSpace.s + row / 4 : max(into - row * 3 / 4, 0)
        return max(limit - spare, min(whole, row * 1.5))
    }
}

extension ReminderTray where Rows == EmptyView {
    /// Only its title and one quiet line ("Reminders are coming soon"), until the app has reminders to show.
    public init(title: String, detail: String, onClose: @escaping () -> Void) {
        self.title = title
        self.detail = detail
        self.notificationsOff = false
        self.turnOn = {}
        self.add = nil
        self.onClose = onClose
        self.rows = nil
        self.hint = false
        self.rowsShown = nil
    }
}

/// A reminders tray's done ones (spec 012, point 4; the motion prototype's): "Done · 2" with a chevron,
/// folded until it's tapped, then the ticked rows, faded and struck through. They stay until the day ends.
public struct ReminderDoneSection<Rows: View>: View {
    let count: Int
    @Binding var open: Bool
    let rows: Rows

    public init(count: Int, open: Binding<Bool>, @ViewBuilder rows: () -> Rows) {
        self.count = count
        _open = open
        self.rows = rows()
    }

    public var body: some View {
        VStack(spacing: NudgeSpace.s) {
            Button {
                withAnimation(NudgeMotion.Swipe.leave) { open.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text("Done · \(count)").font(NudgeFont.body(13, .bold, relativeTo: .footnote))
                    Image(systemName: open ? "chevron.up" : "chevron.down")
                        .font(NudgeFont.body(11, .bold, relativeTo: .caption2))
                    Spacer()
                }
                .foregroundStyle(NudgeColor.inkSoft)
                .padding(.horizontal, NudgeSpace.s).frame(minHeight: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Done, \(count)")
            .accessibilityHint(open ? "Hides the ones you've done" : "Shows the ones you've done")
            if open { rows }
        }
    }
}

/// "Notifications are off · Turn on", one quiet line in the tray and a promise's Remind me row (spec F11, decision 7).
public struct NotificationsOffLine: View {
    let turnOn: () -> Void

    /// - Parameter turnOn: open iOS Settings.
    public init(turnOn: @escaping () -> Void) { self.turnOn = turnOn }

    public var body: some View {
        Button(action: turnOn) {
            Text("\(Image(systemName: "bell.slash")) Notifications are off · \(Text("Turn on").underline())")
                .font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -NudgeSpace.s)
        .accessibilityLabel("Notifications are off")
        .accessibilityHint("Turn on in Settings")
    }
}

#Preview("Header, today, another day and no streak") {
    VStack {
        TodayHeader(streak: 41, stars: 45)
        TodayHeader(title: "Nov 26", streak: 41, stars: 45)
        TodayHeader(streak: 0, stars: 45)
        TodayHeader(title: "Nov 26", streak: 365, stars: 12_400)
    }
    .padding(.vertical).background(NudgeColor.sky)
}

#Preview("Day strip, with photo circles and empty") {
    let face = { (name: String) in StripFace(name: name) }
    VStack {
        DayStrip(
            date: "Tue, Nov 24",
            todayFaces: [
                StripFace(name: "Sam", count: 2, left: 2), face("Noah"), StripFace(name: "Priya Shah", left: 1),
            ], done: 1, total: 4,
            days: [StripDay(id: "wed", name: "Wed", faces: [face("Leo")])])
        DayStrip(
            date: "Tue, Nov 24", todayFaces: [], done: 0, total: 0, days: [StripDay(id: "wed", name: "Wed", faces: [])])
    }
    .background(NudgeColor.sky)
}

#Preview("Day strip on another day, the cue and the peek") {
    let face = { (name: String) in StripFace(name: name) }
    VStack(spacing: NudgeSpace.l) {
        DayStrip(
            date: "Tue, Nov 24",
            todayFaces: [
                StripFace(name: "Sam", count: 2, left: 2), face("Noah"), StripFace(name: "Priya Shah", left: 1),
            ], done: 1, total: 4,
            days: [
                StripDay(id: "wed", name: "Wed", faces: [face("Leo")]),
                StripDay(id: "thu", name: "Thu", faces: [face("Mom"), face("Noah"), face("Leo"), face("Sam")]),
            ], selected: 2, onSelect: { _ in })
        HStack {
            DayCue(name: "Thu", forward: true, armed: false)
            DayCue(name: "Thu", forward: true, armed: true)
            DayCue(name: "Today", forward: false, armed: false)
            DayCue(name: "Today", forward: false, armed: true)
        }
        HStack {
            Spacer()
            NextDayPeek(name: "Wed") {}
        }
    }
    .background(NudgeColor.sky)
}

#Preview("The tray risen from the reminders button") {
    VStack(spacing: NudgeChrome.gap) {
        Spacer()
        ReminderTray(title: "No reminders today", detail: "Reminders are coming soon.") {}
        HStack(spacing: NudgeChrome.gap) {
            ActionBar()
            RemindersButton(left: nil, open: true) {}
        }
    }
    .padding(.horizontal, NudgeChrome.side).nudgeSky()
}

#Preview("The tray, dark") {
    VStack(spacing: NudgeChrome.gap) {
        Spacer()
        ReminderTray(count: 2, add: {}, onClose: {}) {
            ReminderRow(
                what: "Pick up Sam's jersey", due: "For today", ping: "Pings 6 PM", who: "Sam", person: .sam, tick: {})
            ReminderRow(what: "Gym", due: "For today", ping: "Pings 7 PM", who: "Just me", person: nil, tick: {})
        }
        HStack(spacing: NudgeChrome.gap) {
            ActionBar()
            RemindersButton(left: 2, open: true) {}
        }
    }
    .padding(.horizontal, NudgeChrome.side).nudgeSky().preferredColorScheme(.dark)
}

#Preview("The tray, its glass going on behind the keyboard") {
    VStack(spacing: NudgeChrome.keyboardInset) {
        Spacer()
        ReminderTray(count: 1, add: {}, onClose: {}) {
            ReminderRow(
                what: "Pick up Sam's jersey", due: "For today", ping: "Pings 6 PM", who: "Sam", person: .sam, tick: {})
        }
        .environment(\.reminderTrayReach, 120)
        // In the keyboard's place.
        NudgeColor.background.frame(height: 322).padding(.horizontal, -NudgeChrome.side)
    }
    .padding(.horizontal, NudgeChrome.side).nudgeSky()
}

/// While swiping to another day: that day's name waits at the screen's edge, a little above the middle, and goes solid
/// once the swipe has passed the line (spec Q25). The motion prototype's `pageCue`, with its sizes.
public struct DayCue: View {
    let name: String
    let forward: Bool
    let armed: Bool

    public init(name: String, forward: Bool, armed: Bool) {
        self.name = name
        self.forward = forward
        self.armed = armed
    }

    public var body: some View {
        HStack(spacing: 4) {
            if !forward { chevron("chevron.left") }
            Text(name).font(NudgeFont.body(14, .bold, relativeTo: .subheadline))
            if forward { chevron("chevron.right") }
        }
        .foregroundStyle(armed ? NudgeColor.paper : NudgeColor.ink)
        .padding(.horizontal, 14).frame(minHeight: 36)
        .background(
            Capsule().fill(armed ? AnyShapeStyle(NudgeColor.ink) : AnyShapeStyle(NudgeColor.paper.opacity(0.85)))
        )
        .scaleEffect(armed ? 1.08 : 0.9)
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: armed)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func chevron(_ name: String) -> some View {
        Image(systemName: name).font(NudgeFont.body(12, .heavy, relativeTo: .caption))
    }
}

/// Until someone has changed day once: the next day's name peeks in at the board's right edge ("Wed 25 ›") and nudges
/// left now and then. Tapping it goes there too.
public struct NextDayPeek: View {
    let name: String
    let onTap: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.tabShown) private var shown

    public init(name: String, onTap: @escaping () -> Void) {
        self.name = name
        self.onTap = onTap
    }

    public var body: some View {
        Button(action: onTap) {
            HStack(spacing: 4) {
                Text(name).font(NudgeFont.body(13, .bold, relativeTo: .footnote))
                Image(systemName: "chevron.right").font(NudgeFont.caption.weight(.heavy))
            }
            .foregroundStyle(NudgeColor.ink)
            .padding(.leading, NudgeSpace.m).padding(.trailing, 18).frame(minHeight: 32)
            .background(
                UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16).fill(
                    NudgeColor.paper.opacity(0.9))
            )
            .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Go to \(name)")
        .phaseAnimator(reduceMotion || !shown ? [false] : [false, true]) { peek, out in
            peek.offset(x: out ? -10 : 0)
        } animation: { out in
            out ? .spring(response: 0.35, dampingFraction: 0.5).delay(2.2) : .easeOut(duration: 0.4)
        }
    }
}
