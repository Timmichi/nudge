import NudgeUI
import SwiftUI

/// Today's reminders tray (spec 4; tray frame "ReminderTray · open"), risen from the reminders button: each reminder
/// from its first ping's day until it's ticked or deleted, soonest first, with its friend's face (none for Just me), its
/// time or day, and a box to tick. Swipe right to tick, left to delete. "Still need it?" on a row 3 days late acts at
/// once. The + opens the reminder card. A card opened from the tray opens over it, so the tray is still open when the
/// card closes (Tim, 2026-12-21: it closed too easily). A row changes right where it is (spec 012, "Change it in the
/// row"; Tim, 2026-12-22): its words with the keyboard, saved by Return or a tap outside the row; its time or who in a
/// small tray in the keyboard's place; its details in their bubble. Its pencil opens its whole card over the tray.
struct RemindersTray: View {
    let store: TodayStore
    let photos: ContactPhotos
    /// Your friends: a row's face and name, and who it can be for.
    let friends: [FriendItem]
    @Environment(ChromeState.self) private var chrome
    /// Notifications off: the tray says so, with Turn on (decision 7).
    @Environment(PushNotifications.self) private var push: PushNotifications?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The reminder whose details bubble is open; a tap anywhere else in the tray closes it.
    @State private var peeking: String?
    /// The reminder whose words are changing in its row, and the words so far.
    @State private var changing: (reminder: ReminderItem, words: String)?
    /// The row whose time or who is changing in the small tray, and what's picked so far.
    @State private var picking: TrayPicking?
    /// The open bubble's details as they're changed, and whether they have the keyboard.
    @State private var details = ""
    @State private var detailsTyping = false
    /// Words saved from the tray, on their row until Today reads them back.
    @State private var sent: [String: String] = [:]
    /// Each row's changes still being saved, the latest last: whether they all were. The pencil waits for them.
    @State private var saves: [String: Task<Bool, Never>] = [:]
    /// The done ones show under "Done · N"; folded until it's tapped.
    @State private var showDone = false

