import NudgeUI
import SwiftUI

/// A picker over the reminder card.
enum ReminderPage: Equatable {
    /// The time chip: every ping.
    case times
    case happens
    case who
}

/// A ping being added or changed in the picker tray (design A, frame A4).
struct PingEdit: Equatable {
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
}

/// The reminder card made by hand (spec F11a; board "Exploring · quick reminders", Tim 2026-12-21), from ＋ Reminder or
/// a friend's menu: the words as the card's big title, as a promise card has them (Tim, 2026-12-22), the time and who
/// chips, "+ Details" and "+ When it happens", then Save reminder. A blank card opens as a new promise does, straight to
/// full height, then the keyboard in the title; Return saves once the title has words. It opens on the day ＋ Promise
/// would and shows the server's default ping before saving; changing WHEN IT HAPPENS asks for the default again until a
/// ping is picked by hand. Each chip's picker slides in over the card, as on the promise card. Saved, the card closes
/// and the pill says so; if it can't be saved it stays as you left it, with the reason. Opened on a reminder in the
/// tray, the same card changes it: Save reminder sends only what you changed.
struct ReminderSheet: View {
    let store: TodayStore
    let photos: ContactPhotos
    let friends: FriendsStore
    let close: () -> Void
    /// The server's today, and the day the card starts on.
    private let today: String
    private let startDay: String
    /// The reminder this card changes; nil for a new one.
    private let editing: ReminderItem?
    @State private var draft: ReminderDraft
    /// The server's default pings, shown until a ping is picked by hand; nil until read (or when it can't be).
    @State private var defaults: [ReminderItem.Ping]?
    /// Reading the default: the time chip waits for it, so a time added now can't drop the one the card shows.
    @State private var reading: Bool
    @State private var page: ReminderPage?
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
    ///   - friendId: who it's for (a friend's menu); nil for Just me.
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
        startDay = day.flatMap { $0 > today ? $0 : nil } ?? today
        editing = nil
        opened = ReminderDraft(what: what, details: details, friendId: friendId, fromBubbleId: fromBubbleId)
        _draft = State(initialValue: opened)
        _reading = State(initialValue: true)
        _showsDetails = State(initialValue: !details.isEmpty)
    }

    /// The card on a reminder already made, as it is: its pings stay as they are until you change one. From the tray,
    /// with the words typed there (More), or on the picker for what was tapped (Tim, 2026-12-21).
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
        startDay = reminder.day.flatMap { $0 > today ? $0 : nil } ?? today
        editing = reminder
        opened = ReminderDraft(
            what: reminder.what, details: reminder.details, friendId: reminder.friendId,
            happensOn: reminder.happensOn, pings: reminder.pings)
        var typed = opened
        if let what { typed.what = what }
        _draft = State(initialValue: typed)
        _page = State(initialValue: page)
        _reading = State(initialValue: false)
        _showsDetails = State(initialValue: !reminder.details.isEmpty)
    }

    /// The pings as the card shows them: picked by hand, or the server's default.
    private var pings: [ReminderItem.Ping] { draft.pings ?? defaults ?? [] }

    var body: some View {
        ZStack {
            switch page {
            case .times: timesPage.transition(.sheetPage(reduceMotion: reduceMotion))
            case .happens: happensPage.transition(.sheetPage(reduceMotion: reduceMotion))
            case .who: whoPage.transition(.sheetPage(reduceMotion: reduceMotion))
            case nil: card.transition(.sheetPageUnder(reduceMotion: reduceMotion))
            }
        }
        // The server's default for the card's day, or a week before WHEN IT HAPPENS, until a ping is picked by hand.
        .task(id: draft.happensOn) {
            guard draft.pings == nil else { return }
            defaults = nil
            reading = true
            let read = await ReminderCalls.defaultPings(store.api, day: startDay, happensOn: draft.happensOn)
            guard !Task.isCancelled else { return }
            defaults = read
            reading = false
        }
        .task { if friends.all.isEmpty { await friends.load() } }
        // Opened on a picker: full height, as `open` makes it.
        .onAppear { if page != nil { expanded?.wrappedValue = true } }
        // ＋ Reminder opens ready to type (Tim, 2026-12-21), with the new promise's motion (Tim, 2026-12-22).
        // Not if a picker opened meanwhile, or Details has the keyboard (from /code-review).
        .opensReadyToType(editing == nil && opened.what.isEmpty, typing: $whatTyping) {
            page == nil && !detailsTyping
        }
    }

    private var card: some View {
        let who = self.who
        return NudgeSheet(
            eyebrow: editing == nil ? who.eyebrow : eyebrow, editableTitle: $draft.what,
            titlePrompt: reminderWhatPrompt, titleLimit: .reminder
        ) {
            ReminderFields(
                details: $draft.details, time: time, happens: draft.happensOn.map(ReminderWords.happens), who: who,
                showsDetails: showsDetails, detailsTyping: $detailsTyping,
                changeTime: { if !reading { open(.times) } }, changeHappens: { open(.happens) },
                changeWho: { open(.who) },
                addDetails: {
                    showsDetails = true
                    detailsTyping = true
                })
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
        .nudgeSheetStaysOpen(saving || draft != opened)
    }

    /// On a new card, before the default is read, the server picks it, so a quick Return still saves. A reminder already
    /// made waits for it: a day given to a No day yet reminder needs the default the card shows (from /code-review).
    private var canSave: Bool { draft.canSave && !saving && !(reading && editing != nil) }

    /// Return in the title saves, once it has words (Tim, 2026-12-21); before, it does nothing and the keyboard stays.
    private func returned() {
        if canSave { Task { await save() } }
    }

    /// The time chip's words. Before the default is read, the card's day alone, so the chip has its width from the start.
    private var time: String {
        if draft.pings == nil, defaults == nil {
            return startDay == today ? "Today" : ReminderWords.happens(startDay)
        }
        return ReminderWords.chip(pings, today: today)
    }

    private var who: ReminderFor {
        guard let id = draft.friendId else { return .justMe }
        let friend = friends.all.first { $0.id == id }
        return .friend(
            Bubble.Person(
                name: friend?.fullName ?? "", shortName: friend?.name, photo: photos.photo(for: friend?.contactId)))
    }

    /// A reminder already made: "Reminder · Sam", or "Reminder · Just me".
    private var eyebrow: String {
        let friend = friends.all.first { $0.id == draft.friendId }
        return "Reminder · \(draft.friendId == nil ? "Just me" : friend.map { plainName($0.name) } ?? "")"
    }

    private var back: String {
        let words = draft.what.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? "New reminder" : words
    }

    private var timesPage: some View {
        ReminderTimesPage(
            start: pings, startDay: startDay, today: today, back: back, canBeNoDay: draft.happensOn == nil,
            done: { picked in
                draft.pings = picked
                shut()
            }, close: shut)
    }

    private var happensPage: some View {
        ReminderHappensPage(
            start: draft.happensOn ?? pings.last?.day ?? startDay, today: today, plans: [:], back: back,
            removable: draft.happensOn != nil,
            done: { day in
                draft.happensOn = day
                // A day needs a ping: from No day yet, the server's default comes back.
                if day != nil, draft.pings == [] { draft.pings = nil }
                shut()
            }, close: shut)
    }

    private var whoPage: some View {
        let chosen = friends.all.filter { $0.id == draft.friendId }.map {
            PromiseItem.Friend(id: $0.id, shortName: $0.name, contactId: $0.contactId, state: "open")
        }
        return FriendPicker(
            friends: friends, photos: photos, chosen: chosen, locked: [], title: "Who is it for?", most: 1,
            nobody: "Just me"
        ) { picked in
            draft.friendId = picked.first?.id
            shut()
        } cancel: {
            shut()
        }
    }

    static func ping(_ edit: PingEdit, day: String) -> ReminderItem.Ping {
        ReminderItem.Ping(
            day: ReminderCardPings.pingDay(edit.howEarly, day: day, picked: edit.picked), time: edit.time)
    }

    /// Slides a page in, growing the sheet to full height in the same motion, as the promise card's Day page does.
    private func open(_ next: ReminderPage) {
        // Back from the picker, the title doesn't take the keyboard again.
        whatTyping = false
        withAnimation(NudgeMotion.page(reduceMotion: reduceMotion)) {
            expanded?.wrappedValue = true
            page = next
        }
    }

    private func shut() {
        withAnimation(NudgeMotion.page(reduceMotion: reduceMotion)) { page = nil }
    }

    /// Makes the reminder, or changes the one it's on. With the default not yet read, the server picks it.
    private func save() async {
        // Return pressed twice: one save.
        guard !saving else { return }
        if let editing {
            await change(editing)
            return
        }
        saving = true
        problem = nil
        var fields = draft
        // The default, if read. On a later day not read yet, 9 AM that day: left out, the server would pick today.
        if fields.pings == nil {
            fields.pings = defaults ?? (startDay > today ? [.init(day: startDay, time: "09:00")] : nil)
        }
        // A new id only when you changed the card: a retry with the default filled in since is still the same reminder.
        if let sentDraft, sentDraft != draft { actionId = UUID().uuidString }
        sentDraft = draft
        // Remind me instead: the nudge's own changes go first, so none lands on it after it's Skipped.
        if let nudge = draft.fromBubbleId { await store.inPlace[nudge]?.settle() }
        let made = await Saving.send("Make reminder", pause: .milliseconds(700), clock: ContinuousClock()) {
            [api = store.api, actionId, fields] in
            await ReminderCalls.make(api, actionId: actionId, fields)
        }
        saving = false
        switch made {
        case .saved(let reminder):
            // Held before the card closes: a closed sheet's environment may read nil.
            let push = push
            close()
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

    /// Sends what you changed (nothing changed, it just closes). Changing it again sends the same again: no id needed.
    private func change(_ reminder: ReminderItem) async {
        guard draft != opened else { return close() }
        saving = true
        problem = nil
        var fields = draft
        // A day given to a No day yet reminder: the default the card shows is what's sent.
        if fields.pings == nil { fields.pings = defaults }
        let changed = await Saving.send("Change reminder", pause: .milliseconds(700), clock: ContinuousClock()) {
            [api = store.api, fields] in
            await ReminderCalls.change(api, reminder, to: fields)
        }
        saving = false
        switch changed {
        case .saved(let reminder):
            let push = push
            close()
            await store.reminderSaved(reminder, title: "Reminder changed")
            if !reminder.pings.isEmpty { await push?.askAfterSave() }
        case .refused(Saving.unreadable):
            close()
            await store.load()
        case .refused("not_found") where draft.friendId == reminder.friendId:
            // Not the friend, so the reminder itself: deleted meanwhile, on another phone or with its friend.
            close()
            store.show(.note("Couldn't save that", detail: "That reminder was deleted."))
            await store.load()
        case .refused(let reason):
            problem = ReminderCalls.why(reason)
        case .failed:
            problem = "Couldn't save · Try again"
        }
    }
}
