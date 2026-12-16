import NudgeUI
import SwiftUI

/// The promise card (specs/005-promises, step 8; the final Sheet/new-promise and Sheet/details · promise, with the
/// board "Exploring · F4 promises" picks): one sheet to make a promise and to see, change or answer one. Who it's with,
/// What, Details, the day on the month calendar, an optional time, Counts as, and a place for Help and Meet up. A
/// change shows Save; with none, the answers show. On its day only the day is locked.
struct PromiseSheet: View {
    enum Mode {
        /// A new promise, with these friends on it (none is just you), and its words if they're already known.
        /// On `day` when given: the day Today's strip shows (Tim, 2026-12-15); else today.
        case new([PromiseItem.Friend], text: String = "", day: String? = nil)
        case edit(PromiseItem)

        /// Tells one card from another, so opening another starts afresh.
        var id: String {
            switch self {
            case .new: "new"
            case .edit(let promise): promise.id
            }
        }
    }

    let mode: Mode
    let store: TodayStore
    let photos: ContactPhotos
    /// Your friends, for the + beside the chip.
    let friendList: FriendsStore
    let close: () -> Void
    /// The server's today.
    private let today: String
    private let original: PromiseCalls.Fields
    @State private var draft: PromiseCalls.Fields
    @State private var friends: [PromiseItem.Friend]
    @State private var pickingDay = false
    @State private var pickingFriends = false
    @Environment(\.nudgeSheetExpanded) private var expanded
    /// Every promise after today (GET /coming-up), for the day picker and "Already on Tue".
    @State private var comingUp: [String: [PromiseItem]] = [:]
    @State private var pickedDay: String
    @State private var timeShown = false
    @State private var saving = false
    /// Why the last save didn't go through, shown on the card.
    @State private var problem: String?
    /// What the first save that got no answer sent: the server may have it.
    @State private var sent: PromiseCalls.Fields?
    /// The ids a resend uses, so a retry never makes a second promise or a second move. A new promise keeps its id for
    /// good; a change gets a new action id once what's sent changes.
    @State private var newId = UUID().uuidString
    @State private var actionId = UUID().uuidString

    /// - Parameter timeShown: opens with the time wheel showing (Add a time, on the promised pill).
    init(
        _ mode: Mode, timeShown: Bool = false, store: TodayStore, photos: ContactPhotos, friends: FriendsStore,
        close: @escaping () -> Void
    ) {
        self.mode = mode
        _timeShown = State(initialValue: timeShown)
        self.store = store
        self.photos = photos
        self.friendList = friends
        self.close = close
        // The server's today; before Today has loaded, the phone's.
        let today =
            store.board?.days.first?.date
            ?? Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        self.today = today
        let fields: PromiseCalls.Fields
        let people: [PromiseItem.Friend]
        switch mode {
        case .new(let friends, let text, let day):
            people = friends
            fields = .init(
                text: text, details: "", countsAs: .meetUp, day: day.flatMap { $0 > today ? $0 : nil } ?? today,
                time: nil, place: "",
                friendIds: friends.map(\.id)
            )
        case .edit(let promise):
            people = promise.friends
            fields = .init(promise)
        }
        original = fields
        _draft = State(initialValue: fields)
        _friends = State(initialValue: people)
        _pickedDay = State(initialValue: fields.day)
    }

    private var promise: PromiseItem? {
        if case .edit(let promise) = mode { promise } else { nil }
    }
    private var onItsDay: Bool { promise?.day == today }
    /// This promise as Today last read it (its next 7 days), which carries the rhythm fields: opened from Coming up,
    /// the card's own copy doesn't.
    private var onToday: PromiseItem? {
        guard let promise else { return nil }
        return store.board?.days.lazy.flatMap(\.open).first { $0.id == promise.id }?.promise
    }
    /// The friends whose rhythm keeping it renews ("Sam"): those still on it, while it covers their rhythm (until a
    /// day past the due day is picked).
    private var renewing: [String] {
        let ids = (onToday ?? promise)?.renewsRhythmFor.filter { draft.friendIds.contains($0) } ?? []
        guard moveWarning(for: draft.day) == nil else { return [] }
        return friends.filter { ids.contains($0.id) }.map(\.shortName)
    }

