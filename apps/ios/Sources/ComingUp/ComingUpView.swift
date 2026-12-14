import Combine
import NudgeUI
import SwiftUI

/// The Coming up tab (spec F4, "What you can do" 9; frame `ComingUp/promises`, laid out as the spec says): All ·
/// Promises · Reminders, the next 14 days with something on them, then one line per later month that opens to its
/// days. Search covers friends' names, what and details, everything ahead included. Reminders come with F11.
struct ComingUpView: View {
    enum Filter: CaseIterable {
        case all, promises, reminders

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
    @Binding var tab: TabBar.Tab
    var onSettings: () -> Void = {}
    /// Tapping a promise opens its card.
    var onOpen: (PromiseItem) -> Void = { _ in }
    @State private var search = ""
    @State private var filter = Filter.all
    /// The later months opened, by "YYYY-MM".
    @State private var openMonths: Set<String> = []
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: NudgeSpace.m) {
                    SearchField("Search coming up", text: $search)
                    HStack(spacing: NudgeSpace.s) {
                        ForEach(Filter.allCases, id: \.self) { option in
                            FilterChip(option.title, selected: filter == option) { filter = option }
                        }
                    }
                    content
                }
                .padding(.horizontal, NudgeSpace.page).padding(.top, NudgeSpace.s).padding(.bottom, NudgeSpace.xxl)
            }
            .scrollDismissesKeyboard(.immediately)
            .refreshable { await store.load() }
            VStack(spacing: NudgeSpace.s) {
                ActionBar()
                TabBar(selection: $tab)
            }
            .padding(.horizontal, NudgeSpace.m)
        }
        .nudgePlainPage()
        .ignoresSafeArea(.keyboard)
        // Read again on opening the tab and when the day changes: tomorrow's promises move to Today.
        .task { await store.load() }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) {
            _ in Task { await store.load() }
        }
        // Read from Contacts whenever what's ahead changes, so a new photo there shows up here.
        .task(id: store.contactIds) { await photos.load(store.contactIds) }
        // Back to Nudge, a photo may have changed in Contacts (as on Friends).
        .onChange(of: scenePhase) { old, new in
            if old != .active && new == .active { Task { await photos.load(store.contactIds) } }
        }
    }

    // The same layout as Today's and Friends' headers (a line, then the title), so the title and the gear don't move
    // when you switch tabs.
    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(countLine).eyebrow(.page).foregroundStyle(NudgeColor.inkSoft)
                Text("Coming up").font(NudgeFont.pageTitle).foregroundStyle(NudgeColor.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: NudgeSpace.s)
            Chip(systemImage: "gearshape", label: "Settings", action: onSettings)
        }
        .padding(.horizontal, NudgeSpace.page).padding(.top, NudgeSpace.s)
    }

    /// "3 promises ahead", "Nothing planned yet", or "What's ahead" until the list is read.
    private var countLine: String {
        guard case .loaded(let days, let months) = store.state else { return "What's ahead" }
        let count = days.reduce(0) { $0 + $1.items.count } + months.reduce(0) { $0 + $1.count }
        switch count {
        case 0: return "Nothing planned yet"
        case 1: return "1 promise ahead"
        default: return "\(count) promises ahead"
        }
    }

    @ViewBuilder private var content: some View {
        if filter == .reminders {
            quiet("Reminders are coming soon.")
        } else {
            promises
        }
    }

    @ViewBuilder private var promises: some View {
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
            if !typed.isEmpty {
                found(typed, in: days + months.flatMap(\.days))
            } else if days.isEmpty && months.isEmpty {
                quiet("Nothing coming up yet. Promises you make show here, by day.")
            } else {
                list(days, months)
            }
        }
    }

    @ViewBuilder private func list(_ days: [ComingUpDay], _ months: [ComingUpMonth]) -> some View {
        VStack(alignment: .leading, spacing: NudgeSpace.s) {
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

    /// Search: the days with a match, each with only its matches.
    @ViewBuilder private func found(_ typed: String, in days: [ComingUpDay]) -> some View {
        let matching = days.compactMap { day in
            let items = day.items.filter { $0.matches(typed) }
            return items.isEmpty ? nil : ComingUpDay(date: day.date, items: items)
        }
        if matching.isEmpty {
            quiet("Nothing ahead matches “\(typed)”.")
        } else {
            VStack(alignment: .leading, spacing: NudgeSpace.s) {
                ForEach(matching) { dayRows($0, year: true) }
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
    }

    /// "2026", in the phone's calendar year (Gregorian, like the server's dates).
    private static var thisYear: String { String(Calendar(identifier: .gregorian).component(.year, from: .now)) }

    private func quiet(_ words: String) -> some View {
        Text(words).font(NudgeFont.text).foregroundStyle(NudgeColor.inkSoft).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).padding(.top, NudgeSpace.xxl).padding(.horizontal, NudgeSpace.l)
    }
}
