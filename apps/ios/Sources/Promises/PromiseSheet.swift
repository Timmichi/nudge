import NudgeUI
import SwiftUI

/// The promise card (specs/005-promises, step 8; the final Sheet/new-promise and Sheet/details · promise, with the
/// board "Exploring · F4 promises" picks): one sheet to make a promise and to see, change or answer one. Who it's with,
/// What, Details, the day on the month calendar, an optional time, Counts as, and a place for Help and Meet up. A
/// promise's changes save by themselves, in place (specs/013-edit-in-place); a new one is made with Promise it. On its
/// day only the day is locked.
struct PromiseSheet: View {
    enum Mode {
        /// A new promise, with these friends on it (with none it asks who), and its words if they're already known.
        /// On `day` when given: the day Today's strip shows (Tim, 2026-12-15); else today. From a reminder's "Make it a
        /// promise", that reminder, marked done once the promise is made (specs/012-reminders, "Smaller rules").
        case new([PromiseItem.Friend], text: String = "", day: String? = nil, from: ReminderItem? = nil)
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
    /// A new promise's fields until Promise it.
    @State private var newDraft: PromiseCalls.Fields
    /// Everyone who has been on the card, so a friend taken off and put back (or an Undo) still has a face.
    @State private var known: [PromiseItem.Friend]
    /// A text field has the keyboard: the words wait for it to go before they're saved.
    @State private var typing = false
    /// The Day page shows, slid in over the card (2026-12-16).
    @State private var pickingDay = false
    /// "You already promised to call Mom on Fri.", over the card until it's answered or Back.
    @State private var already: AlreadyPromised?
    /// I did it earlier's own sheet, in this one's place.
    @State private var pickingEarlier = false
    /// "Who else?" shows over the day, time and counts as, from ＋ Add.
    @State private var adding = false
    /// Its More: the whole friend list, slid in over the card.
    @State private var pickingFriends = false
    /// The "How it repeats" tray, over the card.
    @State private var repeatEdit: RepeatEdit?
    /// A new promise's repeat, once ✓ kept one.
    @State private var newRepeat: RepeatEdit?
    /// The card was short when the friend list or the repeats tray opened, and goes back to short.
    @State private var wasShort = false
    /// The face whose Remove menu shows.
    @State private var menuFace: String?
    /// The part below the fold shows: swiped up, on a screen too short to fold it away, or with VoiceOver.
    @State private var detailsShown = false
    /// A page of the Time of day row, over the card.
    @State private var timePage: TimeOfDayPage?
    /// Its reminder page was opened here: "Change" stays, so a reminder just turned off can go on again.
    @State private var changedReminder = false
    /// The reminder as this card last saved it: a promise past Today's 7 days has no fresher copy to read back.
    /// Its reminder's pings still to come before a move this card made, and the day and time moved from: "Reminder
    /// moved to Sat 6 PM · Keep the old time" (spec 7) until the card closes.
    @State private var movedFrom: (pings: [ReminderItem.Ping], when: When)?
    /// A new promise's reminder: its switch once touched (nil: NewReminder.startsOn); its pings once picked by
    /// hand (nil: the server's default, read into `defaultPings` for the day and time on the card).
    @State private var newRemindOn: Bool?
    @State private var newPings: [ReminderItem.Ping]?
    /// The default pings show beside `newPings`: a default one was among them when the day or time changed.
    @State private var newDefaultsJoin = false
    @State private var defaultPings: [ReminderItem.Ping]?
    @Environment(\.nudgeSheetExpanded) private var expanded
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// "Notifications are off · Turn on" on the reminder's page (decision 7).
    @Environment(PushNotifications.self) private var push: PushNotifications?
    /// Every promise after today (GET /coming-up), for the day picker and "Already on Tue".
    @State private var comingUp: [String: [PromiseItem]] = [:]
    /// A kind was picked by hand (or from "Sounds like…"): the guess under the card stops.
    @State private var kindChosen = false
    /// Promise it is out.
    @State private var saving = false
    /// Why Promise it didn't go through, shown on the card.
    @State private var problem: String?
    /// What the first Promise it that got no answer sent: the server may have it.
    @State private var sent: PromiseCalls.Fields?
    /// The ids a resend uses, so a retry never makes a second promise: it keeps its id for good, and the change that
    /// follows a made one gets a new action id once what's sent changes.
    @State private var newId = UUID().uuidString.lowercased()
    @State private var actionId = UUID().uuidString
    /// A new promise's Who (specs/014-quick-promise): who's picked, and the name typed while choosing. Words typed for
    /// What stay in the draft while the last face is off, hidden behind the name filter, and show again on a pick.
    @State private var whoPick: WhoPick
    @State private var whoTyped = ""
    /// The title has the keyboard: a new promise's Return walks Who, What, Day and Time.
    @State private var titleTyping = false
    /// The Day or Time row being typed into, while Return walks them, and what's typed there.
    @State private var step: TypedStep?
    @State private var dayTyped = ""
    @State private var timeTyped = ""
    @FocusState private var dayTyping: Bool
    @FocusState private var timeTyping: Bool

    private enum TypedStep { case day, time }

    init(
        _ mode: Mode, store: TodayStore, photos: ContactPhotos, friends: FriendsStore, close: @escaping () -> Void
    ) {
        self.mode = mode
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
        case .new(let friends, let text, let day, let reminder):
            people = friends
            // From a reminder's "Make it a promise": its times still to come, as picked by hand.
            let toCome = reminder.map(PromiseRemindMe.toCome)?.filter { ping in
                ReminderWords.moment(ping).map { $0 > .now } ?? false
            }
            _newPings = State(initialValue: toCome?.isEmpty == false ? toCome : nil)
            _whoPick = State(initialValue: WhoPick(picked: friends.map(\.id)))
            fields = .init(
                text: text, details: "", countsAs: .meetUp, day: day.flatMap { $0 > today ? $0 : nil } ?? today,
                time: nil, place: "",
                friendIds: friends.map(\.id)
            )
        case .edit(let promise):
            people = promise.friends
            _whoPick = State(initialValue: WhoPick(picked: promise.friends.map(\.id)))
            fields = .init(promise)
        }
        original = fields
        _newDraft = State(initialValue: fields)
        _known = State(initialValue: people)
    }

    private var promise: PromiseItem? {
        if case .edit(let promise) = mode { promise } else { nil }
    }

    /// A promise's changes, saved in place; nil until the first one.
    private var edits: InPlaceEdits? { promise.flatMap { store.sheetEdits($0.id) } }