    /// The move warning for `day`, about the friends still on it.
    private func moveWarning(for day: String) -> MoveWarning? {
        let onIt = (onToday?.friends ?? friends).filter { draft.friendIds.contains($0.id) }
        return MoveWarning.of(onIt, picked: day, today: today)
    }
    private var changed: Bool { draft != original }
    private var hasWords: Bool { !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        Group {
            if pickingDay {
                dayPage
            } else if pickingFriends {
                FriendPicker(
                    friends: friendList, photos: photos, chosen: friends,
                    // On its day a person can be added, not taken off; any day, someone whose part is answered stays.
                    locked: Set(
                        promise?.friends.filter { onItsDay || $0.state != "open" }.map(\.id) ?? [])
                ) { chosen in
                    friends = chosen
                    draft.friendIds = chosen.map(\.id)
                    // Just you has no place (it's only for Help and Meet up with someone).
                    if chosen.isEmpty { draft.place = "" }
                    pickingFriends = false
                } cancel: {
                    pickingFriends = false
                }
            } else {
                card
            }
        }
        .task { comingUp = await PromiseCalls.comingUp(store.api) }
        // Pick a day and Who is it with? open the sheet to full height first, so going there and back never changes its
        // height under the buttons (a fitted sheet never shrinks while it's open).
        .onChange(of: pickingDay || pickingFriends) { _, away in if away { expanded?.wrappedValue = true } }
    }

