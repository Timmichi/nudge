import Combine
import NudgeUI
import SwiftUI

/// The Coming up tab (spec F4, "What you can do" 9; frame `ComingUp/promises`, laid out as the spec says): All ·
/// Promises · Reminders, the next 14 days with something on them, then one line per later month that opens to its
/// days. Search covers friends' names, what and details, everything ahead included. Reminders sit on their days after
/// the promises, and those with No day yet in one line on top (specs/012-reminders, point 6).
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
    }

    let store: ComingUpStore
    let photos: ContactPhotos
    /// A friend by id, for a reminder's face, "For Sam" and search.
    var friend: (String) -> FriendItem? = { _ in nil }
    /// Tapping a promise opens its card.
    var onOpen: (PromiseItem) -> Void = { _ in }
    /// Tapping a reminder opens its card, to change it.
    var onOpenReminder: (ReminderItem) -> Void = { _ in }
    @State private var filter = Filter.all
    /// The later months opened, by "YYYY-MM".
    @State private var openMonths: Set<String> = []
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
            HStack(spacing: NudgeSpace.s) {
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

    /// The promises' contacts, then the reminders' friends', each once.
    private var contactIds: [String] {
        guard case .loaded(let days, let months) = store.state else { return store.contactIds }
        let reminders = (days + months.flatMap(\.days)).flatMap(\.reminders) + store.noDayYet
        let theirs = reminders.compactMap { $0.friendId.flatMap(friend)?.contactId }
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
            let days = days.compactMap(shown)
            let months = months.compactMap { month -> ComingUpMonth? in
                let days = month.days.compactMap(shown)
                let count = days.reduce(0) { $0 + $1.items.count + $1.reminders.count }
                return days.isEmpty
                    ? nil : ComingUpMonth(month: month.month, name: month.name, count: count, days: days)
            }
            let noDayYet = filter.showsReminders ? store.noDayYet : []
            if !typed.isEmpty {
                found(typed, in: days + months.flatMap(\.days), noDayYet: noDayYet)
            } else if days.isEmpty && months.isEmpty && noDayYet.isEmpty {
                switch filter {
                case .all: quiet("Nothing coming up yet. Promises and reminders you make show here, by day.")
                case .promises: quiet("No promises ahead. Promises you make show here, by day.")
                case .reminders: quiet("No reminders ahead. Reminders you make show here, by day.")
                }
            } else {
                list(days, months, noDayYet: noDayYet)
            }
        }
    }

    /// What the chip shows of a day; nil when that's nothing.
    private func shown(_ day: ComingUpDay) -> ComingUpDay? {
        day.shown(promises: filter.showsPromises, reminders: filter.showsReminders)
    }

    @ViewBuilder private func list(_ days: [ComingUpDay], _ months: [ComingUpMonth], noDayYet: [ReminderItem])
        -> some View
    {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
            // On top until Repeating comes with F12, opening in place like a month (spec 012, "Smaller rules").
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
            ComingUpDay(
                date: day.date, items: day.items.filter { $0.matches(typed) }, reminders: day.reminders.filter(matches)
            ).shown(promises: true, reminders: true)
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

    /// "Thu, Dec 3", then its promises.
    /// `year`: in search, where no month line says which year, a day in another year says it ("Fri, Jan 14, 2028").
    @ViewBuilder private func dayRows(_ day: ComingUpDay, year: Bool = false) -> some View {
        let otherYear = year && day.date.prefix(4) != Self.thisYear
        Text(TodayView.headerDate(day.date) + (otherYear ? ", \(day.date.prefix(4))" : ""))
            .font(NudgeFont.label).foregroundStyle(NudgeColor.ink)
            .padding(.top, NudgeSpace.xs).accessibilityAddTraits(.isHeader)
        ForEach(day.items) { item in
            PromiseRow(
                title: item.title, detail: item.detail,
                people: item.friends.map {
                    Bubble.Person(name: $0.name, shortName: $0.name, photo: photos.photo(for: $0.contactId))
                }, action: item.promise.map { promise in { onOpen(promise) } })
        }
        ForEach(day.reminders) { reminderRow($0) }
    }

    /// A reminder with its friend's face, "For Sam" or "Just me", and its next ping; tapped, its card.
    private func reminderRow(_ reminder: ReminderItem) -> some View {
        let friend = reminder.friendId.flatMap(friend)
        return ReminderAheadRow(
            what: reminder.what,
            // Its friend not loaded yet: "Reminder", never "Just me" for a friend's reminder.
            detail: reminder.friendId == nil ? "Just me" : friend.map { "For \(plainName($0.name))" } ?? "Reminder",
            nextPing: ReminderWords.nextPing(reminder),
            person: friend.map {
                Bubble.Person(name: $0.fullName, shortName: $0.name, photo: photos.photo(for: $0.contactId))
            }
        ) { onOpenReminder(reminder) }
    }

    /// "2026", in the phone's calendar year (Gregorian, like the server's dates).
    private static var thisYear: String { String(Calendar(identifier: .gregorian).component(.year, from: .now)) }

    private func quiet(_ words: String) -> some View {
        Text(words).font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl).padding(.horizontal, NudgeSpace.l)
    }
}
