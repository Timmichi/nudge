import NudgeUI
import SwiftUI

/// The reminder card made by hand (spec F11a; frame `Sheet/new-reminder · for a friend`), from ＋ Reminder or a friend's
/// menu: WHAT, DETAILS, REMIND ME with "+ Add another time", WHEN IT HAPPENS and who it's for, then Save reminder. It
/// opens on the day ＋ Promise would and shows the server's default ping before saving; changing WHEN IT HAPPENS asks
/// for the default again until a ping is picked by hand. Each row's picker slides in over the card, as on the promise
/// card. Saved, the card closes and the pill says so; if it can't be saved it stays as you left it, with the reason.
/// Opened on a reminder in the tray, the same card changes it: Save reminder sends only what you changed.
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
    /// Reading the default: the ping rows wait for it, so a time added now can't drop the one the card shows.
    @State private var reading: Bool
    @State private var page: Page?
    @State private var saving = false
    @State private var problem: String?
    /// A resend keeps the same id, so a retry never makes a second reminder; it changes once what's sent changes.
    @State private var actionId = UUID().uuidString
    @State private var sent: ReminderDraft?
    /// The card as it opened: changed, a swipe down asks before losing the words.
    private let opened: ReminderDraft
    @Environment(\.nudgeSheetExpanded) private var expanded
    /// iOS asks to send notifications right after the first save that will ping (decision 7).
    @Environment(PushNotifications.self) private var push: PushNotifications?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A picker over the card.
    private enum Page: Equatable {
        /// A ping by its place in the pings, or nil for "+ Add another time" (or picking one with No day yet).
        case ping(Int?)
        case happens
        case who
    }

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
    }

    /// The card on a reminder already made, as it is: its pings stay as they are until you change one.
    init(
        editing reminder: ReminderItem, store: TodayStore, photos: ContactPhotos, friends: FriendsStore,
        close: @escaping () -> Void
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
        _draft = State(initialValue: opened)
        _reading = State(initialValue: false)
    }

    /// The pings as the card shows them: picked by hand, or the server's default.
    private var pings: [ReminderItem.Ping] { draft.pings ?? defaults ?? [] }

    var body: some View {
        ZStack {
            switch page {
            case .ping(let index): pingPage(index).transition(.sheetPage(reduceMotion: reduceMotion))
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
    }

    private var card: some View {
        let who = self.who
        return NudgeSheet(eyebrow: editing == nil ? who.eyebrow : eyebrow) {
            ReminderFields(
                what: $draft.what, details: $draft.details, pings: pingWords,
                happens: draft.happensOn.map(ReminderWords.happens),
                who: who, changePing: changePing,
                addPing: { if !reading { open(.ping(nil)) } },
                changeHappens: { open(.happens) }, changeWho: { open(.who) })
        } footer: {
            if let problem {
                Text(problem).font(NudgeFont.textStrong).foregroundStyle(NudgeColor.danger)
            }
            ReminderCardButtons(place: .sheet, saving: saving, canSave: draft.canSave && !saving && !reading) {
                Task { await save() }
            } other: {
                close()
            }
        }
        // Saving, the card can't be closed: a failure would go unseen, or a late success close another sheet.
        .disabled(saving)
        .nudgeSheetStaysOpen(saving || draft != opened)
    }

    /// Each ping in words. Before the default is read, the card's day alone, so the row has its height from the start.
    private var pingWords: [String] {
        if draft.pings == nil, defaults == nil {
            return [ReminderWords.happens(startDay)]
        }
        return pings.map { ReminderWords.ping($0, today: today) }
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

    private func pingPage(_ index: Int?) -> some View {
        let shown = index.flatMap { pings.indices.contains($0) ? pings[$0] : nil }
        // A new one starts the day after the last, at 9 AM; with none, on the card's day.
        let start =
            shown ?? pings.last.map { .init(day: LocalDay.adding(1, to: $0.day), time: "09:00") }
            ?? .init(day: startDay, time: "09:00")
        let off: ReminderPingPage.Off? =
            shown == nil ? nil : pings.count > 1 ? .remove : draft.happensOn == nil ? .noDayYet : nil
        return ReminderPingPage(
            start: start, today: today, plans: [:], back: back, off: off,
            done: { picked in
                var next = pings
                switch (index.flatMap { pings.indices.contains($0) ? $0 : nil }, picked) {
                case (let at?, let ping?): next[at] = ping
                case (let at?, nil): next.remove(at: at)
                case (nil, let ping?): next.append(ping)
                case (nil, nil): break
                }
                draft.pings = Array(Set(next)).sorted { ($0.day, $0.time) < ($1.day, $1.time) }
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

    /// A ping row tapped: its page, once the default is read. A sent ping can't change: the server keeps it as it rang.
    private func changePing(_ index: Int?) {
        guard !reading else { return }
        if let index, pings.indices.contains(index), pings[index].sent { return }
        open(.ping(index))
    }

    /// Slides a page in, growing the sheet to full height in the same motion, as the promise card's Day page does.
    private func open(_ next: Page) {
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
        if let sent, sent != draft { actionId = UUID().uuidString }
        sent = draft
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