    /// What the card shows: a new promise's fields, or a promise's as changed in place, which every change saves.
    private var draft: PromiseCalls.Fields {
        get { edits?.shown ?? newDraft }
        nonmutating set {
            guard let promise else {
                newDraft = newValue
                return
            }
            // A time of day can still be tapped as the sheet slides away.
            guard store.sheet != nil else { return }
            let edits = store.editing(
                promise.id, promise: true, from: original, repeating: current?.repeats == nil ? nil : current)
            edits.card = current.flatMap { $0.repeats == nil ? ($0, known) : nil }
            edits.typing = typing
            edits.change(newValue)
        }
    }
    private var fields: Binding<PromiseCalls.Fields> {
        Binding {
            draft
        } set: {
            draft = $0
        }
    }
    /// Who it's with, as the card shows them.
    private var friends: [PromiseItem.Friend] {
        draft.friendIds.compactMap { id in known.first { $0.id == id } }
    }
    /// The promise as the server now has it: Today's copy, read again after each save, else as its repeat last left it,
    /// else the one it opened with.
    private var current: PromiseItem? { onToday ?? edits?.repeating ?? promise }
    /// Its day as saved: a move saved in place counts at once, even past Today's 7 days.
    private var day: String? { edits?.saved.day ?? current?.day }
    private var onItsDay: Bool { day == today }
    /// A date of a repeat that isn't made yet: the card is the repeat's own (`RepeatItem.card`).
    private var notMade: Bool { promise?.isNotMade == true }
    /// Its day can't change here: it's today, or the date isn't made yet and only the repeat could move it.
    private var dayStays: Bool { onItsDay || notMade }
    /// Nobody comes off from its day on.
    private var fromItsDay: Bool { (day ?? draft.day) <= today }
    /// This promise as Today last read it (its next 7 days), which carries the due days: opened from Coming up,
    /// the card's own copy doesn't.
    private var onToday: PromiseItem? { bubble?.promise }
    private var bubble: TodayBoard.Item? {
        guard let promise else { return nil }
        return store.sheetBoard?.days.lazy.flatMap(\.open).first { $0.id == promise.id }
    }

    /// The days I did it earlier offers: up to 6 back, never before the promise was made. None when it isn't late.
    private var earlierDays: [String] {
        guard let from = bubble?.doneFrom else { return [] }
        return EarlierDay.before(today).filter { $0 >= from }
    }

    /// What `day` means for the friends still on it: a new promise's for someone due now, unless they have a promise
    /// sooner; else the move warning.
    private func dayWarning(for day: String) -> MoveWarning? {
        if promise == nil {
            guard day > today else { return nil }
            // Coming up's list too: it's read before the card opens, and has a repeat's dates not made yet.
            let sooner =
                allPlans.values.joined().filter { $0.day >= today && $0.day < day }.flatMap(\.openFriends).map(\.id)
                + store.promisedAhead().filter { $0.day >= today && $0.day < day }.flatMap(\.friendIds)
            return MoveWarning.new(
                with: draft.friendIds.filter { !sooner.contains($0) }.compactMap { id in
                    friendList.all.first { $0.id == id }
                }, today: today, pastMidnight: NudgeDay.isPastMidnight(.now))
        }
        let onIt = (onToday?.friends ?? friends).filter { draft.friendIds.contains($0.id) }
        return MoveWarning.of(onIt, picked: day, flame: store.sheetBoard?.flameToLose ?? 0)
    }
    private var changed: Bool { draft != original || newRepeat != nil }
    private var hasWords: Bool { !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        ZStack {
            if pickingDay {
                dayPage.transition(.sheetPage(reduceMotion: reduceMotion))
            } else if let already {
                AlreadyPromisedSheet(
                    asked: already, photos: photos, friends: friendList,
                    back: SheetBack(draft.text) { ask(nil) }
                ) {
                    store.sheet = .card(.edit(already.promise))
                } another: {
                    ask(nil)
                    Task { await make() }
                }
                .transition(.sheetPage(reduceMotion: reduceMotion))
            } else if pickingEarlier, let promise = onToday, let late = bubble?.daysLate, !earlierDays.isEmpty {
                EarlierPromiseSheet(
                    promise: promise, late: late, days: earlierDays, today: today, store: store, photos: photos,
                    friends: friendList
                ) { day in
                    closeToAnswer()
                    Task { await store.keep(promise, on: day) }
                }
            } else if timePage == .time {
                PromiseTimePage(time: draft.time, back: backWords) { time in
                    openTimePage(nil)
                    draft.time = time
                } close: {
                    openTimePage(nil)
                }
                .keepsSheetHeight()
                .transition(.sheetPage(reduceMotion: reduceMotion))
            } else if let timePage, promise == nil || reminder != nil {
                ZStack {
                    if case .ping(let pick) = timePage {
                        pingPage(pick).transition(.sheetPage(reduceMotion: reduceMotion))
                    } else {
                        reminderPage.transition(.sheetPageUnder(reduceMotion: reduceMotion))
                    }
                }
                .keepsSheetHeight()
                .transition(.sheetPage(reduceMotion: reduceMotion))
            } else if pickingFriends {
                FriendPicker(
                    friends: friendList, photos: photos, chosen: friends,
                    // As saved, not as opened: on its day a friend just added stays too, but one whose save failed can
                    // still come off.
                    locked: Set(
                        (edits?.saved.friendIds ?? draft.friendIds).filter {
                            PromiseFaces.stays($0, savedFriends: promise?.friends ?? [], fromItsDay: fromItsDay)
                        }),
                    back: SheetBack(hasWords ? draft.text : "Promise") { showFriendList(false) }
                ) { chosen in
                    known += chosen.filter { friend in !known.contains { $0.id == friend.id } }
                    let picked = chosen.map(\.id)
                    var next = draft
                    // Anyone already on it keeps their place, unticked and ticked again too.
                    next.friendIds =
                        draft.friendIds.filter(picked.contains) + picked.filter { !draft.friendIds.contains($0) }
                    draft = next
                    adding = false
                    showFriendList(false)
                }
                .keepsSheetHeight()
                .transition(.sheetPage(reduceMotion: reduceMotion))
            } else {
                card.transition(.sheetPageUnder(reduceMotion: reduceMotion))
            }
        }
        // Under the tray the card only shows what's picked.
        .allowsHitTesting(repeatEdit == nil).accessibilityHidden(repeatEdit != nil)
        .overlay(alignment: .bottom) {
            if let repeatEdit {
                RepeatTray(
                    edit: Binding {
                        self.repeatEdit ?? repeatEdit
                    } set: {
                        self.repeatEdit = $0
                    }, api: store.api, cancel: closeRepeats, keep: { Task { await keepRepeat() } }
                )
                .ignoresSafeArea(edges: .bottom)
                .transition(.move(edge: .bottom))
            }
        }
        // Read again after each saved move too, so a promise past Today's 7 days has a fresh copy: back on its first
        // day, the copy says the bonus is on offer again, and the next move away warns.
        .task(id: edits?.saved.day) {
            let read = await PromiseCalls.comingUp(store.api)
            // A failed read answers empty: it never replaces one already read, nor does a read a newer move replaced.
            guard !Task.isCancelled else { return }
            if !read.days.isEmpty || comingUp.isEmpty { comingUp = read.days }
            if !read.repeats.isEmpty { store.repeats = read.repeats }
        }
        // A new promise's default reminder follows its day and time of day; times picked by hand stay, as code never changes
        // them (Tim, 2026-12-21). On the sheet, not the card, so a page over the card doesn't cancel the read; a read
        // cancelled or failed keeps the last one.
        .task(id: promise == nil ? when : nil) {
            guard promise == nil else { return }
            let read = await ReminderCalls.promiseDefaults(
                store.api, day: draft.day, time: draft.time, partOfDay: draft.partOfDay)
            if !Task.isCancelled, let read { defaultPings = read }
        }
        // So does its repeat ("Every Tue" on a card moved to Wednesday), and the row's words with it.
        .onChange(of: draft.day) { _, day in newRepeat = newRepeat?.moved(to: day) }
        .task(id: newRepeat?.asked?.sent(from: draft.day)) {
            if let read = await newRepeat?.read(store.api), !Task.isCancelled { newRepeat?.answered(read) }
        }
        // Picking a time of day turns a new promise's reminder on, clearing it turns it off, unless a ping was picked by
        // hand. Once sent, it stays as it was sent.
        .onChange(of: draft.remindsByDefault) { if promise == nil, sent == nil, newPings == nil { newRemindOn = nil } }
        .onChange(of: when) { before, now in
            guard promise != nil else {
                // Times picked by hand stay; a default one among them gives way to the new default.
                if sent == nil, !newDefaultsJoin, let picked = newPings {
                    let kept = NewReminder.handPicked(picked, defaults: defaultPings)
                    newPings = kept.picked
                    newDefaultsJoin = kept.picked != nil && kept.joinsDefaults
                }
                if sent == nil { defaultPings = TimeOfDay.expected(draft, today: today, now: .now) }
                return
            }
            // A made promise's move: what its reminder had before, for "Keep the old time"; moved back, nothing to say.
            // Not on a repeating date: nothing has moved until its card closes. Nor for another part of the day, whose
            // reminder is what was picked.
            if draft.partOfDay != before.partOfDay {
                movedFrom = nil
            } else if movedFrom == nil, current?.repeats == nil, let savedReminder, savedReminder.on {
                movedFrom = (PromiseRemindMe.toCome(savedReminder), before)
            } else if movedFrom?.when == now {
                movedFrom = nil
            }
        }
        // Opened afresh, Today's copy of its reminder is the newest.
        .onAppear { if let promise { store.promiseReminders[promise.id] = nil } }
        .onKeyboard { up in
            typing = up
            edits?.typing = up
        }
        .task {
            guard promise == nil else { return }
            // As the friend picker does: a list that failed or hasn't come yet would leave no faces.
            if friendList.all.isEmpty { Task { await friendList.load() } }
        }
        // A new promise opens at full height with the keyboard on its title (spec 014), unless who and what are known
        // already (a friend's page with words), when it's ready for Promise it.
        .opensReadyToType(promise == nil && (whoPick.choosing || !hasWords), typing: $titleTyping)
        .onChange(of: dayTyping) { _, now in if !now, step == .day { step = nil } }
        .onChange(of: timeTyping) { _, now in if !now, step == .time { step = nil } }
        // The friend list and the repeats tray need the full height: dragged down, it goes back up.
        .onChange(of: (pickingFriends || repeatEdit != nil) && expanded?.wrappedValue == false) { _, low in
            if low { expanded?.wrappedValue = true }
        }
        // Swiped back down, the short card's faces take no taps: the menu goes too.
        .onChange(of: detailsShown) { _, shown in if !shown { menuFace = nil } }
    }

