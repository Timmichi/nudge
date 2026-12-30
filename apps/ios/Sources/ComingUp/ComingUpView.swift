import Combine
import NudgeUI
import SwiftUI

/// The Coming up tab (spec F4, "What you can do" 9; frame `ComingUp/promises`, laid out as the spec says): All ·
/// Promises · Reminders, the next 14 days with something on them, then one line per later month that opens to its
/// days. Search covers friends' names, what and details, everything ahead included. Reminders sit on their days after
/// the promises. On top, what repeats in one card (specs/016-repeats, rule 9), then the reminders with No day yet in one
/// line (specs/012-reminders, point 6).
struct ComingUpView: View {
    enum Filter: CaseIterable {
        case all, promises, reminders

        var showsPromises: Bool { self != .reminders }
        var showsReminders: Bool { self != .promises }

        var title: String {
            switch self {
            case .all: "All"
            case .promises: "Promises"
            case .reminders: "Reminders"
            }
        }

        /// What the chip shows of a day; nil when that's nothing.
        func shown(_ day: ComingUpDay) -> ComingUpDay? { day.only { shows(promise: $0.isPromise) } }

        /// What the chip shows of what repeats.
        func shown(_ repeating: [RepeatItem]) -> [RepeatItem] { repeating.filter { shows(promise: $0.isPromise) } }

        private func shows(promise: Bool) -> Bool { promise ? showsPromises : showsReminders }
    }

    let store: ComingUpStore
    let photos: ContactPhotos
    /// A friend by id, for the face and name on a reminder or a repeat, and search.
    var friend: (String) -> FriendItem? = { _ in nil }
    /// Today's date in Nudge, whose day ends at 3 AM ("Next: tomorrow").
    var today: () -> String = { NudgeDay.of(.now) }
    /// Tapping a promise opens its card.
    var onOpen: (PromiseItem) -> Void = { _ in }
    /// What tapping something that repeats does: it opens its card. nil leaves the row without a tap.
    var openRepeat: (RepeatItem) -> (() -> Void)? = { _ in nil }
    /// Tapping a reminder opens its card, to change it.
    var onOpenReminder: (ReminderItem) -> Void = { _ in }
    @State private var filter = Filter.all
    /// The later months opened, by "YYYY-MM".
    @State private var openMonths: Set<String> = []
    /// "Repeating" opened.
    @State private var repeatingOpen = false
    /// "No day yet" opened.
    @State private var noDayYetOpen = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(ChromeState.self) private var chrome
    /// Coming up is the tab showing; it stays mounted under the others (spec 009).
    @Environment(\.tabShown) private var shown

    /// What's typed in search at the bottom (spec 009). Only the tab showing filters by it, so a hidden list keeps its
    /// rows and its scroll.
    private var search: String { shown ? chrome.searchText : "" }