    var body: some View {
        let reminders = store.board?.reminders ?? []
        let left = reminders.filter { !$0.done }
        let done = reminders.filter(\.done)
        let today = store.board?.days.first?.date ?? NudgeDay.of(.now)
        ReminderTray(
            count: left.count, done: done.count, notificationsOff: push?.allowed == false,
            turnOn: { push?.openSettings() },
            add: {
                finishChanging()
                store.newReminder(onToday: true)
            }, onClose: close,
            // Four, then they scroll: a taller tray covered the pill under the day strip, with its close button over
            // Undo (Tim, 2026-12-22). The motion prototype shows five, but it has no make chips and no hint line, and
            // here five still hide half of Undo on an iPhone 18 Pro.
            rowsShown: 4
        ) {
            ForEach(left) { row($0, today: today) }
            if !done.isEmpty {
                ReminderDoneSection(count: done.count, open: $showDone) {
                    ForEach(done) { row($0, today: today) }
                }
                // The first one done brings the label in once the rows have closed up, so it never shows through one.
                .transition(
                    .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.2)), removal: .opacity))
            }
        }
        .overlay {
            if peeking != nil {
                Color.clear.contentShape(Rectangle()).onTapGesture { closePeek() }
                    .accessibilityAddTraits(.isButton).accessibilityLabel("Close the details")
            }
        }
        // A tap in the tray off the row whose words change (its title, the hint, between rows) saves them. The rows,
        // their field and the tray's buttons take their own taps first; a done row and Done · N save them too.
        .onTapGesture { finishChanging() }
        .onChange(of: showDone) { finishChanging() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reminders-tray")
        // A ticked one moves under Done, and a done one swiped right moves back, in the same spring.
        .animation(NudgeMotion.Swipe.leave, value: reminders.map { "\($0.id) \($0.done)" })
        .onChange(of: reminders) { old, now in
            let left = now.filter { !$0.done }
            if let peeking, Self.moved(peeking, from: old, to: now) {
                self.peeking = nil
                detailsTyping = false
            }
            if let id = picking?.reminder.id, !left.contains(where: { $0.id == id }) { picking = nil }
            // The row whose words were changing is done or deleted: nothing to save, and the bar comes back.
            if let id = changing?.reminder.id, !left.contains(where: { $0.id == id }) { changing = nil }
        }
        // Only for the details, whose Return adds a line. The words have no bar: Return or a tap outside the row saves
        // them (Tim, 2026-12-22: "too many bubbles on my screen").
        .toolbar {
            if detailsTyping {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        finishChanging()
                        closePeek()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        // The time or who's small tray, drawn by the bottom in the keyboard's place.
        .preference(key: TrayPicker.Key.self, value: pickerTray)
        .onChange(of: changing == nil && !detailsTyping) { _, done in
            // On the keyboard's curve: the tray rises and falls with it.
            withAnimation(NudgeMotion.keyboard()) { chrome.trayTyping = !done }
        }
        // A tap on the page above while typing (`ChromeState.tappedOutside`): what was typed is saved, the keyboard
        // goes, and the tray stays.
        .onChange(of: chrome.trayTyping) { _, now in
            guard !now, changing != nil || detailsTyping else { return }
            finishChanging()
            closePeek()
        }
        // Closed with a tap outside, or another tab: the words typed are kept, as with Done; a time or who being
        // picked is left as it was.
        .onDisappear {
            finishChanging()
            closePeek()
            picking = nil
            chrome.trayTyping = false
        }
    }

    private var words: ReminderRow.Changing {
        ReminderRow.Changing(
            words: Binding {
                changing?.words ?? ""
            } set: {
                changing?.words = $0
            }, done: finishChanging)
    }

    /// Whether reminder `id` has gone (deleted elsewhere), or moved under Done or back: its details bubble closes, with
    /// no catcher left. Today read again with it where it was keeps the bubble and what's being typed in it.
    static func moved(_ id: String, from old: [ReminderItem], to now: [ReminderItem]) -> Bool {
        guard let after = now.first(where: { $0.id == id }) else { return true }
        return old.first { $0.id == id }?.done != after.done
    }

    private func row(_ reminder: ReminderItem, today: String) -> some View {
        TrayRow(
            reminder: reminder, what: sent[reminder.id] ?? reminder.what, today: today,
            friend: reminder.friendId.flatMap(friend), photos: photos, store: store,
            peeking: peeking == reminder.id ? peekWords : nil,
            changing: changing?.reminder.id == reminder.id ? words : nil,
            beforeCard: finishChanging, peek: { peek(reminder) }, addDetails: { addDetails(reminder) },
            changeDay: { changeDay(reminder) }, open: { open(reminder, $0) }
        )
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
    }

    /// A friend by id, for the row's face and "For Sam".
    private func friend(_ id: String) -> FriendItem? { friends.first { $0.id == id } }

    /// The open bubble's words, changed right in it; Done or a tap elsewhere saves them.
    private var peekWords: ReminderDetailsPeek.Words {
        ReminderDetailsPeek.Words(
            words: $details,
            typing: Binding {
                detailsTyping
            } set: { now in
                if now { endPicking() }
                detailsTyping = now
            })
    }

    private func peek(_ reminder: ReminderItem) {
        finishChanging()
        endPicking()
        details = reminder.details
        peeking = reminder.id
    }

    /// Add details, from the row's menu: its empty bubble opens with the keyboard (today's reminders have no card).
    private func addDetails(_ reminder: ReminderItem) {
        peek(reminder)
        detailsTyping = true
    }

    /// The bubble closes, and its words are saved if they changed.
    private func closePeek() {
        guard let id = peeking else { return }
        peeking = nil
        detailsTyping = false
        guard let reminder = store.board?.reminders.first(where: { $0.id == id }) else { return }
        let words = details.trimmingCharacters(in: .whitespacesAndNewlines)
        guard words != reminder.details else { return }
        save(reminder) { await store.changeInRow(reminder) { $0.details = words } }
    }

    private var pickerTray: TrayPicker? {
        guard let picking else { return nil }
        let id: String
        switch picking.part {
        case .time: id = "\(picking.reminder.id) time"
        case .day: id = "\(picking.reminder.id) day"
        case .who: id = "\(picking.reminder.id) who"
        }
        return TrayPicker(
            id: id,
            view: AnyView(
                TrayPickerView(
                    picking: Binding {
                        self.picking ?? picking
                    } set: {
                        self.picking = $0
                    }, today: store.board?.days.first?.date ?? NudgeDay.of(.now), friends: friends, photos: photos,
                    cancel: endPicking, keep: keepPicked)))
    }

    /// × on the small tray: the row stays as it was.
    private func endPicking() {
        guard picking != nil else { return }
        withAnimation(NudgeMotion.keyboard()) { picking = nil }
    }

    /// ✓ on the small tray: the time, day or who picked is saved. A time already past isn't (the server refuses it):
    /// the tray stays, and the pill says so. A new day takes the pings with it, each as early as before.
    private func keepPicked() {
        guard let picking else { return }
        let today = store.board?.days.first?.date ?? NudgeDay.of(.now)
        switch picking.part {
        case .time(let ping):
            if ping != picking.was, ReminderWords.moment(ping).map({ $0 <= .now }) ?? false {
                store.show(.note("That time has passed", detail: "Pick a later one"))
                return
            }
            endPicking()
            // Moved to another day, it leaves today's tray: once saved, the pill says where it went.
            let moved =
                picking.was.map { ping.day != $0.day } == true && ping.day != today
                ? TodayStore.Pill.Kind.note(
                    "Moved to \(ReminderWords.ping(ping, today: today))", detail: picking.reminder.what)
                : nil
            save(picking.reminder) {
                await store.changeInRow(
                    picking.reminder, saved: moved, askPush: { await push?.askAfterSave() }
                ) { fields in
                    fields.pings = picking.pings(with: ping)
                }
            }
        case .day(let day):
            endPicking()
            let reminder = picking.reminder
            guard day != reminder.day else { return }
            let moved =
                day != today
                ? TodayStore.Pill.Kind.note("Moved to \(ReminderWords.happens(day))", detail: reminder.what) : nil
            save(reminder) {
                await store.changeInRow(reminder, saved: moved) { fields in
                    fields.happensOn = day
                    // No day yet has no pings to move.
                    if let from = reminder.day {
                        fields.pings =
                            reminder.pings.filter(\.sent) + ReminderCardPings.moved(reminder.pings, from: from, to: day)
                    }
                }
            }
        case .who(let friendId):
            endPicking()
            save(picking.reminder) { await store.changeInRow(picking.reminder) { $0.friendId = friendId } }
        }
    }

    /// Change the day, from the row's menu: the small tray with the week's days.
    private func changeDay(_ reminder: ReminderItem) {
        closePeek()
        finishChanging()
        guard let opened = TrayPicking(opening: reminder, part: .day) else { return }
        withAnimation(NudgeMotion.keyboard()) { picking = opened }
    }

    private func close() {
        withAnimation(NudgeMotion.chrome(reduceMotion: reduceMotion)) { chrome.trayOpen = false }
    }

    /// The words change in the row with the keyboard; the time, the name or the face in the small tray; the pencil
    /// opens the whole card over the tray.
    private func open(_ reminder: ReminderItem, _ part: ReminderRow.Part) {
        closePeek()
        finishChanging()
        switch part {
        case .card:
            endPicking()
            openCard(reminder)
        case .words:
            endPicking()
            changing = (reminder, sent[reminder.id] ?? reminder.what)
        case .time:
            guard let opened = TrayPicking(opening: reminder, part: .time) else { return }
            withAnimation(NudgeMotion.keyboard()) { picking = opened }
        case .who:
            withAnimation(NudgeMotion.keyboard()) { picking = TrayPicking(opening: reminder, part: .who) }
        }
    }

    /// Return, a tap outside the row, the keyboard going, or the tray closing: the new words are saved, and stay on the
    /// row while they're sent. Compared with the words last sent, so a quick second change counts (from /code-review).
    private func finishChanging() {
        guard let (reminder, words) = changing else { return }
        changing = nil
        let was = sent[reminder.id] ?? reminder.what
        let shown = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !shown.isEmpty, shown != was else { return }
        sent[reminder.id] = shown
        save(reminder) {
            let saved = await store.changeWords(reminder, from: was, to: words)
            // A newer change on its way keeps its words on the row.
            if sent[reminder.id] == shown { sent[reminder.id] = nil }
            return saved
        }
    }

    /// Sends a change made in the row, after any before it.
    private func save(_ reminder: ReminderItem, _ send: @escaping () async -> Bool) {
        let before = saves[reminder.id]
        let now = Task {
            let earlier = await before?.value ?? true
            return await send() && earlier
        }
        saves[reminder.id] = now
        Task {
            _ = await now.value
            if saves[reminder.id] == now { saves[reminder.id] = nil }
        }
    }

    /// The pencil's card, once the row's own changes are saved, so it opens on the reminder as saved (from
    /// /code-review). It doesn't open when one couldn't be saved (the pill says so, with Try again), when the reminder
    /// has left the tray, or when something else was opened meanwhile.
    private func openCard(_ reminder: ReminderItem) {
        guard let saving = saves[reminder.id] else { return store.editReminder(reminder) }
        Task {
            guard await saving.value, chrome.trayOpen, store.sheet == nil, changing == nil, picking == nil,
                peeking == nil, let now = store.board?.reminders.first(where: { $0.id == reminder.id && !$0.done })
            else { return }
            store.editReminder(now)
        }
    }
}

/// One row, with the motion prototype's swipes (Tim, 2026-12-21 and 2026-12-22): swiped right, the row fills with green
/// and reads as done past the line, with a click as it crosses; let go, it flashes full green before it leaves. Swiped
/// left, red shows behind it, and past the line it slides out of the tray. A swipe never opens anything: the tap iOS
/// sends as its finger lifts is dropped (`SwipeTaps`). Held, its menu (Make it a promise, Done, Edit, Delete).
private struct TrayRow: View {
    let reminder: ReminderItem
    /// Its words, or the ones just changed in the tray while they're sent.
    let what: String
    let today: String
    let friend: FriendItem?
    let photos: ContactPhotos
    let store: TodayStore
    /// Its details bubble is open, with its words as they're changed.
    let peeking: ReminderDetailsPeek.Words?
    /// Its words are changing in the row.
    let changing: ReminderRow.Changing?
    /// Before a card opens over the tray (Make it a promise): words changing in a row are saved, and the tray leaves
    /// the keyboard.
    let beforeCard: () -> Void
    /// The note mark was tapped: its details bubble opens.
    let peek: () -> Void
    /// Add details in its menu, for one with none.
    let addDetails: () -> Void
    /// Change the day in its menu.
    let changeDay: () -> Void
    /// Its words, time, name or face, or pencil were tapped.
    let open: (ReminderRow.Part) -> Void
    /// Just ticked (true), or a done one swiped back (false): green for a moment, still in its place, before it moves.
    /// Another swipe meanwhile takes it back.
    @State private var turned: Bool?
    /// It has moved: the tray's list has it the new way.
    @State private var moved = false
    /// The wait before that move; a finger swiping the row holds it.
    @State private var moving: Task<Void, Never>?
    /// The swipe under way is on a done one, or one turning done: its icon is the way back.
    @State private var swipesBack = false
    @State private var offset: CGFloat = 0
    /// Which way it was last swiped, kept while it springs home.
    @State private var right = true
    @State private var width: CGFloat = 320
    /// Whether this drag is sideways (a swipe) or up and down (a scroll), decided once as it starts.
    @State private var sideways: Bool?
    /// Past the line: letting go ticks or deletes it.
    @State private var armed = false
    /// A finger is on it. Goes false when iOS cancels a drag too (a scroll or the menu takes over), which skips
    /// `onEnded`, so the row still springs back.
    @GestureState private var dragging = false
    /// Deleted and sliding out: it takes no more taps or swipes.
    @State private var leaving = false
    /// Drops the tap each swipe's lift sends, and no other.
    @State private var taps = SwipeTaps()

    private typealias Swipe = NudgeMotion.Swipe
    private var deleteAt: CGFloat { width * Swipe.deleteShare }
    private var shape: RoundedRectangle { ReminderRow.shape }

    var body: some View {
        let line = ReminderWords.rowLine(reminder, today: today)
        return ReminderRow(
            what: what, time: line.time, bell: line.bell, who: who,
            person: friend.map {
                Bubble.Person(name: $0.fullName, shortName: $0.name, photo: photos.photo(for: $0.contactId))
            },
            late: reminder.daysLate.map { days in
                ReminderRow.Late(
                    days: days, newDay: { choice in Task { await store.newDay(reminder, choice) } },
                    delete: { Task { await store.delete(reminder) } })
            }, done: reminder.done || turning == true, tick: { if taps.take() { tick() } },
            peek: hasMark ? { if taps.take() { peek() } } : nil,
            // A done one doesn't change; a swipe right brings it back first.
            open: reminder.done ? nil : { part in if taps.take() { open(part) } }, changing: changing, swiping: swiping
        )
        // One piece as it slides: without this its words and tick each spring home on their own path.
        .geometryGroup()
        .offset(x: offset)
        // Under the row and staying put as it slides, at the row's own size.
        .background { Uncovered(offset: offset, right: right, armed: armed, done: swipesBack) }
        // The row slides inside its own place, so it never goes past the tray's edge.
        .clipShape(shape)
        // Its details bubble hangs under it, its tail at the note mark. The bottom draws it (`TrayPeek`), over the
        // tray, so the rows' scrolling never cuts it off.
        .overlayPreferenceValue(ReminderRow.NoteMarkKey.self) { mark in
            Color.clear.anchorPreference(key: TrayPeek.Key.self, value: .bounds) { row in
                guard let peeking, let mark else { return nil }
                return TrayPeek(row: row, mark: mark, words: peeking)
            }
        }
        .allowsHitTesting(!leaving)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
        }
        .contentShape(.rect)
        .onTapGesture {
            guard taps.take(), changing == nil else { return }
            // A done one has nothing to change; the tap still saves the words changing in another row.
            if reminder.done { beforeCard() } else { edit() }
        }
        .contextMenu {
            // Not while its words are typed: a hold in the field is iOS's own, for Select and Paste.
            if !reminder.done && changing == nil {
                ReminderRowMenu(
                    makePromise: {
                        beforeCard()
                        store.makePromise(from: reminder, friend: friend)
                    }, done: tick, edit: edit, changeDay: changeDay,
                    addDetails: reminder.details.isEmpty ? addDetails : nil,
                    delete: { Task { await store.delete(reminder) } })
            }
        }
        // Alongside the tray's scrolling, so an up-and-down drag on a row still scrolls a long list.
        .simultaneousGesture(swipe, including: changing == nil ? .all : .subviews)
        .onChange(of: dragging) { _, now in
            // Cancelled: `onEnded` never came, so the drag's state is still set.
            if !now && sideways != nil { settle() }
        }
        .accessibilityAction(named: reminder.done ? "Not done" : "Edit") { reminder.done ? untick() : edit() }
        .accessibilityAction(named: "Delete") { Task { await store.delete(reminder) } }
    }

    /// Its note mark shows while it has details or its bubble is open.
    private var hasMark: Bool { !reminder.details.isEmpty || peeking != nil }

    /// How far it's swiped right: green fills it up to the line, and all of it once ticked.
    private var swiping: ReminderRow.Swiping {
        if let turning { return .init(fill: 1, flips: (turning == false) != (armed && offset > 0)) }
        let progress = offset > 0 ? min(offset / Swipe.completeAt, 1) : 0
        return .init(fill: progress * (reminder.done ? Swipe.fillBack : Swipe.fill), flips: armed && offset > 0)
    }

    /// A tap on the row, or Edit in its menu: its words change right there.
    private func edit() { open(.words) }

    /// "Sam", "Just me", or nothing while its friend isn't loaded (never "Just me" for a friend's reminder).
    private var who: String? {
        guard reminder.friendId != nil else { return "Just me" }
        return friend.map { plainName($0.name) }
    }

    /// `turned`, until the list has it the old way again: swiped straight back, this row can return while it's still
    /// on its way out, and it isn't green then.
    private var turning: Bool? {
        guard moved, let now = store.board?.reminders.first(where: { $0.id == reminder.id }) else { return turned }
        return now.done == turned ? turned : nil
    }

    private func tick() {
        // Ticked already: its done is on its way, so a second tap sends nothing.
        guard turning == nil, !store.asksFirst(reminder) else { return }
        ReminderFeedback.shared.ticked()
        turn(done: true)
    }

    /// A done one swiped right: it flashes green, then is back with the others.
    private func untick() {
        guard reminder.done, turning == nil else { return }
        DoneHaptics.shared.play(.tick)
        turn(done: false)
    }

    /// Green in its place for a moment (the prototype's 0.45 s ticked, 0.2 s back), then it moves.
    private func turn(done: Bool) {
        withAnimation(Swipe.ticked) {
            turned = done
            moved = false
            offset = 0
        }
        moves(to: done, after: .milliseconds(done ? 450 : 200))
    }

    private func moves(to done: Bool, after pause: Duration) {
        moving = Task {
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            moved = true
            if done { await store.markDone(reminder) } else { await store.notDone(reminder) }
        }
    }

    /// Swiped right again while still green: it stays as it was, and nothing is sent. Moved while the finger was on it,
    /// it goes back.
    private func takeBack() {
        let ticked = turning == true
        if ticked { DoneHaptics.shared.play(.tick) } else { ReminderFeedback.shared.ticked() }
        withAnimation(Swipe.ticked) { turned = nil }
        guard moved else { return }
        Task { if ticked { await store.notDone(reminder) } else { await store.markDone(reminder) } }
    }

    /// The finger that held a green row's move let go without changing it: it moves now.
    private func moveOn() {
        if let turning, !moved { moves(to: turning, after: .zero) }
    }

    /// Right past the line ticks it, left past the line deletes it; short of it the row springs back. Only a sideways
    /// drag: an up-and-down one scrolls.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { drag in
                let move = drag.translation
                if sideways == nil {
                    sideways = abs(move.width) > abs(move.height) * 1.2
                    if sideways == true {
                        taps.began()
                        if !moved { moving?.cancel() }
                        swipesBack = turning ?? reminder.done
                    }
                }
                guard sideways == true else { return }
                right = move.width > 0
                // Some pull past the tick line, none towards delete.
                offset =
                    move.width > Swipe.completeAt
                    ? Swipe.completeAt + (move.width - Swipe.completeAt) * Swipe.pull : move.width
                let past = move.width > 0 ? move.width >= Swipe.completeAt : -move.width >= deleteAt
                if past != armed {
                    armed = past
                    if past { ReminderFeedback.shared.crossedLine() }
                }
            }
            .onEnded { _ in
                let wasSideways = sideways == true
                let wasArmed = armed
                sideways = nil
                armed = false
                guard wasSideways else { return }
                let swipe = taps.swipes
                Task {
                    // The lift's tap comes right after; if none came, the next tap is a real one.
                    try? await Task.sleep(for: .milliseconds(300))
                    taps.noTap(after: swipe)
                }
                if wasArmed && offset > 0 {
                    withAnimation(Swipe.ticked) { offset = 0 }
                    if turning != nil { takeBack() } else if reminder.done { untick() } else { tick() }
                } else if wasArmed && offset < 0 {
                    leave()
                } else {
                    withAnimation(Swipe.back) { offset = 0 }
                    moveOn()
                }
            }
    }

    /// Slides out of its place, then is deleted.
    private func leave() {
        leaving = true
        ReminderFeedback.shared.deleted()
        withAnimation(Swipe.out) {
            offset = -width - Swipe.outPast
            turned = nil
        }
        Task {
            try? await Task.sleep(for: Swipe.outTime)
            // Deleted, the row has left the tray. If the delete didn't go through, it comes back into its place.
            let deleted = await store.delete(reminder)
            guard !deleted else { return }
            leaving = false
            withAnimation(Swipe.back) { offset = 0 }
        }
    }

    /// A drag iOS cancelled: back into place, ready for the next one.
    private func settle() {
        let wasSideways = sideways == true
        sideways = nil
        armed = false
        taps.noTap(after: taps.swipes)
        guard !leaving else { return }
        withAnimation(Swipe.back) { offset = 0 }
        if wasSideways { moveOn() }
    }
}

