import SwiftUI

/// A calendar day as the API writes it ("2026-12-19"), worked out in UTC so no time zone moves it. The phone never
/// decides what "today" is: the screen passes the server's.
public enum LocalDay {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.locale = Locale(identifier: "en_US")
        // Weeks start on Monday, as on the board.
        calendar.firstWeekday = 2
        return calendar
    }()

    static func date(_ day: String) -> Date? {
        try? Date.ISO8601FormatStyle().year().month().day().dateSeparator(.dash).parse(day)
    }

    static func string(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// The day `count` days after `day` (before, when negative).
    public static func adding(_ count: Int, to day: String) -> String {
        guard let date = date(day), let moved = calendar.date(byAdding: .day, value: count, to: date) else {
            return day
        }
        return string(moved)
    }

    /// `day` in words: `.dateTime.weekday(.abbreviated).month(.abbreviated).day()` is "Sat, Dec 19".
    public static func words(_ day: String, _ style: Date.FormatStyle) -> String {
        guard let date = date(day) else { return day }
        var style = style
        style.timeZone = .gmt
        style.locale = Locale(identifier: "en_US")
        // The grid's calendar, so a phone set to another calendar names the same day the grid picks.
        style.calendar = calendar
        return date.formatted(style)
    }

    /// The first day of the month `day` is in.
    static func startOfMonth(_ day: String) -> String { String(day.prefix(8)) + "01" }

    /// The days on a month's calendar, a week a row from Monday; nil before the 1st and after the last day.
    static func monthGrid(_ month: String) -> [[String?]] {
        guard let first = date(month), let count = calendar.range(of: .day, in: .month, for: first)?.count else {
            return []
        }
        let lead = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let days: [String?] = Array(repeating: nil, count: lead) + (0..<count).map { adding($0, to: month) }
        let padded = days + Array(repeating: nil, count: (7 - days.count % 7) % 7)
        return stride(from: 0, to: padded.count, by: 7).map { Array(padded[$0..<$0 + 7]) }
    }

    /// The Monday-to-Sunday week `day` is in.
    static func week(_ day: String) -> [String?] {
        guard let date = date(day) else { return [] }
        let back = (calendar.component(.weekday, from: date) - calendar.firstWeekday + 7) % 7
        return (0..<7).map { adding($0 - back, to: day) }
    }
}

/// Picks a promise's day on a month calendar that shows what's already on each day (board "Exploring · F4 promises",
/// c, round 2: faces option 1 and maroon option 4, picked 2026-12-07): each day shows two faces, then "+3"; the day
/// picked is maroon. Under it, what's on that day, two at first; "Show all 5" lists them all and folds the month to
/// that week ("Show month" opens it again). Any day from today on can be picked, busy or not; earlier days are faded.
public struct DayPicker: View {
    /// Something already on a day.
    public struct Plan: Identifiable, Sendable {
        public let id: String
        public let people: [Bubble.Person]
        /// What and when ("Holiday party · 8 PM").
        public let title: String
        public init(id: String, people: [Bubble.Person], title: String) {
            self.id = id
            self.people = people
            self.title = title
        }
    }

    @Binding var selection: String
    let today: String
    let plans: [String: [Plan]]
    @State private var month: String
    @State private var listOpen = false

    /// - Parameters:
    ///   - selection: the day picked ("2026-12-19").
    ///   - today: the server's today.
    ///   - plans: what's on each day, by day.
    public init(selection: Binding<String>, today: String, plans: [String: [Plan]]) {
        _selection = selection
        self.today = today
        self.plans = plans
        _month = State(initialValue: LocalDay.startOfMonth(selection.wrappedValue))
    }

