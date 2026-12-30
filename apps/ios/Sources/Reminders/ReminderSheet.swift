import NudgeUI
import SwiftUI

/// A page over the reminder card.
enum ReminderPage: Equatable {
    /// The day it's for.
    case day
}

/// A ping being added or changed in the picker tray (design A, frame A4).
struct PingEdit: Equatable {
    /// ✓ on one whose time has gone.
    static let passed = "That time has passed. Pick a later one."
    /// Its place in the card's pings to come; a new one is added at the end while the tray is open.
    let index: Int
    /// The ping before the tray opened; nil for a new one.
    let was: ReminderItem.Ping?
    var howEarly: ReminderPingChoices.HowEarly
    /// The day Pick a day shows.
    var picked: String
    var time: String

    /// How early changed, with the day it lands on. One change, so the tray's binding is written once: written twice,
    /// the second would start from the ping as the tray was drawn and undo the first.
    mutating func choose(_ choice: ReminderPingChoices.HowEarly, day: String) {
        howEarly = choice
        if choice != .pickADay { picked = ReminderCardPings.pingDay(choice, day: day, picked: day) }
    }

    /// The ping as picked so far, for a reminder on `day`.
    func ping(day: String) -> ReminderItem.Ping {
        ReminderItem.Ping(day: ReminderCardPings.pingDay(howEarly, day: day, picked: picked), time: time)
    }
}