/// What a row uncovers as it slides: green with a check to the right, red with a bin to the left. The icon pops once the
/// row is past the line. Animatable, so on the way home its colour and strength follow where the row is, not where it's
/// going (a row let go from a delete swipe would turn green at once).
private struct Uncovered: View, Animatable {
    var offset: CGFloat
    /// The way it was swiped. The spring home bounces a little past its place, and without this the other colour would
    /// flash there.
    let right: Bool
    let armed: Bool
    let done: Bool

    private typealias Swipe = NudgeMotion.Swipe
    private var shape: RoundedRectangle { ReminderRow.shape }

    nonisolated var animatableData: CGFloat {
        get { offset }
        set { offset = newValue }
    }

    var body: some View {
        // Only the icons pop. On the whole view, the pop would hold the cut back while the row jumps on in a fast swipe.
        HStack {
            Image(systemName: done ? "arrow.uturn.backward" : "checkmark")
                .font(NudgeFont.body(17, .heavy, relativeTo: .body))
                .scaleEffect(right && armed ? 1.25 : 0.9).animation(Swipe.pop, value: armed).opacity(right ? 1 : 0)
            Spacer()
            Image(systemName: "trash.fill").font(NudgeFont.body(16, .bold, relativeTo: .callout))
                .scaleEffect(!right && armed ? 1.25 : 0.9).animation(Swipe.pop, value: armed).opacity(right ? 0 : 1)
        }
        .foregroundStyle(NudgeColor.onFill)
        .padding(.horizontal, NudgeSpace.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(right ? NudgeColor.swipeDone : NudgeColor.swipeDelete, in: shape)
        .opacity(min(max(right ? offset : -offset, 0) / Swipe.revealFull, 1))
        // Only what the row uncovers (its own fill is see-through), cut along the row's round end so the two read as one
        // piece (Tim, 2026-12-22). It reaches half a point under that end, so no light shows between them.
        .mask {
            shape.overlay { shape.offset(x: offset + (right ? 0.5 : -0.5)).blendMode(.destinationOut) }
                .compositingGroup()
        }
        .accessibilityHidden(true)
    }
}

/// The row in the tray whose details bubble is open, and what the bubble says: drawn by the bottom, over the tray.
struct TrayPeek {
    let row: Anchor<CGRect>
    /// The note mark, where the bubble's tail points.
    let mark: Anchor<CGRect>
    let words: ReminderDetailsPeek.Words
    /// The whole tray, so the bottom knows how far the bubble hangs below it; the bottom fills it in.
    var tray: Anchor<CGRect>?