    var body: some View {
        ListPage(tab: .comingUp) {
            ListFilters(tab: .comingUp) {
                ForEach(Filter.allCases, id: \.self) { option in
                    FilterChip(option.title, selected: filter == option) { filter = option }
                }
            }
            content
        }
        .refreshable { await store.load() }
        // HomeView reads it with Today; opening the tab tries again only if that failed. Read again when the day
        // changes: tomorrow's promises move to Today.
        .onChange(of: shown) { _, shown in
            if shown && store.state == .failed { Task { await store.load() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) {
            _ in Task { await store.load() }
        }
        // Read from Contacts whenever what's ahead changes, so a new photo there shows up here.
        .task(id: contactIds) { await photos.load(contactIds) }
        // Back to Nudge, a photo may have changed in Contacts (as on Friends).
        .onChange(of: scenePhase) { old, new in
            if old != .active && new == .active { Task { await photos.load(contactIds) } }
        }
    }

    /// The promises' contacts, then the reminders' friends' and those of everything that repeats, each once.
    private var contactIds: [String] {
        guard case .loaded(let days, let months) = store.state else { return store.contactIds }
        let reminders = (days + months.flatMap(\.days)).flatMap(\.reminders) + store.noDayYet
        let friendIds = reminders.compactMap(\.friendId) + store.repeating.flatMap(\.friendIds)
        let theirs = friendIds.compactMap { friend($0)?.contactId }
        var seen = Set<String>()
        return (store.contactIds + theirs).filter { seen.insert($0).inserted }
    }

    @ViewBuilder private var content: some View {
        switch store.state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
        case .failed:
            VStack(spacing: NudgeSpace.m) {
                Text("Couldn't load what's coming up.").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                NudgeButton("Try again", kind: .outlined) { Task { await store.load() } }.fixedSize()
            }
            .frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl)
        case .loaded(let days, let months):
            let typed = search.trimmingCharacters(in: .whitespaces)
            let days = days.compactMap(filter.shown)
            let months = months.compactMap { month -> ComingUpMonth? in
                let days = month.days.compactMap(filter.shown)
                let count = days.reduce(0) { $0 + $1.rows.count }
                return days.isEmpty
                    ? nil : ComingUpMonth(month: month.month, name: month.name, count: count, days: days)
            }
            let noDayYet = filter.showsReminders ? store.noDayYet : []
            let repeating = filter.shown(store.repeating)
            if !typed.isEmpty {
                found(typed, in: days + months.flatMap(\.days), noDayYet: noDayYet)
            } else if days.isEmpty && months.isEmpty && noDayYet.isEmpty && repeating.isEmpty {
                switch filter {
                case .all: quiet("Nothing coming up yet. Promises and reminders you make show here, by day.")
                case .promises: quiet("No promises ahead. Promises you make show here, by day.")
                case .reminders: quiet("No reminders ahead. Reminders you make show here, by day.")
                }
            } else {
                list(days, months, repeating: repeating, noDayYet: noDayYet)
            }
        }
    }