/// The reminder card made by hand (spec F11a; design A, board "Exploring · when a reminder pings", Tim 2026-12-22),
/// from ＋ Reminder or a friend's menu: the words as the card's big title, the friend they name and "+ Details", then the day and
/// each ping as a sentence counted from it, then Save reminder. A blank card opens as a new promise does, straight to
/// full height, then the keyboard in the title; Return saves once the title has words. It opens on the day ＋ Promise
/// would, with no ping: a reminder pings only when it has a time (Tim, 2026-12-22). Tapping a ping, or "+ Another
/// ping", opens the picker tray in the keyboard's place: how early, the time wheel, Remove this ping. Changing the day
/// moves the pings with it. The card's day is saved as WHEN IT HAPPENS. Saved, the card closes and the pill says so; if
/// it can't be saved it stays as you left it, with the reason. Opened on a reminder in the tray, the same card changes
/// it: Save reminder sends only what you changed. Nobody is picked: a friend's name in the words brings their face
/// (`ReminderFace`), and × takes it off (Tim, 2026-12-22).
struct ReminderSheet: View {
    let store: TodayStore
    let photos: ContactPhotos
    let friends: FriendsStore
    let close: () -> Void
    /// The server's today.
    private let today: String
    /// The reminder this card changes; nil for a new one.
    private let editing: ReminderItem?
    @State private var draft: ReminderDraft
    /// Whose face is on it; `draft.friendId` is what Save sends.
    @State private var face: ReminderFace
    @State private var plan: ReminderCardPlan
    @State private var repeating: ReminderCardRepeat
    /// The sheet was short before Repeats' tray opened.
    @State private var wasShort = false
    @State private var page: ReminderPage?
    @State private var pingEdit: PingEdit?
    /// ✓ on a ping whose time has passed.
    @State private var pingProblem: String?
    @State private var showsDetails: Bool
    /// The title has the keyboard (`sheetTitleReturn`).
    @State private var whatTyping = false
    @FocusState private var detailsTyping: Bool
    @State private var saving = false
    @State private var problem: String?
    /// A resend keeps the same id, so a retry never makes a second reminder; it changes once what's sent changes.
    @State private var actionId = UUID().uuidString
    @State private var sentDraft: ReminderDraft?
    /// The card as it opened: changed, a swipe down asks before losing the words.
    private let opened: ReminderDraft
    @Environment(\.nudgeSheetExpanded) private var expanded
    /// iOS asks to send notifications right after the first save that will ping (decision 7).
    @Environment(PushNotifications.self) private var push: PushNotifications?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - friendId: who it's about (a friend's menu); nil leaves it to the words.
    ///   - day: the day ＋ Promise would start on; nil for today.
    ///   - what, details, fromBubbleId: Remind me instead's words, and the nudge that saving it answers.
    init(
        friendId: String?, day: String?, what: String = "", details: String = "", fromBubbleId: String? = nil,
        store: TodayStore, photos: ContactPhotos, friends: FriendsStore, close: @escaping () -> Void
    ) {
        self.store = store
        self.photos = photos
        self.friends = friends
        self.close = close
        let today = store.board?.days.first?.date ?? NudgeDay.of(.now)
        self.today = today
        editing = nil
        let start = day.flatMap { $0 > today ? $0 : nil } ?? today
        opened = ReminderDraft(
            what: what, details: details, friendId: friendId, happensOn: start, pings: [], fromBubbleId: fromBubbleId)
        _draft = State(initialValue: opened)
        _face = State(initialValue: ReminderFace(friendId: friendId))
        _plan = State(initialValue: ReminderCardPlan(day: start, pings: []))
        _repeating = State(initialValue: ReminderCardRepeat())
        _showsDetails = State(initialValue: !details.isEmpty)
    }

    /// The card on a reminder already made, as it is. Its day is the one it has (WHEN IT HAPPENS, or its last ping's),
    /// saved as WHEN IT HAPPENS from now on.
    init(
        editing reminder: ReminderItem, what: String? = nil, page: ReminderPage? = nil, store: TodayStore,
        photos: ContactPhotos, friends: FriendsStore, close: @escaping () -> Void
    ) {
        self.store = store
        self.photos = photos
        self.friends = friends
        self.close = close
        let today = store.board?.days.first?.date ?? NudgeDay.of(.now)
        self.today = today
        let reminder = reminder.forEditing
        editing = reminder
        opened = ReminderDraft(
            what: reminder.what, details: reminder.details, friendId: reminder.friendId,
            happensOn: reminder.happensOn, pings: reminder.pings)
        var typed = opened
        if let what { typed.what = what }
        _draft = State(initialValue: typed)
        _face = State(initialValue: ReminderFace(friendId: reminder.friendId, savedWords: reminder.what))
        _plan = State(
            initialValue: ReminderCardPlan(
                day: reminder.day, pings: reminder.pings, repeats: reminder.regularId != nil))
        _repeating = State(
            initialValue: ReminderCardRepeat(
                saved: reminder.repeats, history: reminder.regularId.flatMap { store.repeats[$0]?.history }))
        _page = State(initialValue: page)
        _showsDetails = State(initialValue: !reminder.details.isEmpty)
    }

    /// The day it's for; nil for No day yet.
    private var day: String? { plan.day }

    var body: some View {
        ZStack {
            switch page {
            case .day: dayPage.transition(.sheetPage(reduceMotion: reduceMotion))
            case nil: card.transition(.sheetPageUnder(reduceMotion: reduceMotion))
            }
        }
        .overlay(alignment: .bottom) {
            if let pingEdit, let day, page == nil {
                ReminderPingTray(
                    edit: Binding {
                        pingEdit
                    } set: {
                        self.pingEdit = $0
                    }, day: day, today: today, repeats: plan.repeats,
                    problem: pingProblem, cancel: cancelPing, keep: keepPing, remove: removePing
                )
                .ignoresSafeArea(edges: .bottom)
                .transition(.move(edge: .bottom))
            }
        }
        // Under Repeats' tray the card only shows what's picked.
        .allowsHitTesting(repeating.tray == nil).accessibilityHidden(repeating.tray != nil)
        .overlay(alignment: .bottom) {
            if let tray = repeating.tray {
                RepeatTray(
                    edit: Binding {
                        repeating.tray ?? tray
                    } set: {
                        if repeating.tray != nil { repeating.tray = $0 }
                    }, api: store.api, cancel: { showRepeats(nil) }, keep: keepRepeats
                )
                .ignoresSafeArea(edges: .bottom)
                .transition(.move(edge: .bottom))
            }
        }
        // Dragged down with the tray open: back up, or it would cover the card.
        .onChange(of: repeating.tray != nil && expanded?.wrappedValue == false) { _, short in
            if short { expanded?.wrappedValue = true }
        }
        // The day changed what it repeats on: the row in the server's words.
        .task(id: repeating.picked?.asked?.sent(from: day ?? today)) {
            guard let read = await repeating.picked?.read(store.api), !Task.isCancelled else { return }
            repeating.answered(read)
            syncDraft()
        }
        .nudgeSheet(isPresented: $repeating.stopping) {
            if let editing {
                StopRepeatingReminderSheet(reminder: editing, today: today) {
                    close()
                    Task { await store.stopRepeating(editing) }
                } keep: {
                    repeating.stopping = false
                }
            }
        }
        .task {
            if friends.all.isEmpty { await friends.load() }
            readFriend()
        }
        // The day page fades the days of what it repeats on.
        .task { if editing?.regularId != nil { await store.readRepeats() } }
        .onChange(of: draft.what) { face.typed(draft.what, friends: friends.all) }
        // Once typing pauses, so "Samantha" doesn't show Sam on the way.
        .task(id: draft.what) {
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { readFriend() }
        }
        // Opened on a page: full height, as `open` makes it.
        .onAppear { if page != nil { expanded?.wrappedValue = true } }
        // ＋ Reminder opens ready to type (Tim, 2026-12-21), with the new promise's motion (Tim, 2026-12-22).
        // Not if a page or the ping tray opened meanwhile, or Details has the keyboard (from /code-review).
        .opensReadyToType(editing == nil && opened.what.isEmpty, typing: $whatTyping) {
            page == nil && pingEdit == nil && repeating.tray == nil && !detailsTyping
        }
    }

    private var card: some View {
        NudgeSheet(
            eyebrow: editing == nil ? "New reminder" : "Reminder", editableTitle: $draft.what,
            titlePrompt: reminderWhatPrompt, titleLimit: .reminder
        ) {
            ReminderFields(
                details: $draft.details,
                day: day.map { ReminderCardPings.dayRow($0, today: today, done: editing?.done ?? false) },
                pings: plan.toCome(with: pingEdit).map { ReminderCardPings.line($0, day: day ?? today, today: today) },
                lit: pingEdit?.index, who: who, showsDetails: showsDetails,
                // Remind me instead answers one nudge, so it comes once.
                repeats: draft.fromBubbleId == nil ? repeating.line : nil, detailsTyping: $detailsTyping,
                changeDay: editing?.isNotMade == true ? nil : { open(.day) }, changePing: { openTray(plan.edit($0)) },
                addPing: { openTray(plan.edit(nil)) }, removeWho: removeFriend,
                addDetails: {
                    showsDetails = true
                    detailsTyping = true
                }, changeRepeats: openRepeats)
        } footer: {
            if let problem {
                Text(problem).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
            }
            ReminderCardButtons(place: .sheet, saving: saving, canSave: canSave) {
                Task { await save() }
            } other: {
                close()
            }
        }
        // Return in the title saves, once it has words.
        .sheetTitleReturn(.done, typing: $whatTyping, action: returned)
        // Saving, the card can't be closed: a failure would go unseen, or a late success close another sheet.
        .disabled(saving)
        .nudgeSheetStaysOpen(saving || draft != opened || pingEdit != nil || repeating.tray != nil)
    }

    private var canSave: Bool { draft.canSave && !saving && pingEdit == nil && repeating.tray == nil }

    /// Return in the title saves, once it has words (Tim, 2026-12-21); before, it does nothing and the keyboard stays.
    private func returned() {
        if canSave { Task { await save() } }
    }

    private var who: Bubble.Person? {
        friends.all.first { $0.id == draft.friendId }.map {
            Bubble.Person(name: $0.fullName, shortName: $0.name, photo: photos.photo(for: $0.contactId))
        }
    }

    /// Puts on the card the friend its words name.
    private func readFriend() {
        face.read(draft.what, friends: friends.all)
        guard draft.friendId != face.friendId else { return }
        withAnimation(NudgeMotion.page(reduceMotion: reduceMotion)) { draft.friendId = face.friendId }
    }

    /// × on the face.
    private func removeFriend() {
        face.remove(draft.what, friends: friends.all)
        withAnimation(NudgeMotion.page(reduceMotion: reduceMotion)) { draft.friendId = nil }
    }

    private var back: String {
        let words = draft.what.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? "New reminder" : words
    }

    private var dayPage: some View {
        ReminderDayPage(
            start: day ?? today, today: today,
            // One that repeats always has a day.
            isTaken: store.daysTaken(for: editing) ?? (plan.repeats ? { _ in false } : nil), back: back,
            done: { picked in
                moveDay(to: picked)
                shut()
            }, close: shut)
    }

    /// The day changed: its pings move with it, each as early as before; No day yet has none (spec, "The day and its
    /// pings").
    private func moveDay(to picked: String?) {
        plan.move(to: picked)
        if let picked { repeating.moved(to: picked) }
        syncDraft()
    }

    /// What Save sends: the day as WHEN IT HAPPENS, its pings, and how it repeats.
    private func syncDraft() {
        draft.happensOn = day
        draft.pings = plan.saved
        draft.repeats = repeating.picked?.sent
    }

    private func openRepeats() {
        // Tapped twice while it's read: the second would open it again over what you picked.
        guard !repeating.loading else { return }
        SheetKeyboard.putAway()
        whatTyping = false
        detailsTyping = false
        problem = nil
        let times = Set(plan.saved.map(\.time)).sorted()
        if let picked = repeating.picked { return showRepeats(picked.opened(times: times)) }
        // A repeat can't start on a day gone by.
        let start = max(day ?? today, today)
        guard let id = editing?.regularId, let saved = repeating.saved else {
            return showRepeats(RepeatEdit(nil, day: start, startsOn: start, times: times))
        }
        closeTray()
        repeating.loading = true
        Task {
            defer { repeating.loading = false }
            guard let edit = await store.repeatEdit(of: id, words: saved, day: editing?.day ?? start, times: times)
            else {
                problem = "Couldn't load how it repeats. Try again."
                return
            }
            // Something else opened meanwhile, or Save was tapped.
            if page == nil, pingEdit == nil, !saving { showRepeats(edit) }
        }
    }

    /// Opens Repeats' tray as the sheet grows to full height, or closes it as the sheet goes back to how it was. A ping
    /// being changed is left as it was.
    private func showRepeats(_ edit: RepeatEdit?) {
        if edit != nil { wasShort = expanded?.wrappedValue == false }
        withAnimation(NudgeMotion.page(reduceMotion: reduceMotion)) {
            if edit != nil || wasShort { expanded?.wrappedValue = edit != nil }
            pingEdit = nil
            repeating.tray = edit
        }
    }

    private func keepRepeats() {
        withAnimation(NudgeMotion.page(reduceMotion: reduceMotion)) {
            if wasShort { expanded?.wrappedValue = false }
            repeating.keep()
            plan.setRepeats(repeating.repeats, today: today)
            syncDraft()
        }
    }

    private func openTray(_ edit: PingEdit?) {
        guard let edit else { return }
        whatTyping = false
        detailsTyping = false
        pingProblem = nil
        withAnimation(NudgeMotion.page(reduceMotion: reduceMotion)) { pingEdit = edit }
    }

    private func closeTray() {
        withAnimation(NudgeMotion.page(reduceMotion: reduceMotion)) { pingEdit = nil }
    }

    private func cancelPing() { closeTray() }

    /// ✓: the ping as picked, unless its time has passed.
    private func keepPing() {
        guard let pingEdit else { return }
        guard plan.keep(pingEdit) else {
            pingProblem = PingEdit.passed
            return
        }
        syncDraft()
        closeTray()
    }

    private func removePing() {
        guard let pingEdit else { return }
        plan.remove(pingEdit)
        syncDraft()
        closeTray()
    }

    /// Slides a page in, growing the sheet to full height in the same motion, as the promise card's Day page does.
    private func open(_ next: ReminderPage) {
        // Back from the page, the title doesn't take the keyboard again; a ping being changed is left as it was.
        whatTyping = false
        withAnimation(NudgeMotion.page(reduceMotion: reduceMotion)) {
            expanded?.wrappedValue = true
            pingEdit = nil
            page = next
        }
    }

    private func shut() {
        withAnimation(NudgeMotion.page(reduceMotion: reduceMotion)) { page = nil }
    }

    /// Makes the reminder, or changes the one it's on.
    private func save() async {
        // Return pressed twice: one save.
        guard !saving else { return }
        // Saved before friends were read: without them the words can't bring a face.
        if case .loaded = friends.state {
        } else {
            saving = true
            await friends.load()
            saving = false
        }
        // Saved before typing paused: the last words count too.
        readFriend()
        if let editing {
            await change(editing)
            return
        }
        saving = true
        problem = nil
        let fields = draft
        let again = sending()
        // Remind me instead: the nudge's own changes go first, so none lands on it after it's Skipped.
        if let nudge = draft.fromBubbleId { await store.inPlace[nudge]?.settle() }
        let made =
            if let repeats = fields.repeats {
                await Saving.send("Make reminder", pause: .milliseconds(700), clock: ContinuousClock()) {
                    [api = store.api, actionId] in
                    await RegularCalls.makeReminder(api, actionId: actionId, fields, repeats: repeats, again: again)
                }
            } else {
                await store.makeReminder(fields, actionId: actionId)
            }
        saving = false
        switch made {
        case .saved(let reminder):
            // Held before the card closes: a closed sheet's environment may read nil.
            let push = push
            close()
            let friend = friends.all.first { $0.id == reminder.friendId }
            if let repeats = fields.repeats {
                store.sheet = RepeatAsk(reminder, repeats: repeats, friend: friend).map { .askedEvery($0) }
            } else if fields.fromBubbleId == nil {
                store.askToPromise(reminder, friend: friend)
            }
            await store.reminderSaved(reminder)
            if !reminder.pings.isEmpty { await push?.askAfterSave() }
        case .refused(Saving.unreadable):
            // An answer that couldn't be read may well have saved: Today, read again, shows which.
            close()
            await store.load()
            if let afterSave = store.afterSave { Task { await afterSave() } }
        case .refused(let reason):
            if let plain = draft.withoutItsNudge(after: reason) {
                // The nudge was answered meanwhile: Today reads it gone.
                draft = plain
                await store.load()
            }
            problem = ReminderCalls.why(reason)
        case .failed:
            problem = "Couldn't save · Try again"
        }
    }

    /// Notes what's on its way. A retry is still the same reminder, and one you changed since is a new one, unless it
    /// repeats: an earlier try may have made that repeat, which then changes instead. Answers whether it may have.
    private func sending() -> Bool {
        let again = sentDraft?.repeats != nil && draft.repeats != nil
        if let sentDraft, sentDraft != draft, !again { actionId = UUID().uuidString }
        sentDraft = draft
        return again
    }

    /// Sends what you changed (nothing changed, it just closes). Changing it again sends the same again.
    private func change(_ reminder: ReminderItem) async {
        guard draft != opened else { return close() }
        saving = true
        problem = nil
        let again = sending()
        let changed = await store.sendChange(reminder, to: draft, repeatId: actionId, again: again)
        saving = false
        switch changed {
        case .saved(let reminder):
            let push = push
            close()
            await store.reminderSaved(reminder, changed: true)
            if !reminder.pings.isEmpty { await push?.askAfterSave() }
        case .refused(Saving.unreadable):
            // It may well have saved, so Promise it can't be tried again from the old words.
            store.dropStale(of: reminder.id)
            close()
            await store.load()
        case .refused("not_found") where draft.friendId == reminder.friendId:
            // Not the friend, so the reminder itself: deleted meanwhile, on another phone or with its friend.
            close()
            store.show(.note("Couldn't save that", detail: "That reminder was deleted.", sentence: true))
            await store.load()
        case .refused(let reason):
            problem = ReminderCalls.why(reason)
        case .failed:
            problem = "Couldn't save · Try again"
        }
    }
}