    /// Where the bubble sits in a space `width` wide, `row` and `mark` resolved in it: its left edge, under the row
    /// with its tail at the mark, kept inside the space; and from that edge to the middle of the tail. The tail rises
    /// over the row's lower margin to just under the mark, so it never covers the row's words.
    static func place(row: CGRect, mark: CGRect, width: CGFloat) -> (origin: CGPoint, tailAt: CGFloat) {
        let bubble = min(ReminderDetailsPeek.widest, width)
        // The tail stays clear of the bubble's rounded corners.
        let corner = NudgeRadius.row + ReminderDetailsPeek.tailWidth / 2
        let left = min(max(mark.midX - NudgeSpace.xl - ReminderDetailsPeek.tailWidth / 2, 0), width - bubble)
        let tailAt = min(max(mark.midX - left, corner), bubble - corner)
        return (CGPoint(x: left, y: max(mark.maxY + tailGap + tailHeight, row.maxY)), tailAt)
    }

    /// The tail's height, and the room between its tip and the mark.
    private static let tailHeight: CGFloat = 9
    private static let tailGap: CGFloat = 2

    struct Key: PreferenceKey {
        static var defaultValue: TrayPeek? { nil }

        static func reduce(value: inout TrayPeek?, nextValue: () -> TrayPeek?) {
            value = value ?? nextValue()
        }
    }
}
