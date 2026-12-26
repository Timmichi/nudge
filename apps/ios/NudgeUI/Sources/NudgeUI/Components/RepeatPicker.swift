import SwiftUI

/// How often something comes back, field for field as the API's `RepeatInput` has it; its `startsOn` is the card's day.
/// nil where one is asked for is Never. The chat keeps it on the phone with its cards.
public struct RepeatPick: Codable, Equatable, Sendable {
    public enum Every: String, Codable, Sendable { case day, week, month }

    public var every: Every
    /// 2 for every 2 weeks.
    public var interval: Int
    /// Every week's days: 0 is Sunday, 6 Saturday.
    public var weekdays: [Int]
    /// Every month's date.
    public var monthDay: Int?
    /// The last day it can come back ("2026-12-31"); nil for Never.
    public var endsOn: String?

    public init(
        every: Every, interval: Int = 1, weekdays: [Int] = [], monthDay: Int? = nil, endsOn: String? = nil
    ) {
        self.every = every
        self.interval = interval
        self.weekdays = weekdays
        self.monthDay = monthDay
        self.endsOn = endsOn
    }

    /// Picks one of Custom's days, or takes it off. The last one stays.
    mutating func toggle(_ weekday: Int) {
        if weekdays != [weekday] {
            weekdays = weekdays.contains(weekday) ? weekdays.filter { $0 != weekday } : (weekdays + [weekday]).sorted()
        }
    }
}

/// The "How it repeats" tray, inside a `PickerTray` with the repeat mark (`specs/016-repeats/spec.md`, rule 1; board
/// "Exploring · repeats and new day, no date strips", frames 2 to 4, approved by Tim on 2026-12-23): how often, or
/// Custom's days, then when it ends and what ✓ will do; or the calendar for when it ends. It keeps one height, so going
/// from one page to another moves nothing. Drawn only: each tap gives the new pick or the page to show.
public struct RepeatPicker: View {
    public enum Page: CaseIterable, Sendable {
        case howOften, custom, ends

        /// The tray's title.
        public var title: String { self == .ends ? "When it ends" : "How it repeats" }
    }

    /// A pill under How often.
    enum Choice: String, CaseIterable {
        case never = "Never"
        case everyDay = "Every day"
        case weekdays = "Weekdays"
        case everyWeek = "Every week"
        case everyTwoWeeks = "Every 2 weeks"
        case everyMonth = "Every month"
        case custom = "Custom"

        /// The pill `pick` lights on a card for `day`. Days no other pill says are Custom's.
        init(_ pick: RepeatPick?, day: String) {
            switch (pick?.every, pick?.interval, pick?.weekdays) {
            case (nil, _, _): self = .never
            case (.day, _, _): self = .everyDay
            case (.month, _, _): self = .everyMonth
            case (.week, 1, [LocalDay.weekday(day)]): self = .everyWeek
            case (.week, 2, [LocalDay.weekday(day)]): self = .everyTwoWeeks
            case (.week, 1, Self.mondayToFriday): self = .weekdays
            case (.week, _, _): self = .custom
            }
        }

        static let mondayToFriday = [1, 2, 3, 4, 5]

        /// What a tap on it picks on a card for `day`. Custom starts from the days already picked. When it ends stays.
        func pick(from now: RepeatPick?, day: String) -> RepeatPick? {
            let ends = now?.endsOn
            let its = [LocalDay.weekday(day)]
            switch self {
            case .never: return nil
            case .everyDay: return RepeatPick(every: .day, endsOn: ends)
            case .weekdays: return RepeatPick(every: .week, weekdays: Self.mondayToFriday, endsOn: ends)
            case .everyWeek: return RepeatPick(every: .week, weekdays: its, endsOn: ends)
            case .everyTwoWeeks: return RepeatPick(every: .week, interval: 2, weekdays: its, endsOn: ends)
            case .everyMonth:
                let date = LocalDay.dayOfMonth(day)
                // Every 31st, on its card for a short month's last day, stays every 31st.
                let short = LocalDay.dayOfMonth(LocalDay.adding(1, to: day)) == 1
                return RepeatPick(every: .month, monthDay: short ? max(date, now?.monthDay ?? 0) : date, endsOn: ends)
            case .custom: return now?.every == .week ? now : RepeatPick(every: .week, weekdays: its, endsOn: ends)
            }
        }
    }