    @ViewBuilder private func list(
        _ days: [ComingUpDay], _ months: [ComingUpMonth], repeating: [RepeatItem], noDayYet: [ReminderItem]
    ) -> some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            if !repeating.isEmpty {
                RepeatingCard(count: repeating.count, isOpen: repeatingOpen) {
                    withAnimation(NudgeMotion.settle) { repeatingOpen.toggle() }
                } rows: {
                    let today = today()
                    ForEach(repeating) {
                        RepeatItemRow(item: $0, today: today, friend: friend, photos: photos, action: openRepeat($0))
                    }
                }
            }
            // Right under Repeating, opening in place like a month (spec 012, "Smaller rules").
            if !noDayYet.isEmpty {
                NoDayYetRow(whats: noDayYet.map(\.what), isOpen: noDayYetOpen) {
                    withAnimation(NudgeMotion.settle) { noDayYetOpen.toggle() }
                }
                if noDayYetOpen { ForEach(noDayYet) { reminderRow($0) } }
            }
            if !days.isEmpty {
                ListHeader("Next 2 weeks")
                ForEach(days) { dayRows($0) }
            }
            if !months.isEmpty {
                // The frame says "Later", a retired word (CLAUDE.md, Words).
                ListHeader("Further ahead")
                ForEach(months) { month in
                    let open = openMonths.contains(month.month)
                    MonthRow(name: month.name, count: month.count, isOpen: open) {
                        withAnimation(NudgeMotion.settle) {
                            if open { openMonths.remove(month.month) } else { openMonths.insert(month.month) }
                        }
                    }
                    if open { ForEach(month.days) { dayRows($0) } }
                }
            }
        }
    }

    /// Search: the days with a match, each with only its matches, then the No day yet ones that match.
    @ViewBuilder private func found(_ typed: String, in days: [ComingUpDay], noDayYet: [ReminderItem]) -> some View {
        let matches = { (reminder: ReminderItem) in
            reminder.matches(typed, friendName: reminder.friendId.flatMap(friend)?.fullName)
        }
        let matching = days.compactMap { day in
            day.only { row in
                switch row {
                case .promise(let item): item.matches(typed)
                case .reminder(let reminder): matches(reminder)
                case .notMade(let item): item.matches(typed, friends: item.friendIds.compactMap(friend))
                }
            }
        }
        let noDay = noDayYet.filter(matches)
        if matching.isEmpty && noDay.isEmpty {
            quiet("Nothing ahead matches “\(typed)”.")
        } else {
            VStack(alignment: .leading, spacing: NudgeSpace.s) {
                ForEach(matching) { dayRows($0, year: true) }
                if !noDay.isEmpty {
                    Text("No day yet").font(NudgeFont.label).foregroundStyle(NudgeColor.ink)
                        .padding(.top, NudgeSpace.xs).accessibilityAddTraits(.isHeader)
                    ForEach(noDay) { reminderRow($0) }
                }
            }
        }
    }

    /// "Thu, Dec 3", then its rows.
    /// `year`: in search, where no month line says which year, a day in another year says it ("Fri, Jan 14, 2028").
    @ViewBuilder private func dayRows(_ day: ComingUpDay, year: Bool = false) -> some View {
        let otherYear = year && day.date.prefix(4) != Self.thisYear
        Text(TodayView.headerDate(day.date) + (otherYear ? ", \(day.date.prefix(4))" : ""))
            .font(NudgeFont.label).foregroundStyle(NudgeColor.ink)
            .padding(.top, NudgeSpace.xs).accessibilityAddTraits(.isHeader)
        ForEach(day.rows) { row in
            switch row {
            case .promise(let item): promiseRow(item)
            case .reminder(let reminder): reminderRow(reminder)
            case .notMade(let item): notMadeRow(item)
            }
        }
    }

    private func promiseRow(_ item: ComingUpItem) -> some View {
        let open = item.promise.map { promise in { onOpen(promise) } }
        return PromiseRow(
            title: item.title, detail: item.detail,
            people: item.friends.map {
                Bubble.Person(name: $0.name, shortName: $0.name, photo: photos.photo(for: $0.contactId))
            }, repeats: item.repeats, action: open
        )
        .comingUpTip("Tap a plan to open it.", action: open)
    }

    /// A reminder with its friend's face, "For Sam" or "Just me", and its next ping; tapped, its card.
    private func reminderRow(_ reminder: ReminderItem) -> some View {
        ReminderAheadRow(
            what: reminder.what, detail: forWhom(reminder.friendId), nextPing: ReminderWords.nextPing(reminder),
            person: reminder.friendId.flatMap(friend).map(photos.person), repeats: reminder.repeats
        ) { onOpenReminder(reminder) }
        .comingUpTip("Tap a reminder to open it.") { onOpenReminder(reminder) }
    }

    /// A date not made yet looks like one that is.
    @ViewBuilder private func notMadeRow(_ item: RepeatItem) -> some View {
        let people = item.friendIds.compactMap(friend).map(photos.person)
        if let countsAs = item.countsAs {
            PromiseRow(
                title: item.line, detail: [countsAs.title, item.clock].compactMap(\.self).joined(separator: " · "),
                people: people, repeats: item.words, action: openRepeat(item)
            )
            .comingUpTip("Tap a plan to open it.", action: openRepeat(item))
        } else {
            ReminderAheadRow(
                what: item.text, detail: forWhom(item.friendIds.first),
                nextPing: ReminderWords.nextPing(item.pings, on: item.next), person: people.first, repeats: item.words,
                action: openRepeat(item)
            )
            .comingUpTip("Tap a reminder to open it.", action: openRepeat(item))
        }
    }

    /// Its friend not loaded yet: "Reminder", never "Just me" for a friend's reminder.
    private func forWhom(_ friendId: String?) -> String {
        guard let friendId else { return "Just me" }
        return friend(friendId).map { "For \(plainName($0.name))" } ?? "Reminder"
    }

    /// "2026", in the phone's calendar year (Gregorian, like the server's dates).
    private static var thisYear: String { String(Calendar(identifier: .gregorian).component(.year, from: .now)) }

    private func quiet(_ words: String) -> some View {
        Text(words).font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl).padding(.horizontal, NudgeSpace.l)
    }
}

extension View {
    /// Every kind of row can be the first one ahead, so each carries the tab's tip.
    fileprivate func comingUpTip(_ line: String, action: (() -> Void)?) -> some View {
        tabTip(.comingUp, "What's after today", line: line, action: action)
    }
}