    /// For previews: starts with the list open and the month folded to its week.
    init(selection: Binding<String>, today: String, plans: [String: [Plan]], listOpen: Bool) {
        self.init(selection: selection, today: today, plans: plans)
        _listOpen = State(initialValue: listOpen)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            header
            HStack(spacing: 0) {
                ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, letter in
                    Text(letter).font(NudgeFont.caption).foregroundStyle(NudgeColor.inkSoft).frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: NudgeSpace.xs) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 0) {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, day in
                            if let day { cell(day) } else { Color.clear.frame(maxWidth: .infinity, minHeight: 52) }
                        }
                    }
                }
            }
            list
        }
        .animation(NudgeMotion.settle, value: listOpen)
        // A new day shows its month again, with its list folded.
        .onChange(of: selection) { _, day in
            month = LocalDay.startOfMonth(day)
            listOpen = false
        }
        // Past this, seven days no longer fit across the phone.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var rows: [[String?]] { listOpen ? [LocalDay.week(selection)] : LocalDay.monthGrid(month) }

    private var header: some View {
        HStack {
            Text(LocalDay.words(listOpen ? selection : month, .dateTime.month(.wide).year()))
                .font(NudgeFont.display(20, relativeTo: .title3)).foregroundStyle(NudgeColor.ink)
            Spacer()
            if listOpen {
                link("Show month", systemImage: "chevron.down") { listOpen = false }
            } else {
                let first = month <= LocalDay.startOfMonth(today)
                Group {
                    Button {
                        month = LocalDay.startOfMonth(LocalDay.adding(-1, to: month))
                    } label: {
                        // Quiet when there's no earlier month to go to.
                        Image(systemName: "chevron.left").frame(width: 44, height: 44)
                            .foregroundStyle(first ? NudgeColor.quiet.opacity(0.5) : NudgeColor.inkSoft)
                    }
                    .disabled(first)
                    .accessibilityLabel("Previous month")
                    Button {
                        month = LocalDay.startOfMonth(LocalDay.adding(31, to: month))
                    } label: {
                        Image(systemName: "chevron.right").frame(width: 44, height: 44)
                            .foregroundStyle(NudgeColor.inkSoft)
                    }
                    .accessibilityLabel("Next month")
                }
                .font(NudgeFont.link).buttonStyle(.plain)
            }
        }
    }

    private func cell(_ day: String) -> some View {
        let picked = day == selection
        let past = day < today
        let onDay = plans[day] ?? []
        return Button {
            selection = day
        } label: {
            VStack(spacing: NudgeSpace.xs) {
                Text(LocalDay.words(day, .dateTime.day())).font(NudgeFont.body(17, .medium, relativeTo: .body))
                    .foregroundStyle(picked ? .white : past ? NudgeColor.quiet : NudgeColor.ink)
                // A fixed line for the faces, so every day's number sits at the same height.
                ZStack { faces(onDay, picked: picked) }.frame(height: 16)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background {
                let shape = RoundedRectangle(cornerRadius: NudgeRadius.small)
                if picked {
                    shape.fill(NudgeColor.maroonFill).padding(.horizontal, 2)
                } else if day == today {
                    shape.strokeBorder(NudgeColor.ink, lineWidth: 1.5).padding(.horizontal, 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(past)
        .accessibilityLabel(
            LocalDay.words(day, .dateTime.weekday(.wide).month(.wide).day())
                + (onDay.isEmpty ? "" : ", \(onDay.count) \(onDay.count == 1 ? "plan" : "plans")")
        )
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    /// Two faces, then "+3" for everyone else on that day; a dot when only promises to yourself are on it.
    @ViewBuilder
    private func faces(_ onDay: [Plan], picked: Bool) -> some View {
        var seen = Set<String>()
        let people = onDay.flatMap(\.people).filter { seen.insert($0.name).inserted }
        if people.isEmpty {
            if !onDay.isEmpty {
                Circle().fill(picked ? .white : NudgeColor.inkSoft).frame(width: 5, height: 5)
            }
        } else {
            HStack(spacing: -5) {
                ForEach(Array(people.prefix(2).enumerated()), id: \.offset) { index, person in
                    PersonPhoto(name: person.name, photo: person.photo, size: 16)
                        .overlay(Circle().strokeBorder(NudgeColor.paper, lineWidth: 1))
                        .zIndex(Double(2 - index))
                }
                if people.count > 2 {
                    Text("+\(people.count - 2)").font(NudgeFont.body(10, .heavy, relativeTo: .caption2))
                        .foregroundStyle(picked ? .white : NudgeColor.inkSoft).padding(.leading, 7)
                }
            }
        }
    }

    @ViewBuilder private var list: some View {
        let onDay = plans[selection] ?? []
        if !onDay.isEmpty {
            VStack(alignment: .leading, spacing: NudgeSpace.s) {
                Text("Already on \(LocalDay.words(selection, .dateTime.weekday(.abbreviated).day()))")
                    .font(NudgeFont.label).foregroundStyle(NudgeColor.inkSoft)
                ForEach(listOpen ? onDay : Array(onDay.prefix(2))) { plan in
                    PlanLine(people: plan.people, title: plan.title)
                }
                if onDay.count > 2 {
                    if listOpen {
                        link("Show less", systemImage: "chevron.up") { listOpen = false }
                    } else {
                        link("Show all \(onDay.count)", systemImage: "chevron.down") { listOpen = true }
                    }
                }
            }
        }
    }

    /// "Show month ⌄", "Show less ⌃": a control, in ink soft (2026-12-07).
    private func link(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: NudgeSpace.xs) {
                Text(title)
                Image(systemName: systemImage).font(NudgeFont.caption).accessibilityHidden(true)
            }
            .font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -NudgeSpace.s)
    }
}

/// The next days as tiles, to pick one in a tap (the final Sheet/pick-a-new-day): the weekday over the date, the one
/// picked in ink. "Another date…" under them opens the day picker.
///
/// `.promise` is a rhythm nudge's PROMISE FOR row (frame `Sheet/details · rhythm nudge`, DECIDED 2026-12-15): maroon,
/// as promise things are; "Today" and "Tomorrow" over their weekday, other days over their date, the due day's tile
/// saying "due day", and More… as the last tile when `more` is given. A tap picks it at once; nothing is picked before.
public struct DayTiles: View {
    public enum Style: Sendable {
        /// The weekday over the date, the one picked in ink.
        case week
        /// Days to promise a rhythm nudge for, counted from `today`, with its `due` day marked.
        case promise(today: String, due: String?)
    }

    @Binding var selection: String?
    let days: [String]
    let style: Style
    let more: (() -> Void)?

    /// - Parameters:
    ///   - days: the days to offer, in order ("2026-12-09").
    ///   - more: a last tile, More…, for days not shown (the calendar); nil for none.
    public init(selection: Binding<String?>, days: [String], style: Style = .week, more: (() -> Void)? = nil) {
        _selection = selection
        self.days = days
        self.style = style
        self.more = more
    }

    /// The 7 days after `today`.
    public static func week(after today: String) -> [String] { (1...7).map { LocalDay.adding($0, to: today) } }

    public var body: some View {
        HStack(spacing: 6) {
            ForEach(days, id: \.self) { day in
                let picked = day == selection
                let words = words(day)
                Button {
                    selection = day
                } label: {
                    tile(top: words.top, under: words.under, picked: picked)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(words.under == "due day" ? "\(words.spoken), due day" : words.spoken)
                .accessibilityAddTraits(picked ? .isSelected : [])
            }
            if let more {
                Button(action: more) { tile(top: "More…", under: nil, picked: false) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("More days")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// What a tile says: its top line, the line under it, and the day in full for VoiceOver.
    private func words(_ day: String) -> (top: String, under: String?, spoken: String) {
        let spoken = LocalDay.words(day, .dateTime.weekday(.wide).month(.wide).day())
        let weekday = LocalDay.words(day, .dateTime.weekday(.abbreviated))
        switch style {
        case .week:
            return (weekday, LocalDay.words(day, .dateTime.day()), spoken)
        case .promise(let today, let due):
            let top =
                day == today ? "Today" : day == LocalDay.adding(1, to: today) ? "Tomorrow" : weekday
            let under =
                day == due
                ? "due day" : top == weekday ? LocalDay.words(day, .dateTime.month(.abbreviated).day()) : weekday
            // Says the words on the tile first: "Tomorrow, Wednesday, December 16".
            return (top, under, top == weekday ? spoken : "\(top), \(spoken)")
        }
    }

    @ViewBuilder private func tile(top: String, under: String?, picked: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: NudgeRadius.small)
        switch style {
        case .week:
            VStack(spacing: 2) {
                if let under {
                    Text(top).font(NudgeFont.caption)
                        .foregroundStyle(picked ? Color.white.opacity(0.8) : NudgeColor.inkSoft)
                    Text(under).font(NudgeFont.display(20, relativeTo: .title3))
                        .foregroundStyle(picked ? Color.white : NudgeColor.ink)
                } else {
                    Text(top).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(picked ? NudgeColor.night : NudgeColor.paper, in: shape)
            .overlay(shape.strokeBorder(picked ? .clear : NudgeColor.line))
            .contentShape(Rectangle())
        case .promise:
            VStack(spacing: 1) {
                Text(top).font(NudgeFont.textStrong).foregroundStyle(picked ? Color.white : NudgeColor.maroon)
                if let under {
                    Text(under).font(NudgeFont.caption)
                        .foregroundStyle(picked ? Color.white.opacity(0.8) : NudgeColor.inkSoft)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(picked ? NudgeColor.maroonFill : NudgeColor.paper, in: shape)
            .overlay(shape.strokeBorder(picked ? .clear : NudgeColor.maroon))
            .contentShape(Rectangle())
        }
    }
}

/// The day picker and tiles with the board's Christmas month, for previews and the gallery.
struct DayPickerStates: View {
    @State private var day = "2026-12-19"
    @State private var folded = "2026-12-19"
    @State private var tile: String? = "2026-12-11"
    @State private var promised: String?
    private static let plans: [String: [DayPicker.Plan]] = [
        "2026-12-08": [.init(id: "a", people: [.sam], title: "Basketball · 7 PM")],
        "2026-12-10": [.init(id: "b", people: [.priya, .leo], title: "Dinner")],
        "2026-12-12": [.init(id: "c", people: [], title: "Go for a run")],
        "2026-12-17": [
            .init(id: "d", people: [.noah], title: "Movie night"),
            .init(id: "e", people: [.mom, .sam], title: "Lunch"),
        ],
        "2026-12-19": [
            .init(id: "f", people: [.sam], title: "Holiday party · 8 PM"),
            .init(id: "g", people: [.priya], title: "Ice skating · 2 PM"),
            .init(id: "h", people: [.leo], title: "Secret Santa swap"),
            .init(id: "i", people: [.noah], title: "Movie night · 7 PM"),
            .init(id: "j", people: [.mom], title: "Bake cookies"),
        ],
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: NudgeSpace.l) {
            DayPicker(selection: $day, today: "2026-12-07", plans: Self.plans)
            // After "Show all 5": the month folds to the week, "Show month" on the right.
            DayPicker(selection: $folded, today: "2026-12-07", plans: Self.plans, listOpen: true)
            DayTiles(selection: $tile, days: DayTiles.week(after: "2026-12-07"))
            // A rhythm nudge due Fri: Today, Tomorrow, the due day, More… (DECIDED 2026-12-15).
            DayTiles(
                selection: $promised, days: ["2026-12-08", "2026-12-09", "2026-12-11"],
                style: .promise(today: "2026-12-08", due: "2026-12-11"), more: {})
        }
    }
}

#Preview("Day picker") {
    ScrollView { DayPickerStates().padding(NudgeSpace.page) }.background(NudgeColor.background)
}

#Preview("Day picker, dark") {
    ScrollView { DayPickerStates().padding(NudgeSpace.page) }.background(NudgeColor.background)
        .preferredColorScheme(.dark)
}