    let page: Page
    let pick: RepeatPick?
    let day: String
    let first: String
    let sentence: String?
    let change: (RepeatPick?) -> Void
    let show: (Page) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// - Parameters:
    ///   - pick: what's picked; nil for Never.
    ///   - day: the card's day ("2026-11-25"), which gives Every week its day and Every month its date.
    ///   - first: the first date it makes, the preview's `firstDay`; it can't end before it.
    ///   - sentence: the preview's `line`, "Pings at 9 AM every day, starting Wed, Nov 25."; nil for Never.
    public init(
        page: Page, pick: RepeatPick?, day: String, first: String, sentence: String?,
        change: @escaping (RepeatPick?) -> Void, show: @escaping (Page) -> Void
    ) {
        self.page = page
        self.pick = pick
        self.day = day
        self.first = first
        self.sentence = sentence
        self.change = change
        self.show = show
    }

    /// The pill `pick` lights on a card for `day` ("Every week"), for when the preview's words can't be read.
    nonisolated public static func words(_ pick: RepeatPick?, day: String) -> String { Choice(pick, day: day).rawValue }

    /// `pick` once its card moves from `day` to `other`: Every week and Every month go with the day. Custom's days stay.
    nonisolated public static func pick(_ pick: RepeatPick?, day: String, movedTo other: String) -> RepeatPick? {
        let choice = Choice(pick, day: day)
        return choice == .custom ? pick : choice.pick(from: pick, day: other)
    }

    public var body: some View {
        // As tall as its words need; where the screen has less room (large text), it scrolls.
        ViewThatFits(in: .vertical) {
            pages
            ScrollView { pages }.scrollBounceBehavior(.basedOnSize)
        }
        // A new choice can start after the day it was to end, which the server refuses: then Ends is Never again.
        .onChange(of: first) { _, first in
            if let endsOn = pick?.endsOn, endsOn < first { edit { $0.endsOn = nil } }
        }
    }

    private var pages: some View {
        ZStack(alignment: .top) {
            // Underneath, hidden: every page with a sentence on two lines, which sets the one height.
            ForEach(Page.allCases, id: \.self) { content($0, sentence: " \n ") }.hidden().accessibilityHidden(true)
            content(page, sentence: sentence)
        }
    }