    /// The board's promise sheet (board "Exploring · one-tap promise and the promise sheet", frames E, F and G): the
    /// words as the title, then the day, time and Counts as in one card; swiped up, Details and Place, and who's on it.
    /// A new promise keeps who and What in their boxes at the top ("Remove the name"), and its full height, until its
    /// own look (I5).
    private var card: some View {
        NudgeSheet(
            eyebrow: eyebrow, eyebrowEnd: promise.map { "· \(dayWords($0.day))" },
            // A promise's own sheet keeps its maroon.
            eyebrowTint: promise == nil ? NudgeColor.inkSoft : NudgeColor.maroon,
            editableTitle: promise == nil ? nil : $draft.text, titlePrompt: "What will you do?"
        ) {
            if promise == nil {
                who
                WhatField(text: $draft.text, names: friends.map { Self.firstName($0.shortName) })
            }
            if !renewing.isEmpty {
                Label(
                    "Renews your rhythm with \(PromiseItem.joined(renewing))",
                    systemImage: "arrow.triangle.2.circlepath"
                )
                .font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.blueText)
            }
            if let promise, promise.keptYourWord, draft.day != promise.day {
                // Spec F4: the move sheet says it before you confirm.
                Text("Moving it means no Kept your word bonus.").font(NudgeFont.rowStatus)
                    .foregroundStyle(NudgeColor.inkSoft)
            }
            FieldGroup {
                Button {
                    // VoiceOver can still activate it.
                    guard !onItsDay else { return }
                    pickedDay = draft.day
                    pickingDay = true
                } label: {
                    FieldRow(
                        systemImage: "calendar", value: dayWords(draft.day),
                        trailing: onItsDay ? .locked : .link(promise == nil ? "Change" : "Move"))
                }
                .buttonStyle(.plain)
                // Not `.disabled`, which would grey the day out: the row says it's locked (frame E).
                .allowsHitTesting(!onItsDay)
                .accessibilityIdentifier("promise-day")
                time
                if !friends.isEmpty { countsAs }
            }
            if let match {
                AlreadyOnDay(
                    day: LocalDay.words(match.day, .dateTime.weekday(.abbreviated)),
                    plan: PlanLine(people: people(match.openFriends), title: match.titleWithTime),
                    addTitle: addTitle(to: match)
                ) {
                    close()
                    // The friends the title names: the ones not on it yet, as many as fit.
                    Task { await store.add(friends.map(\.id), to: match) }
                } open: {
                    store.sheet = .card(.edit(match))
                }
            }
            if let problem {
                Text(problem).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
            }
        } more: {
            FieldGroup {
                NudgeField("Details") {
                    TextField("Details", text: $draft.details, prompt: Text("Optional"), axis: .vertical)
                }
                if [.help, .meetUp].contains(draft.countsAs) && !friends.isEmpty {
                    NudgeField("Place") { TextField("Place", text: $draft.place, prompt: Text("Optional")) }
                }
            }
            if promise != nil { who }
        } footer: {
            footer
        }
        .disabled(saving)
        .interactiveDismissDisabled(saving || changed)
    }

    /// "New promise", or "Promise · Sam" before the day ("· Sat 28"), which always shows whole.
    private var eyebrow: String {
        guard let promise else { return "New promise" }
        return (["Promise"] + promise.friends.map(\.shortName).prefix(1)).joined(separator: " · ")
    }

    /// The person chip: the friends on it, or "Just you" with "Stars for you" under it.
    @ViewBuilder private var who: some View {
        if friends.isEmpty {
            HStack(spacing: NudgeSpace.s) {
                PersonChip(justYou: Bubble.Person(name: ""))
                // On its day a promise to yourself stays one: adding someone would swap Just you for them.
                if !onItsDay { AddFriendButton(showsLabel: true) { pickingFriends = true } }
            }
            Text("Stars for you. The streak is for friends.").font(NudgeFont.rowStatus)
                .foregroundStyle(NudgeColor.inkSoft)
        } else {
            HStack(spacing: NudgeSpace.s) {
                PersonChip(people(friends), size: .card)
                AddFriendButton(showsLabel: true) { pickingFriends = true }
            }
            Label("Only you see this. Nobody on it is told.", systemImage: "lock").font(NudgeFont.rowStatus)
                .foregroundStyle(NudgeColor.inkSoft)
        }
    }

    /// An optional time: tap to set it on a wheel, open under its row; Done closes it, "Remove the time" takes it off.
    @ViewBuilder private var time: some View {
        // Opening the wheel changes nothing until it's turned.
        Button {
            timeShown.toggle()
        } label: {
            FieldRow(
                systemImage: "clock", value: draft.time.map(PromiseItem.clock) ?? "Add a time",
                trailing: timeShown ? .done : .link(draft.time == nil ? "Optional" : "Change"))
        }
        .buttonStyle(.plain)
        if timeShown {
            // The sheet keeps its height and scrolls the wheel into view (frame G).
            VStack(spacing: 0) {
                DatePicker("Time", selection: timeBinding, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel).labelsHidden().frame(maxWidth: .infinity)
                if draft.time != nil {
                    NudgeButton("Remove the time", kind: .quiet) {
                        draft.time = nil
                        timeShown = false
                    }
                }
            }
            .shownWholeInSheet()
        }
    }

    /// Counts as, changed right on the card (board g, option 3): the seven kinds, words only, no stars (F7).
    private var countsAs: some View {
        Menu {
            ForEach(CountsAs.allCases, id: \.self) { kind in
                Button(kind.title, systemImage: kind.systemImage) { draft.countsAs = kind }
            }
        } label: {
            FieldRow(systemImage: draft.countsAs.systemImage, label: "Counts as", value: draft.countsAs.title)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var footer: some View {
        if promise == nil {
            NudgeButton("Promise it", systemImage: "checkmark", isLoading: saving) { Task { await save() } }
                .disabled(!hasWords)
            NudgeButton("Cancel", kind: .quiet, action: close)
        } else if changed || timeShown {
            // While anything is being changed, Save and Cancel take the answers' place, so Already showed up is never
            // under the thumb (frame G; spec, the details sheet).
            NudgeButton("Save", systemImage: "checkmark", isLoading: saving) { Task { await save() } }
                .disabled(!hasWords || !changed)
            NudgeButton("Cancel", kind: .setAside) {
                draft = original
                // The friends picked go back too, or the next save would add them.
                if let promise { friends = promise.friends }
                problem = nil
                timeShown = false
            }
        } else if let promise {
            NudgeButton("Already showed up", systemImage: "checkmark") {
                close()
                Task { await store.keep(promise) }
            }
            HStack(spacing: NudgeSheetSpace.buttonGap) {
                // Show up now, beside Call it off (frame Sheet/details · promise): only with someone to show up for,
                // and while it's on Today's board, which its sheet reads.
                if !promise.isForYourself, onToday != nil {
                    NudgeButton("Show up now", systemImage: "paperplane", kind: .outlined) {
                        store.sheet = .showUp(promise.id)
                    }
                }
                // Before its day calling it off is free; on its day it's "I can't make it", which asks first. Quiet
                // either way: setting a promise aside is never maroon (decided 2026-12-13).
                NudgeButton(onItsDay ? "I can't make it" : "Call it off", systemImage: "xmark", kind: .setAside) {
                    store.startCallOff(promise, today: today)
                }
            }
            if promise.day > today {
                HStack(spacing: NudgeSpace.xl) {
                    // Until F11 it only says reminders are coming (spec F4, board h option 1).
                    NudgeButton("Make it a reminder instead · Soon", kind: .quiet) {
                        close()
                        store.show(.soon)
                    }
                    // Only before its day: it waits 30 days in Settings → Recently deleted.
                    NudgeButton("Delete", kind: .quiet) {
                        close()
                        Task { await store.delete(promise) }
                    }
                }
            }
        }
    }

    /// The day picker, in place of the card.
    private var dayPage: some View {
        NudgeSheet(eyebrow: "Pick a day · \(hasWords ? draft.text : "your promise")") {
            DayPicker(selection: $pickedDay, today: today, plans: plans)
            if let warning = moveWarning(for: pickedDay) {
                MoveWarningLine(warning: warning)
            }
        } footer: {
            NudgeButton("Pick \(LocalDay.words(pickedDay, .dateTime.weekday(.abbreviated).month(.abbreviated).day()))")
            {
                draft.day = pickedDay
                pickingDay = false
            }
            NudgeButton("Cancel", kind: .quiet) { pickingDay = false }
        }
    }

    /// What's already on each day: this week's from Today (there even when Coming up can't be read), the rest from
    /// Coming up; this promise left out.
    private var allPlans: [String: [PromiseItem]] {
        var plans = comingUp
        for day in store.board?.days ?? [] { plans[day.date] = day.open.compactMap(\.promise) }
        return plans.mapValues { $0.filter { $0.id != promise?.id } }
    }

    private var plans: [String: [DayPicker.Plan]] {
        allPlans.mapValues { day in
            day.map { DayPicker.Plan(id: $0.id, people: people($0.openFriends), title: $0.titleWithTime) }
        }
    }

    /// A new promise whose words are already on that day (ignoring capitals and extra spaces): "Add Sam to it?".
    private var match: PromiseItem? {
        guard promise == nil, hasWords else { return nil }
        let words = { (text: String) in
            text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        return allPlans[draft.day]?.first { words($0.text) == words(draft.text) }
    }

    /// "Add Sam & Leo to it?", for the friends on this card not on it yet; nil when there's nobody to add, or when it's
    /// today's promise to yourself (adding someone on its day would swap Just you for them).
    private func addTitle(to match: PromiseItem) -> String? {
        // Only as many as fit: at most 5 on a promise.
        let new = friends.filter { friend in !match.friends.contains { $0.id == friend.id } }
            .prefix(max(0, FriendPicker.most - match.friends.count))
        guard !new.isEmpty, !(match.day == today && match.friends.isEmpty) else { return nil }
        return "Add \(PromiseItem.joined(new.map(\.shortName))) to it?"
    }

    private func people(_ friends: [PromiseItem.Friend]) -> [Bubble.Person] {
        friends.map {
            Bubble.Person(name: $0.shortName, shortName: $0.shortName, photo: photos.photo(for: $0.contactId))
        }
    }

    /// Saves a new promise, or what changed. Once saved the card closes and Today reads again; a move shows its pill
    /// with Undo. If it can't be saved the card stays as you left it, with "Couldn't save · Try again".
    private func save() async {
        saving = true
        problem = nil
        draft.friendIds = friends.map(\.id)
        // What the server may have now: the card as opened, or as an earlier unanswered try left it.
        let base = base()
        if let sent, sent != draft { actionId = UUID().uuidString }
        if sent == nil { sent = draft }
        let answer: Saving.Answer<String?>
        if let promise {
            answer = await Saving.send("Change", pause: .milliseconds(700), clock: ContinuousClock()) {
                [api = store.api, actionId, draft] in
                await PromiseCalls.change(api, id: promise.id, actionId: actionId, from: base, to: draft)
            }
        } else {
            let made = await Saving.send("Make", pause: .milliseconds(700), clock: ContinuousClock()) {
                [api = store.api, newId, draft] in
                await PromiseCalls.make(api, id: newId, draft)
            }
            if case .saved(false) = made, let first = sent, first != draft {
                // An earlier try had made it with what it sent then: change it to what the card says now.
                answer = await change(newId, since: first, actionId: actionId)
            } else {
                answer = made.map { _ -> String? in nil }
            }
        }
        saving = false
        switch answer {
        case .saved(let changeId):
            sent = nil
            close()
            if let promise, let changeId {
                store.show(
                    .note(
                        "Moved to \(dayWords(draft.day))",
                        detail: promise.keptYourWord ? "No Kept your word bonus" : nil),
                    undo: TodayStore.Undo(bubbleId: promise.id, changeId: changeId))
            }
            await store.load()
            // A made or moved promise shows in Coming up too.
            if let afterSave = store.afterSave { Task { await afterSave() } }
        case .refused(Saving.unreadable):
            // An answer that couldn't be read may well have saved: Today and Coming up, read again, show which.
            close()
            await store.load()
            if let afterSave = store.afterSave { Task { await afterSave() } }
        case .refused(let reason):
            // This try saved nothing, but an earlier unanswered one still may have: keep what it sent.
            problem = Self.why(reason)
            await store.load()
        case .failed:
            problem = "Couldn't save · Try again"
        }
    }

    /// Changes what the server holds into what the card says now.
    private func change(_ id: String, since first: PromiseCalls.Fields, actionId: String) async
        -> Saving.Answer<
            String?
        >
    {
        await Saving.send("Change", pause: .milliseconds(700), clock: ContinuousClock()) {
            [api = store.api, draft] in
            await PromiseCalls.change(api, id: id, actionId: actionId, from: first, to: draft)
        }
        .map { _ -> String? in nil }
    }

    /// The card as opened, with whatever an earlier unanswered try changed and the card has since put back: the server
    /// may have that try's value, so it's sent again.
    private func base() -> PromiseCalls.Fields {
        guard let sent else { return original }
        var base = original
        if sent.text != original.text, draft.text == original.text { base.text = sent.text }
        if sent.details != original.details, draft.details == original.details { base.details = sent.details }
        if sent.countsAs != original.countsAs, draft.countsAs == original.countsAs { base.countsAs = sent.countsAs }
        if sent.day != original.day, draft.day == original.day { base.day = sent.day }
        if sent.time != original.time, draft.time == original.time { base.time = sent.time }
        if sent.place != original.place, draft.place == original.place { base.place = sent.place }
        if sent.friendIds != original.friendIds, draft.friendIds == original.friendIds {
            base.friendIds = sent.friendIds
        }
        return base
    }

    /// The server's no, in words; trying again won't change it.
    private static func why(_ reason: String) -> String {
        switch reason {
        case "locked_on_its_day": "It's its day now, so the day can't change."
        case "past_day": "That day has passed. Pick another."
        case "past_due_day": "That's after the due day. Pick an earlier day to keep the rhythm."
        case "not_open": "It was already answered."
        default: "Couldn't save that."
        }
    }

    /// "Today", "Sat 28" within the next week, "Sat, Dec 19" after.
    private func dayWords(_ day: String) -> String {
        if day == today { return "Today" }
        if day <= LocalDay.adding(6, to: today) { return LocalDay.words(day, .dateTime.weekday(.abbreviated).day()) }
        return LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// "Sam K." is typed as "Sam".
    private static func firstName(_ shortName: String) -> String {
        shortName.split(separator: " ").first.map(String.init) ?? shortName
    }

    private var timeBinding: Binding<Date> {
        Binding {
            var parts = (draft.time ?? "18:00").split(separator: ":").compactMap { Int($0) }
            if parts.count != 2 { parts = [18, 0] }
            return Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: .now) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            draft.time = String(format: "%02d:%02d", parts.hour ?? 18, parts.minute ?? 0)
        }
    }
}

extension Saving.Answer {
    /// The same answer with its value changed.
    func map<Other: Sendable>(_ change: (Value) -> Other) -> Saving.Answer<Other> {
        switch self {
        case .saved(let value): .saved(change(value))
        case .refused(let reason): .refused(reason)
        case .failed: .failed
        }
    }
}