    /// The board's promise sheet (board "Exploring · one-tap promise and the promise sheet", frames E, F and G): the
    /// words as the title, who's on it as a row of faces, then the day, time and Counts as in one card; swiped up,
    /// Details and Place.
    /// The title is edited in place, by tapping it or its pencil; a new promise's says "What will you do?" until then,
    /// with "Remove the name" under it when it names who it's with.
    private var card: some View {
        NudgeSheet(
            eyebrow: eyebrow, eyebrowEnd: promise == nil ? nil : "· \(dayWords(draft.day))",
            // A promise's own sheet keeps its maroon.
            eyebrowTint: promise == nil ? NudgeColor.inkSoft : NudgeColor.maroon,
            editableTitle: promise == nil && whoPick.choosing ? $whoTyped : fields.text,
            titlePrompt: promise == nil
                ? whoPick.prompt(names: friends.map { Self.firstName(plainName($0.shortName)) }) : "What will you do?",
            titleNames: promise == nil && !whoPick.choosing
                ? friends.map { Self.firstName(plainName($0.shortName)) } : [],
            saveLine: saveLine
        ) {
            if promise == nil {
                NewPromiseWho(
                    who: whoPick, typed: whoTyped, people: whoCanBeOnIt, friends: friendList.state, photos: photos,
                    warning: dayWarning(for: draft.day), onTap: tapFace)
            }
            if promise != nil { faceRow }
            FieldGroup {
                if step == .day {
                    TypedFieldRow(
                        systemImage: "calendar", text: $dayTyped, prompt: "Type a day", label: "Day",
                        answer: litDay.map(dayWords), typing: $dayTyping
                    ) { if let litDay { pickDay(litDay) } }
                } else {
                    dayRow
                }
                timeOfDay
                // Stays as sent, like the reminder.
                repeatsRow.disabled(sent != nil)
                if !friends.isEmpty { countsAs }
            }
            .allowsHitTesting(!adding).accessibilityHidden(true, isEnabled: adding)
            // Gone once "Who else?" has faded in over them, or they would show through it as More slides in. Back at
            // once, under it, as it fades out.
            .opacity(adding ? 0 : 1)
            .animation(adding ? .easeOut(duration: 0.1).delay(0.3) : nil, value: adding)
            // Laid over the rows, which keep their place, so it has their height and nothing moves. Taps go through it to
            // them from the moment Done is tapped, while it's still fading out.
            .overlay {
                whoElse.opacity(adding ? 1 : 0).allowsHitTesting(adding).accessibilityHidden(true, isEnabled: !adding)
            }
            .animation(NudgeMotion.settle, value: adding)
            if let promise = current, let reminder {
                if let from = movedFrom,
                    let moved = PromiseRemindMe.moved(from: from.pings, to: reminder, today: today, now: .now)
                {
                    // "Reminder moved to Sat 6 PM · Keep the old time": the card's quiet link, as "Sounds like…".
                    NudgeButton("Reminder moved to \(moved.to) · Keep the old time", systemImage: "bell", kind: .quiet)
                    {
                        Task {
                            if await store.changePings(reminder, to: moved.back, of: promise.id) != nil {
                                movedFrom = nil
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let kind = soundsLike {
                // "Sounds like a gift · Count it as Give": NudgeUI's quiet link, one tap switches the kind.
                NudgeButton(
                    "\(KindWords.soundsLike(kind)) · Count it as \(kind.title)", systemImage: kind.systemImage,
                    kind: .quiet
                ) {
                    draft.countsAs = kind
                    kindChosen = true
                }
                .accessibilityIdentifier("sounds-like")
                .frame(maxWidth: .infinity, alignment: .leading)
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
            if let problem = problem ?? edits?.refusal ?? tooEarly {
                Text(problem).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
            }
        } more: {
            // Each stops at the server's limit, with "9 left" as it gets close: past it, Promise it failed with no reason.
            FieldGroup {
                NudgeField("Details") {
                    VStack(alignment: .leading, spacing: NudgeSpace.xs) {
                        TextField("Details", text: fields.details, prompt: Text("Optional"), axis: .vertical)
                            .limited(fields.details, to: .details)
                        LimitCounter(text: draft.details, limit: .details)
                    }
                }
                if [.help, .meetUp].contains(draft.countsAs) && !friends.isEmpty {
                    NudgeField("Place") {
                        // Beside the words, as on a friend's name: under them it would be behind the keyboard.
                        HStack(alignment: .firstTextBaseline, spacing: NudgeSpace.xs) {
                            TextField("Place", text: fields.place, prompt: Text("Optional"))
                                .limited(fields.place, to: .place)
                            LimitCounter(text: draft.place, limit: .place).fixedSize()
                        }
                    }
                }
            }
            // A new promise says it under its faces.
            if promise != nil {
                whoLine.onAppear { detailsShown = true }.onDisappear { detailsShown = false }
            }
        } footer: {
            footer
        }
        .modifier(
            WalkedByReturn(
                on: promise == nil, typing: $titleTyping, findsNames: whoPick.choosing, action: titleReturn)
        )
        // A new promise's title is typed as it opens: the faces and the card slide down as its words wrap.
        .slidesUnderSheetTitle(promise == nil)
        // The rows slide down as the line about who would be late comes under the faces, and back up as it goes.
        .animation(reduceMotion ? nil : NudgeMotion.settle, value: promise == nil ? dayWarning(for: draft.day) : nil)
        // The day and time picks on the keyboard's top edge, in place of its hide icon, while those rows are typed into.
        .keyboardStrip(step != nil) { picks }
        .faceMenu(open: $menuFace, label: { id in "Remove \(name(of: id))" }) { id in
            draft.friendIds.removeAll { $0 == id }
        }
        .disabled(saving)
        // A promise's changes are already saving; a new one's words would be lost, or what the tray has picked.
        .nudgeSheetStaysOpen(repeatEdit != nil || (promise == nil && (saving || changed)))
    }

    private var repeatsRow: some View {
        Button(action: openRepeats) {
            RepeatsRow(
                RepeatsLine(
                    value: (repeatEdit ?? newRepeat)?.words ?? current?.repeats?.words ?? "Never",
                    lit: repeatEdit != nil))
        }
        .buttonStyle(.plain)
    }

    private func openRepeats() {
        SheetKeyboard.putAway()
        problem = nil
        guard let promise = current else {
            let edit = RepeatEdit(
                newRepeat?.pick, words: newRepeat?.words ?? "Never", day: draft.day, startsOn: draft.day,
                times: newShownOn ? Set(newToCome.map(\.time)).sorted() : [])
            return atFullHeight(true) { repeatEdit = edit }
        }
        Task {
            guard let edit = await store.repeatEdit(promise, day: draft.day, reminder: reminder) else {
                problem = "Couldn't load how it repeats. Try again."
                return
            }
            if repeatEdit == nil { atFullHeight(true) { repeatEdit = edit } }
        }
    }

    private func closeRepeats() { atFullHeight(false) { repeatEdit = nil } }

    /// ✓: the pick is saved, and the tray waits until it is. Never on one that repeats is Stop repeating, which asks. A
    /// new promise keeps it for Promise it.
    private func keepRepeat() async {
        guard let edit = repeatEdit, edit.changed else { return closeRepeats() }
        guard let promise = current else {
            newRepeat = edit.pick == nil ? nil : edit
            return closeRepeats()
        }
        guard let pick = edit.pick else {
            store.sheet = .stopRepeating(promise)
            return
        }
        repeatEdit?.saving = true
        let problem = await store.saveRepeat(pick, startsOn: edit.startsOn, of: promise, actionId: newId)
        repeatEdit?.saving = false
        repeatEdit?.problem = problem
        guard problem == nil else { return }
        movedFrom = nil
        closeRepeats()
    }

    /// The day: tap to open the Day page; on its day, locked.
    private var dayRow: some View {
        Button {
            // VoiceOver can still activate it.
            guard !dayStays else { return }
            openDayPage()
        } label: {
            FieldRow(
                systemImage: "calendar", value: dayWords(draft.day),
                trailing: onItsDay ? .locked : notMade ? .none : .link(promise == nil ? "Change" : "Move"))
        }
        .buttonStyle(.plain)
        // Not `.disabled`, which would grey the day out: the row says it's locked (frame E).
        .allowsHitTesting(!dayStays)
        .accessibilityIdentifier("promise-day")
    }

    /// "Saved · Undo" or "Couldn't save · Try again" on the top line, for a promise's changes in place.
    private var saveLine: SheetSaveLine? {
        switch edits?.line {
        case .saved: .saved { edits?.undo() }
        case .failed: .failed { edits?.tryAgain() }
        case nil: nil
        }
    }

    /// "New promise", or "Promise" before the day ("· Sat 28"), which always shows whole: the faces say who.
    private var eyebrow: String {
        guard promise != nil else { return whoPick.eyebrow(names: friends.map { plainName($0.shortName) }) }
        return "Promise"
    }

    /// Who's on it, as the row of faces (spec F4, "Everyone on a promise").
    private var faceRow: some View {
        FaceRow(
            faces: PromiseFaces.faces(friends) { photos.photo(for: $0) },
            // On the short card a tap does nothing, so a stray tap there can't take anyone off.
            onTap: detailsShown ? { openMenu($0) } : nil, add: { adding = true }
        )
        .accessibilityElement(children: .contain).accessibilityIdentifier("promise-faces")
    }

    /// "Who else?": your closest four who aren't on it, then More.
    private var whoElse: some View {
        WhoElseCard(
            friends: PromiseFaces.addable(friendList.all, on: draft.friendIds) { photos.photo(for: $0) },
            full: draft.friendIds.count >= FriendPicker.most,
            none: friendList.all.isEmpty ? NewPromiseWho.noFaces(friendList.state) : "All your friends are on it.",
            tap: putOn, more: { showFriendList(true) }, done: { adding = false }
        )
        .accessibilityElement(children: .contain).accessibilityIdentifier("who-else")
        .task(id: adding) { if adding, friendList.all.isEmpty { await friendList.load() } }
    }

    /// One tap in "Who else?" puts a friend on. The faces are still there for a moment as they fade at five.
    private func putOn(_ id: String) {
        guard !draft.friendIds.contains(id), draft.friendIds.count < FriendPicker.most else { return }
        remember(id)
        draft.friendIds.append(id)
    }

    /// A friend from your list has a face on the card.
    private func remember(_ id: String) {
        guard let friend = friendList.all.first(where: { $0.id == id }), !known.contains(where: { $0.id == id })
        else { return }
        known.append(.init(id: friend.id, shortName: friend.name, contactId: friend.contactId, state: "open"))
    }

    private func showFriendList(_ shown: Bool) { atFullHeight(shown) { pickingFriends = shown } }

    /// Runs `change` as the sheet grows to full height in the same motion, or as it goes back to how it was.
    private func atFullHeight(_ full: Bool, _ change: () -> Void) {
        if full { wasShort = expanded?.wrappedValue == false }
        withAnimation(NudgeMotion.page(reduceMotion: reduceMotion)) {
            if full || wasShort { expanded?.wrappedValue = full }
            change()
        }
    }

    /// Under the details: who sees it.
    private var whoLine: some View {
        Label("Only you see this. Nobody on it is told.", systemImage: "lock").font(NudgeFont.rowStatus)
            .foregroundStyle(NudgeColor.inkSoft)
    }

    /// A tap on a face: its Remove menu, unless they can't come off.
    private func openMenu(_ id: String) {
        guard let promise,
            PromiseFaces.removable(
                id, friendIds: draft.friendIds, savedFriends: promise.friends, fromItsDay: fromItsDay)
        else { return }
        menuFace = id
    }

    /// A friend on the card, named as a sentence says it ("Priya").
    private func name(of id: String) -> String {
        known.first { $0.id == id }.map { plainName($0.shortName) } ?? ""
    }

    /// Time of day, under the day. While Return walks the rows, the time is typed over its first line, which keeps its
    /// place, so nothing under it moves.
    private var timeOfDay: some View {
        let reminds = promise == nil ? newReminds : reminder.map(Self.reminds) ?? []
        return PromiseTimeOfDay(
            fields: fields, today: today, reminds: reminds,
            canChange: (promise == nil || reminder != nil)
                && (!reminds.isEmpty || draft.remindsByDefault || changedReminder),
            typing: step == .time, open: openTimePage
        )
        .overlay(alignment: .top) {
            if step == .time {
                TypedFieldRow(
                    systemImage: "clock", text: $timeTyped, prompt: "Type a time", label: "Time",
                    answer: typedAnswer, typing: $timeTyping, returnLabel: .done
                ) {
                    // Words that aren't a time keep the row open, as Day does; when every time they can mean has
                    // passed today, nothing is lit and the time is left empty (spec 014, point 5).
                    guard !timePicks.isEmpty else { return }
                    setTime(litTime)
                    // "no" typed takes the part of the day off too; nothing typed keeps it.
                    if litTime == .noTime, !timeTyped.trimmingCharacters(in: .whitespaces).isEmpty {
                        draft.partOfDay = nil
                    }
                    go(nil)
                }
            }
        }
    }

    /// The kind the words sound like, when it isn't the one Counts as says (spec 014, point 8): shown under the card
    /// until a kind is picked by hand. Never switched by itself. On a made promise, only once its words change here:
    /// its kind may have been picked by hand before.
    private var soundsLike: CountsAs? {
        if case .edit = mode, draft.text == original.text { return nil }
        guard !friends.isEmpty, !kindChosen, let kind = KindWords.guess(draft.text), kind != draft.countsAs else {
            return nil
        }
        return kind
    }

    /// Counts as, changed right on the card (board g, option 3): the seven kinds, each with its stars (F7).
    private var countsAs: some View {
        Menu {
            ForEach(CountsAs.allCases, id: \.self) { kind in
                Button(kind.choice, systemImage: kind.systemImage) {
                    draft.countsAs = kind
                    kindChosen = true
                }
            }
        } label: {
            FieldRow(systemImage: draft.countsAs.systemImage, label: "Counts as", value: draft.countsAs.title)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var footer: some View {
        if promise == nil {
            NudgeButton("Promise it", systemImage: "checkmark", isLoading: saving, action: promiseIt)
                // Nobody picked is the Who step again: it waits for a friend, even with words kept for What.
                .disabled(!hasWords || whoPick.choosing || repeatEdit != nil)
                // A hardware keyboard: Command-Return (spec 014, point 6).
                .keyboardShortcut(.return, modifiers: .command)
            NudgeButton("Cancel", kind: .quiet, action: close)
        } else if let promise, notMade {
            // Nothing to answer yet: it can be skipped, or the repeat stopped.
            NudgeButton("Skip this one", systemImage: "xmark", kind: .setAside) {
                close()
                Task { await store.skipNotMade(promise) }
            }
            stopRepeating(promise)
        } else if let promise = current {
            NudgeButton("Did it", systemImage: "checkmark") {
                closeToAnswer()
                Task { await store.keep(promise) }
            }
            if !earlierDays.isEmpty {
                NudgeButton("I did it earlier", kind: .outlined) { pickingEarlier = true }
            }
            HStack(spacing: NudgeSheetSpace.buttonGap) {
                // Show up now, beside Call it off (frame Sheet/details · promise): only while it's on Today's
                // board, which its sheet reads.
                if onToday != nil {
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
            if let day, day > today {
                HStack(spacing: NudgeSpace.xl) {
                    // Called off at no cost, and a reminder for its day instead (specs/012-reminders, spec 8).
                    NudgeButton("Make it a reminder instead", kind: .quiet) {
                        closeToAnswer()
                        Task { await store.makeReminderInstead(promise) }
                    }
                    // Only before its day: it waits 30 days in Settings → Recently deleted.
                    NudgeButton("Delete", kind: .quiet) {
                        closeToAnswer()
                        Task { await store.delete(promise) }
                    }
                }
            }
            if promise.repeats != nil { stopRepeating(promise) }
        }
    }

    private func stopRepeating(_ promise: PromiseItem) -> some View {
        NudgeButton("Stop repeating", kind: .quiet) { store.sheet = .stopRepeating(promise) }
    }

    /// Closed by an answer: a repeating date's changes go with it, for this date only, with no question.
    private func closeToAnswer() {
        edits?.asks = false
        close()
    }

    // MARK: A new promise's keyboard walk (specs/014-quick-promise)

    /// Your friends in the Friends tab's order, after anyone already on it whom the list lacks (opened from a friend's
    /// page before the list has loaded), so everyone on it has a face to take them off.
    private var whoCanBeOnIt: [NewPromiseWho.Person] {
        let listed = friendList.all.map {
            NewPromiseWho.Person(id: $0.id, name: $0.name, fullName: $0.fullName, contactId: $0.contactId)
        }
        let missing = known.filter { friend in
            whoPick.friendIds.contains(friend.id) && !listed.contains { $0.id == friend.id }
        }
        return missing.map {
            NewPromiseWho.Person(id: $0.id, name: $0.shortName, fullName: $0.shortName, contactId: $0.contactId)
        } + listed
    }

    /// A tap on a face: picks it or takes it off, and the card's friends follow.
    private func tapFace(_ id: String) {
        whoPick.tap(id)
        remember(id)
        var next = draft
        next.friendIds = whoPick.friendIds
        draft = next
        whoTyped = ""
    }

    /// Return in the title: picks the ringed face while choosing (nobody without a match), then goes from What to Day
    /// once there are words.
    private func titleReturn() {
        if whoPick.choosing {
            let friends = whoCanBeOnIt.map { (id: $0.id, name: $0.fullName) }
            if let ringed = whoPick.ringed(friends, typed: whoTyped) { tapFace(ringed) }
        } else if hasWords {
            go(.day)
        }
    }

    /// Moves the keyboard to the Day or Time row, or puts it away. The row comes first, then its keyboard, so the
    /// keyboard goes straight from field to field.
    private func go(_ next: TypedStep?) {
        step = next
        switch next {
        case .day:
            dayTyped = ""
            Task { dayTyping = true }
        case .time:
            timeTyped = ""
            Task { timeTyping = true }
        case nil:
            dayTyping = false
            timeTyping = false
        }
    }

    /// The day Return takes: the sheet's day with nothing typed, else what's typed ("fri").
    private var litDay: String? {
        dayTyped.trimmingCharacters(in: .whitespaces).isEmpty ? draft.day : DayWords.day(dayTyped, today: today)
    }

    private func pickDay(_ id: String) {
        guard id != NewPromisePicks.moreDays else {
            go(nil)
            openDayPage()
            return
        }
        draft.day = id
        go(.time)
    }

    /// With nothing typed, the card's time comes first and Return keeps it, as Day keeps the card's day.
    private var timePicks: [TimeWords.Pick] {
        let picks = TimeWords.times(timeTyped)
        guard timeTyped.trimmingCharacters(in: .whitespaces).isEmpty, let time = draft.time, !picks.contains(.at(time))
        else { return picks }
        return [.at(time)] + picks
    }
    private var litTime: TimeWords.Pick? {
        if timeTyped.trimmingCharacters(in: .whitespaces).isEmpty, let time = draft.time { return .at(time) }
        return TimeWords.lit(timePicks, day: draft.day, today: today, now: NewPromisePicks.now())
    }

    /// What Return takes, beside the field: the part of the day already picked stays while nothing is typed.
    private var typedAnswer: String? {
        if timeTyped.trimmingCharacters(in: .whitespaces).isEmpty, let part = draft.partOfDay { return part.title }
        return litTime.map(NewPromisePicks.words)
    }

    /// No time, or a time; nothing lit (every time it can mean has passed today) is no time.
    private func setTime(_ pick: TimeWords.Pick?) {
        if case .at(let time) = pick { draft.time = time } else { draft.time = nil }
    }

    private func pickTime(_ id: String) {
        go(nil)
        if id == NewPromisePicks.pickATime {
            openTimePage(.time)
        } else {
            let pick = timePicks.first { NewPromisePicks.id($0) == id }
            setTime(pick)
            // "No time" was tapped: the part of the day goes too.
            if pick == .noTime { draft.partOfDay = nil }
        }
    }

    @ViewBuilder private var picks: some View {
        switch step {
        case .day:
            QuickPicks(
                picks: NewPromisePicks.days(today: today, plans: allPlans, people: people), lit: litDay,
                onPick: pickDay
            )
            .keepsKeyboard(throughDrags: true)
        case .time:
            QuickPicks(picks: NewPromisePicks.times(timePicks), lit: litTime.map(NewPromisePicks.id), onPick: pickTime)
                .keepsKeyboard(throughDrags: true)
        case nil:
            EmptyView()
        }
    }

    /// The Day page (specs/013-edit-in-place, "Moving the day", 2026-12-16), slid in over the card.
    private var dayPage: some View {
        DayPage(
            day: fields.day, today: today, plans: plans, back: backWords,
            saveLine: saveLine, isNew: promise == nil, cost: cost(of:), warning: dayWarning(for:)
        ) {
            withAnimation(NudgeMotion.page(reduceMotion: reduceMotion)) { pickingDay = false }
        }
    }

    /// What Back says on a page over the card.
    private var backWords: String { hasWords ? draft.text : "New promise" }

    /// Its day and time of day: a new promise's default reminder follows them.
    private struct When: Hashable {
        let day: String
        let time: String?
        let partOfDay: DayPart?
    }
    private var when: When { .init(day: draft.day, time: draft.time, partOfDay: draft.partOfDay) }

    /// Its reminder: Today's copy while it's on Today (read again after every save, so never older);
    /// past Today's 7 days, the last save's answer, else the card's own copy.
    private var savedReminder: ReminderItem? {
        PromiseRemindMe.shown(
            onToday: onToday, saved: promise.flatMap { store.promiseReminders[$0.id] },
            opened: edits?.repeating ?? promise)
    }
    /// That reminder as the card shows it: as it'll be once what the card holds is saved.
    private var reminder: ReminderItem? {
        let saved = edits?.saved ?? original
        return savedReminder.map {
            current?.repeats == nil
                ? TimeOfDay.expected($0, from: saved, to: draft, now: .now)
                : draft.remind.shown(on: $0, from: saved, to: draft)
        }
    }
    /// The pings the line under Time of day says.
    private static func reminds(_ reminder: ReminderItem) -> [ReminderItem.Ping] {
        reminder.on ? PromiseRemindMe.toCome(reminder) : []
    }

    /// A date not made yet with a time its repeat can't hold: said while the card is open, as it can't be saved.
    private var tooEarly: String? {
        notMade && draft.remindsTooEarly(from: edits?.saved ?? original)
            ? InPlaceEdits.why("pings_out_of_reach") : nil
    }

    /// Its switch, with `toCome` once a ping was changed, added or taken off.
    private func holdRemindMe(on: Bool, toCome: [ReminderItem.Ping]? = nil) {
        guard let savedReminder else { return }
        let before = edits?.saved ?? original
        if let toCome {
            draft.remind = RemindChange(savedReminder, on: on, toCome: toCome, from: before, to: draft)
        } else {
            draft.remind.turn(on: on, savedReminder, from: before, to: draft)
        }
    }

    /// What a new promise sends for its reminder, and its switch as shown.
    private var newReminder: NewReminder {
        .from(on: newOn, picked: newPicked)
    }
    private var newShownOn: Bool {
        NewReminder.shownOn(on: newOn, picked: newPicked, defaults: defaultPings, repeats: newRepeat != nil)
    }
    private var newOn: Bool { newRemindOn ?? (draft.remindsByDefault || newPings != nil) }

    /// The pings a new promise's line says. Of one that repeats, with today's gone by, the ones its later dates have.
    private var newReminds: [ReminderItem.Ping] {
        guard newShownOn else { return [] }
        return newToCome.isEmpty ? TimeOfDay.usual(draft) : newToCome
    }

    /// A new promise's pings as its reminder's page shows them: picked by hand (with the default ones when they join), or the
    /// server's default.
    private var newToCome: [ReminderItem.Ping] { newPicked ?? defaultPings ?? [] }
    private var newPicked: [ReminderItem.Ping]? {
        newPings.map { newDefaultsJoin ? NewReminder.joined($0, defaults: defaultPings) : $0 }
    }

    /// Slides a page of the Time of day row in over the card, or back out with nil. The sheet keeps its height.
    private func openTimePage(_ page: TimeOfDayPage?) {
        SheetKeyboard.putAway()
        if page == .reminder { changedReminder = true }
        withAnimation(NudgeMotion.page(reduceMotion: reduceMotion)) { timePage = page }
    }
    private func openPingPage(_ pick: PromiseRemindMe.Pick) { openTimePage(.ping(pick)) }

    /// "Change" on the line under Time of day: the reminder's switch and its times.
    private var reminderPage: some View {
        NudgeSheet(title: "Reminder", back: SheetBack(backWords) { openTimePage(nil) }) {
            FieldGroup {
                if promise == nil {
                    RemindMeRow(
                        isOn: Binding {
                            newShownOn
                        } set: { on in
                            // Every default time has passed: a time is picked first, as on a made promise. A repeat's
                            // later dates have theirs.
                            if on, newToCome.isEmpty, newRepeat == nil { return openPingPage(.init(turnsOn: true)) }
                            newRemindOn = on
                        },
                        pings: newToCome.map { ReminderWords.onPromise($0, day: draft.day, today: today) },
                        notificationsOff: push?.allowed == false,
                        changePing: { index in
                            if newToCome.indices.contains(index) { openPingPage(.init(ping: newToCome[index])) }
                        },
                        addPing: { openPingPage(.init()) }, turnOn: { push?.openSettings() }
                    )
                    // After a Promise it with no answer, a resend can't change what the first try made: it stays as sent.
                    .disabled(sent != nil)
                } else if let promise = current, let reminder {
                    PromiseRemindMe(
                        reminder: reminder, promise: promise, store: store, pick: openPingPage,
                        day: promise.repeats == nil ? promise.day : draft.day,
                        hold: promise.repeats == nil
                            ? nil : { holdRemindMe(on: $0) })
                }
            }
        } footer: {
            NudgeButton("Done") { openTimePage(nil) }
        }
    }

    /// A ping of its reminder, changed, added or taken off (one of two or more). On a new promise it's kept for Promise it;
    /// on a made one Done saves the pings at once, and switched on with none still to come, the time picked comes
    /// first, then the switch.
    @ViewBuilder private func pingPage(_ pick: PromiseRemindMe.Pick) -> some View {
        let made = promise == nil ? nil : current
        let toCome = made == nil ? newToCome : reminder.map(PromiseRemindMe.toCome) ?? []
        let shut = { openTimePage(.reminder) }
        ReminderPingPage(
            start: pick.ping ?? .init(day: draft.day, time: "09:00"), today: today, plans: plans,
            days: notMade ? { [day = draft.day] in RemindChange.days(for: day, at: $0) } : nil,
            back: "Reminder", off: pick.ping != nil && toCome.count > 1 ? .remove : nil,
            done: { picked in
                shut()
                let pings = PromiseRemindMe.pings(toCome, replacing: pick.ping, with: picked)
                guard pings != toCome else { return }
                guard let promise = made else {
                    newPings = pings
                    newDefaultsJoin = false
                    if pick.turnsOn { newRemindOn = true }
                    return
                }
                guard let reminder else { return }
                // Changed by hand: "Keep the old time" would undo this too.
                movedFrom = nil
                if promise.repeats != nil { return holdRemindMe(on: pick.turnsOn || reminder.on, toCome: pings) }
                Task {
                    guard let saved = await store.changePings(reminder, to: pings, of: promise.id) else { return }
                    if pick.turnsOn { await store.switchReminder(saved, on: true, of: promise.id) }
                }
            }, close: shut)
    }

    /// Slides the Day page in, growing the sheet to full height in the same motion, so it never opens squeezed into
    /// the short sheet and then jumps (what made it abrupt before, 2026-12-16).
    private func openDayPage() {
        withAnimation(NudgeMotion.page(reduceMotion: reduceMotion)) {
            expanded?.wrappedValue = true
            pickingDay = true
        }
    }

    /// What moving this promise to `picked` costs; nil for a new promise, which has nothing to lose.
    private func cost(of picked: String) -> MoveCost? {
        saved.flatMap { MoveCost.of($0, picked: picked, today: today) }
    }

    /// This promise as the server has it, for what a move costs; nil for a new promise.
    private var saved: MoveCost.Promise? {
        guard let promise else { return nil }
        // The day the server has: a move still in edit in place's half second hasn't cost anything yet, so picking the
        // day it had again costs nothing either.
        let day = edits?.saved.day ?? draft.day
        return MoveCost.Promise(
            day: day,
            firstDay: promise.firstDay ?? day,
            // Coming up's and Today's copies (read again after each save) and the one the sheet opened with.
            bonusOnOffer: MoveCost.bonusOnOffer(
                saved: day, readings: [onComingUp, current, promise].compactMap { $0 }),
            bonusStars: bonusStars)
    }

    /// This promise in Coming up's answer, when it's after today.
    private var onComingUp: PromiseItem? {
        guard let promise else { return nil }
        return comingUp.values.lazy.flatMap { $0 }.first { $0.id == promise.id }
    }

    /// The bonus's stars, from Coming up's answer, with one person on it: the server's number is per friend, so with
    /// several the line leaves it out rather than add them up.
    private var bonusStars: Int? {
        guard friends.count <= 1 else { return nil }
        let stars = onComingUp?.bonusStars
        return stars.flatMap { $0 > 0 ? $0 : nil }
    }

    /// What's already on each day: this week's from Today (there even when Coming up can't be read), the rest from
    /// Coming up; this promise left out.
    private var allPlans: [String: [PromiseItem]] {
        var plans = comingUp
        for day in store.sheetBoard?.days ?? [] { plans[day.date] = day.open.compactMap(\.promise) }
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

    /// "Add Sam & Leo to it?", for the friends on this card not on it yet; nil when there's nobody to add.
    private func addTitle(to match: PromiseItem) -> String? {
        // Only as many as fit: at most 5 on a promise.
        let new = friends.filter { friend in !match.friends.contains { $0.id == friend.id } }
            .prefix(max(0, FriendPicker.most - match.friends.count))
        guard !new.isEmpty else { return nil }
        return "Add \(PromiseItem.joined(new.map { plainName($0.shortName) })) to it?"
    }

    private func people(_ friends: [PromiseItem.Friend]) -> [Bubble.Person] {
        friends.map {
            Bubble.Person(name: $0.shortName, shortName: $0.shortName, photo: photos.photo(for: $0.contactId))
        }
    }

    /// Promise it: a kind you already promised them asks first (specs/008-stars-streak). Not under "You already have
    /// 'Go for a run' on Tue", which says it, nor on a resend, which may find the promise the first try made.
    private func promiseIt() {
        if match == nil, sent == nil,
            let asked = store.alreadyPromised(
                draft.countsAs, with: draft.friendIds, on: draft.day, repeats: newRepeat?.pick?.sent(from: draft.day))
        {
            ask(asked)
        } else {
            Task { await make() }
        }
    }

    private func ask(_ asked: AlreadyPromised?) {
        withAnimation(NudgeMotion.page(reduceMotion: reduceMotion)) { already = asked }
    }

    /// Makes the new promise. Once made the card closes and Today reads again. If it can't be made the card stays as
    /// you left it, with "Couldn't save · Try again".
    private func make() async {
        problem = nil
        let repeats = newRepeat?.pick?.sent(from: draft.day)
        saving = true
        // shortcut: one that repeats, or is made from a reminder, needs a connection: a repeat's dates are the server's,
        // and the reminder is deleted only once its promise is saved.
        if repeats == nil, sent == nil, case .new(_, _, _, nil) = mode {
            let refused = await store.make(
                PromiseItem(id: newId, draft.trimmed, friends: friends), reminder: newReminder)
            saving = false
            if let refused {
                problem = InPlaceEdits.why(refused)
                return await store.load()
            }
            close()
            await store.load()
            if let afterSave = store.afterSave { Task { await afterSave() } }
            return store.askToNotify()
        }
        let first = sent
        if let sent, sent != draft { actionId = UUID().uuidString }
        if sent == nil {
            sent = draft
            // The row as sent: a resend can't change it, so it stops following the time.
            newRemindOn = newOn
            newPings = newPicked
            newDefaultsJoin = false
        }
        let made = await Saving.send("Make", pause: .milliseconds(700), clock: ContinuousClock()) {
            [api = store.api, newId, draft, reminder = newReminder] in
            if let repeats {
                return await RegularCalls.makeNew(
                    api, actionId: newId, draft, first: first, repeats: repeats, reminder: reminder)
            }
            return await PromiseCalls.make(api, id: newId, draft, reminder: reminder)
        }
        let answer: Saving.Answer<String?>
        if case .saved(false) = made, let first = sent, first != draft {
            // An earlier try had made it with what it sent then: change it to what the card says now.
            answer = await change(newId, since: first, actionId: actionId)
        } else {
            answer = made.map { _ -> String? in nil }
        }
        saving = false
        switch answer {
        case .saved, .refused(Saving.unreadable):
            // An answer that couldn't be read may well have saved: Today and Coming up, read again, show which.
            sent = nil
            close()
            await store.load()
            // A made promise shows in Coming up too.
            if let afterSave = store.afterSave { Task { await afterSave() } }
            // Only once the promise is surely made; an unreadable answer may not have made it.
            guard case .saved = answer else { return }
            store.askToNotify()
            // The reminder it was made from is deleted.
            if case .new(_, _, _, let reminder?) = mode { await store.reminderBecamePromise(reminder) }
        case .refused(let reason):
            // This try made nothing, so its rows can change again. An earlier unanswered one still may have: keep what it
            // sent.
            sent = first
            problem = InPlaceEdits.why(reason)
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
}

/// "↻ Catches you up with Sam" under a nudge's title: doing it would start their next due day (spec F5). A promise's
/// sheet says nothing about it.
struct RenewsRhythmLine: View {
    let names: [String]

    var body: some View {
        Label("Catches you up with \(PromiseItem.joined(names))", systemImage: "arrow.triangle.2.circlepath")
            .font(NudgeFont.rowStatus).foregroundStyle(NudgeColor.blueText)
    }
}

extension Saving.Answer {
    /// The same answer with its value changed.
    func map<Other: Sendable>(_ change: (Value) -> Other) -> Saving.Answer<Other> {
        switch self {
        case .saved(let value): .saved(change(value))
        case .refused(let reason): .refused(reason)
        case .failed(let neverLeft): .failed(neverLeft: neverLeft)
        }
    }
}

extension View {
    /// Says when the keyboard comes up (true) and goes (false): a sheet's words wait for it to go before they're saved.
    func onKeyboard(_ up: @escaping (Bool) -> Void) -> some View {
        onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in up(true) }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                up(false)
            }
    }
}

/// A new promise's title walks the keyboard with Return (spec 014); every other sheet's Return puts it away.
private struct WalkedByReturn: ViewModifier {
    let on: Bool
    let typing: Binding<Bool>
    let findsNames: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        if on {
            content.sheetTitleReturn(.next, typing: typing, findsNames: findsNames, action: action)
        } else {
            content
        }
    }
}