    private func content(_ page: Page, sentence: String?) -> some View {
        VStack(alignment: .leading, spacing: NudgeSpace.m) {
            switch page {
            case .howOften: howOften
            case .custom: custom
            case .ends: EndsCalendar(endsOn: pick?.endsOn, first: first) { day in edit { $0.endsOn = day } }
            }
            if let sentence {
                HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.s) {
                    Image(systemName: "bell").font(NudgeFont.link).foregroundStyle(NudgeColor.inkSoft)
                        .accessibilityHidden(true)
                    Text(sentence).font(NudgeFont.link).foregroundStyle(NudgeColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var howOften: some View {
        let picked = Choice(pick, day: day)
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            Text("How often").eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
            FlowLine(spacing: NudgeSpace.s, lineSpacing: NudgeSpace.xs) {
                ForEach(Choice.allCases, id: \.self) { choice in
                    pill(choice.rawValue, picked: choice == picked) {
                        change(choice.pick(from: pick, day: day))
                        if choice == .custom { show(.custom) }
                    }
                }
            }
        }
        // Never has nothing to end; its row keeps the room, so picking another choice moves nothing.
        endsRow.opacity(pick == nil ? 0 : 1).accessibilityHidden(pick == nil)
    }

    @ViewBuilder private var custom: some View {
        Button {
            show(.howOften)
        } label: {
            HStack(spacing: NudgeSpace.s) {
                Image(systemName: "chevron.left").font(NudgeFont.caption).accessibilityHidden(true)
                Text("All choices").font(NudgeFont.link)
            }
            .foregroundStyle(NudgeColor.inkSoft).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.vertical, -NudgeSpace.m)
        WeekdayButtons(picked: pick?.weekdays ?? []) { weekday in edit { $0.toggle(weekday) } }
        FlowLine(spacing: NudgeSpace.s, lineSpacing: NudgeSpace.xs) {
            pill("Every week", picked: pick?.interval == 1) { edit { $0.interval = 1 } }
            pill("Every 2 weeks", picked: pick?.interval == 2) { edit { $0.interval = 2 } }
        }
        endsRow
    }

    private func pill(_ words: String, picked: Bool, action: @escaping () -> Void) -> some View {
        ChoicePill(words, selected: picked, size: .compact, fill: NudgeColor.maroonFill, action: action)
    }

    private var endsRow: some View {
        let ends = pick?.endsOn.map { LocalDay.words($0, .dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
        // At large text the badge would sit on the "E" of Ends.
        let icon = typeSize.isAccessibilitySize ? "calendar" : "calendar.badge.minus"
        return Button {
            show(.ends)
        } label: {
            FieldGroup {
                FieldRow(systemImage: icon, value: "Ends", trailing: .link(ends ?? "Never"))
            }
        }
        .buttonStyle(.plain)
    }

    private func edit(_ change: (inout RepeatPick) -> Void) {
        guard var pick else { return }
        change(&pick)
        self.change(pick)
    }
}

/// Custom's seven days, Monday first: a tap picks one or takes it off.
private struct WeekdayButtons: View {
    let picked: [Int]
    let toggle: (Int) -> Void

    var body: some View {
        HStack(spacing: NudgeSpace.xs) {
            ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { weekday in
                let on = picked.contains(weekday)
                let name = LocalDay.weekdayName(weekday)
                if weekday != 1 { Spacer(minLength: 0) }
                Button {
                    toggle(weekday)
                } label: {
                    Text(name.prefix(1)).font(NudgeFont.textStrong).foregroundStyle(on ? .white : NudgeColor.ink)
                        .frame(maxWidth: 44).frame(height: 44)
                        .background(on ? NudgeColor.maroonFill : NudgeColor.paper, in: Circle())
                        .overlay(Circle().strokeBorder(on ? .clear : NudgeColor.line))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        // Past this a letter outgrows its circle, and seven circles can't grow across the phone.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// Every page of the tray, and Never, for previews, the gallery and the snapshot tests.
public struct RepeatPickerStates: View {
    public enum Part: CaseIterable, Sendable { case never, everyDay, custom, ends }
    let parts: [Part]

    /// - Parameter parts: which of them; the snapshot tests take one at a time, to keep each picture under 200 KB.
    public init(_ parts: [Part] = Part.allCases) { self.parts = parts }

    public var body: some View {
        VStack(spacing: NudgeSpace.xl) {
            ForEach(parts, id: \.self) { part in
                switch part {
                case .never: tray(.howOften, nil, "Never")
                case .everyDay:
                    tray(
                        .howOften, RepeatPick(every: .day), "Every day · was Never",
                        "Pings at 9 AM every day, starting Wed, Nov 25.")
                case .custom:
                    tray(
                        .custom, RepeatPick(every: .week, weekdays: [1, 3, 5]), "Mon, Wed, Fri · was Never",
                        "Pings at 9 AM on Mon, Wed and Fri, starting Wed, Nov 25.")
                case .ends:
                    tray(
                        .ends, RepeatPick(every: .day, endsOn: "2026-12-31"), "Thu, Dec 31 · was Never",
                        "Pings at 9 AM every day, starting Wed, Nov 25.")
                }
            }
        }
    }

    private func tray(
        _ page: RepeatPicker.Page, _ pick: RepeatPick?, _ detail: String, _ sentence: String? = nil
    ) -> some View {
        PickerTray(
            title: page.title, detail: detail, systemImage: "repeat", height: PickerTray<EmptyView>.keyboardHeight,
            cancel: {}, keep: {},
            picker: {
                RepeatPicker(
                    page: page, pick: pick, day: "2026-11-25", first: "2026-11-25", sentence: sentence,
                    change: { _ in }, show: { _ in })
            })
    }
}

#Preview("How it repeats") {
    ScrollView { RepeatPickerStates() }.nudgeSoftPage()
}

#Preview("How it repeats, dark") {
    ScrollView { RepeatPickerStates() }.nudgeSoftPage().preferredColorScheme(.dark)
}
