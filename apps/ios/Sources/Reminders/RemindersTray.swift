import NudgeUI
import SwiftUI

/// Today's reminders tray (spec 4; tray frame "ReminderTray · open"), risen from the reminders button: each reminder
/// from its first ping's day until it's ticked or deleted, soonest first, with its friend's face (none for Just me), its
/// time or day, and a box to tick. Swipe right to tick, left to delete. "Still need it?" on a row 3 days late acts at
/// once. The + opens the reminder card. A card opened from the tray opens over it, so the tray is still open when the
/// card closes (Tim, 2026-12-21: it closed too easily). A row changes right where it is (spec 012, "Change it in the
/// row"; Tim, 2026-12-22): its words with the keyboard, saved by Return or a tap outside the row; its due day and
/// pings, or who, in a small tray in the keyboard's place; its details in their bubble. Its pencil opens its whole
/// card over the tray.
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
    /// The row whose due day and pings, or who, are changing in the small tray, and what's picked so far.
    @State private var picking: RowPicking?
    /// The open bubble's details as they're changed, and whether they have the keyboard.
    @State private var details = ""
    @State private var detailsTyping = false
    /// Words saved from the tray, on their row until Today reads them back.
    @State private var sent: [String: String] = [:]
    /// Each row's changes still being saved, the latest last: whether they all were. The pencil waits for them.
    @State private var saves: [String: Task<Bool, Never>] = [:]
    /// Reminders with the due day and pings saved from the tray, on their row until Today reads them back.
    @State private var sentDue: [String: ReminderItem] = [:]
    /// The done ones show under "Done · N"; folded until it's tapped.
    @State private var showDone = false

    var body: some View {
        let reminders = store.board?.reminders ?? []
        let left = reminders.filter { !$0.done }
        let done = reminders.filter(\.done)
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
            ForEach(left) { row($0) }
            if !done.isEmpty {
                ReminderDoneSection(count: done.count, open: $showDone) {
                    ForEach(done) { row($0) }
                }
                // The first one done brings the label in once the rows have closed up, so it never shows through one.
                .transition(
                    .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.2)), removal: .opacity))
            }
        }
        .modifier(PickingInView(row: picking?.shown))
        .overlay {
            if peeking != nil {
                Color.clear.contentShape(Rectangle()).onTapGesture { closePeek() }
                    .accessibilityAddTraits(.isButton).accessibilityLabel("Close the details")
            }
        }
        // A tap in the tray off the row whose words change (its title, the hint, between rows) saves them. The rows,
        // their field and the tray's buttons take their own taps first; a done row and Done · N save them too. So does a
        // tap on the glass that reaches below the tray, beside a details bubble being typed in.
        .onTapGesture {
            finishChanging()
            closePeek()
        }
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
        // Undo was tapped: that reminder's row says what the server has again, and the small tray closes if it's open on
        // the day the reminder is about to leave.
        .onChange(of: Set(store.undosOnTheirWay.keys)) { _, undoing in
            for id in undoing { sentDue[id] = nil }
            if case .due(let due) = picking, undoing.contains(due.reminder.id) { endPicking() }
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
        // The due day's or who's small tray, drawn by the bottom in the keyboard's place.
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
        // Closed with a tap outside, or another tab: the words typed are kept, as with Done; a day, ping or who
        // being picked is left as it was.
        .onDisappear {
            finishChanging()
            closePeek()
            picking = nil
            chrome.trayTyping = false
        }
    }

    private var today: String { store.board?.days.first?.date ?? NudgeDay.of(.now) }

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

    private func row(_ reminder: ReminderItem) -> some View {
        var picked: DuePicking?
        if case .due(let due) = picking, due.reminder.id == reminder.id { picked = due }
        return TrayRow(
            reminder: reminder, what: sent[reminder.id] ?? reminder.what,
            due: picked?.shown ?? sentDue[reminder.id] ?? reminder, lit: picked != nil, today: today,
            friend: reminder.friendId.flatMap(friend), photos: photos, store: store,
            peeking: peeking == reminder.id ? peekWords : nil,
            changing: changing?.reminder.id == reminder.id ? words : nil,
            beforeCard: finishChanging, peek: { peek(reminder) }, addDetails: { addDetails(reminder) },
            makePromise: { makePromise(reminder) }, open: { open(reminder, $0) }
        )
        .background(PickingInView.Room(row: reminder.id))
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
        let id = picking.reminder.id
        let part = if case .due = picking { "due" } else { "who" }
        return TrayPicker(
            id: "\(id) \(part)",
            view: AnyView(
                RowPickerView(
                    picking: Binding {
                        self.picking ?? picking
                    } set: {
                        self.picking = $0
                    }, what: sent[id] ?? picking.reminder.what, friends: friends, photos: photos,
                    isTaken: store.daysTaken(for: picking.reminder), cancel: endPicking, keep: keepPicked)))
    }

    /// × on the small tray, or Undo while it's open: the row stays as it was.
    private func endPicking() {
        guard picking != nil else { return }
        withAnimation(NudgeMotion.keyboard()) { picking = nil }
    }

    /// ✓ on the small tray: what's picked is saved. A ping whose time has gone by meanwhile isn't (the server refuses
    /// it): it opens again and says so.
    private func keepPicked() {
        guard let picking else { return }
        switch picking {
        case .due(var due):
            if due.reopensPassed() {
                self.picking = .due(due)
                return
            }
            endPicking()
            guard due.changed else { return }
            let (picked, reminder, shown) = (due, due.reminder, due.shown)
            sentDue[reminder.id] = shown
            save(reminder) {
                let saved = await store.changeDue(picked) { await push?.askAfterSave() }
                // A newer change on its way keeps its own on the row.
                if sentDue[reminder.id] == shown { sentDue[reminder.id] = nil }
                return saved
            }
        case .who(let reminder, let friendId):
            endPicking()
            save(reminder) { await store.changeInRow(reminder) { $0.friendId = friendId } }
        }
    }

    /// Make it a promise, from the row's menu: the promise card over the tray.
    private func makePromise(_ reminder: ReminderItem) {
        closePeek()
        finishChanging()
        endPicking()
        store.makePromise(from: reminder, friend: reminder.friendId.flatMap(friend), busy: busy)
    }

    /// The small tray on the reminder's due day and pings, once an Undo on its way has its answer.
    private func openDue(_ reminder: ReminderItem) {
        // One open for something else goes at once, so it isn't what the wait finds open.
        endPicking()
        store.onceSaved(reminder, busy: busy) { reminder in
            let due = DuePicking(sentDue[reminder.id] ?? reminder, today: today)
            withAnimation(NudgeMotion.keyboard()) { picking = .due(due) }
            // Its days fade the days of what it repeats on.
            if reminder.regularId != nil { Task { await store.readRepeats() } }
        }
    }

    private func close() {
        withAnimation(NudgeMotion.chrome(reduceMotion: reduceMotion)) { chrome.trayOpen = false }
    }

    /// The words change in the row with the keyboard; the due day and pings, or who, in the small tray; the pencil
    /// opens the whole card over the tray.
    private func open(_ reminder: ReminderItem, _ part: ReminderRow.Part) {
        closePeek()
        finishChanging()
        switch part {
        case .card:
            endPicking()
            // Once the row's own changes are saved too.
            store.onceSaved(reminder, after: saves[reminder.id], busy: busy) { store.editReminder($0) }
        case .words:
            endPicking()
            changing = (reminder, sent[reminder.id] ?? reminder.what)
        case .time: openDue(reminder)
        case .who:
            withAnimation(NudgeMotion.keyboard()) { picking = .who(reminder, friendId: reminder.friendId) }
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

    /// Sends a change made in the row, at once: the store keeps it in line behind any before it.
    private func save(_ reminder: ReminderItem, _ change: @escaping () async -> Bool) {
        let before = saves[reminder.id]
        let sending = Task { await change() }
        let now = Task {
            let earlier = await before?.value ?? true
            return await sending.value && earlier
        }
        saves[reminder.id] = now
        Task {
            _ = await now.value
            if saves[reminder.id] == now { saves[reminder.id] = nil }
        }
    }

    /// Something else was opened while a tap waited, or the tray has closed.
    private var busy: Bool { !chrome.trayOpen || changing != nil || picking != nil || peeking != nil }
}

/// One row, with the motion prototype's swipes (Tim, 2026-12-21 and 2026-12-22): swiped right, the row fills with green
/// and reads as done past the line, with a click as it crosses; let go, it flashes full green before it leaves. Swiped
/// left, red shows behind it, and past the line it slides out of the tray. A swipe never opens anything: once
/// `SidewaysDrag` begins, iOS cancels the taps under the finger. Held, its menu (Make it a promise, Done, Edit, Delete).
private struct TrayRow: View {
    let reminder: ReminderItem
    /// Its words, or the ones just changed in the tray while they're sent.
    let what: String
    /// The reminder with the due day and pings its line says: its own, or the ones being picked or sent.
    let due: ReminderItem
    /// Its due day and pings are changing in the small tray.
    let lit: Bool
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
    /// Make it a promise in its menu.
    let makePromise: () -> Void
    /// Its words, due day and pings, name or face, or pencil were tapped.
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
    /// Past the line: letting go ticks or deletes it.
    @State private var armed = false
    /// Deleted and sliding out: it takes no more taps or swipes.
    @State private var leaving = false

    private typealias Swipe = NudgeMotion.Swipe
    private var deleteAt: CGFloat { width * Swipe.deleteShare }
    private var shape: RoundedRectangle { ReminderRow.shape }

    var body: some View {
        let line = ReminderWords.rowLine(due, today: today)
        return ReminderRow(
            what: what, due: line.due, ping: line.ping, who: who, repeats: due.repeats,
            person: friend.map {
                Bubble.Person(name: $0.fullName, shortName: $0.name, photo: photos.photo(for: $0.contactId))
            },
            late: reminder.daysLate.map { days in
                ReminderRow.Late(
                    days: days, newDay: { choice in Task { await store.newDay(reminder, choice) } },
                    delete: delete)
            }, done: reminder.done || turning == true, tick: tick,
            peek: hasMark ? peek : nil,
            // A done one doesn't change; a swipe right brings it back first.
            open: reminder.done ? nil : open, changing: changing, swiping: swiping, lit: lit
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
            guard changing == nil else { return }
            // A done one has nothing to change; the tap still saves the words changing in another row.
            if reminder.done { beforeCard() } else { edit() }
        }
        .contextMenu {
            // Not while its words are typed: a hold in the field is iOS's own, for Select and Paste.
            if !reminder.done && changing == nil {
                ReminderRowMenu(
                    makePromise: makePromise, done: tick, edit: edit, changeDay: { open(.time) },
                    addDetails: reminder.details.isEmpty ? addDetails : nil,
                    delete: delete)
            }
        }
        .gesture(swipe)
        .accessibilityAction(named: reminder.done ? "Not done" : "Edit") { reminder.done ? untick() : edit() }
        .accessibilityAction(named: "Delete") { delete() }
    }

    /// Delete, without a swipe: one that repeats asks first.
    private func delete() {
        if !asksToDelete() { Task { await store.delete(reminder) } }
    }

    /// One that repeats asks which to delete, and its row stays until that's answered.
    private func asksToDelete() -> Bool {
        var asked = reminder
        // Swiped away while still green: its tick goes now, so it's a done one the question is about.
        asked.done = turning ?? reminder.done
        guard store.asksToDelete(asked) else { return false }
        beforeCard()
        return true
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

    private var swipe: SidewaysDrag {
        SidewaysDrag(
            enabled: changing == nil, onBegan: startSwipe, onMoved: slide, onEnded: letGo, onCancelled: settle)
    }

    private func startSwipe() {
        if !moved { moving?.cancel() }
        swipesBack = turning ?? reminder.done
    }

    private func slide(to across: CGFloat) {
        right = across > 0
        // Some pull past the tick line, none towards delete.
        offset = across > Swipe.completeAt ? Swipe.completeAt + (across - Swipe.completeAt) * Swipe.pull : across
        let past = across > 0 ? across >= Swipe.completeAt : -across >= deleteAt
        if past != armed {
            armed = past
            if past { ReminderFeedback.shared.crossedLine() }
        }
    }

    /// Right past the line ticks it, left past the line deletes it; short of it the row springs back.
    private func letGo() {
        let wasArmed = armed
        armed = false
        if wasArmed && offset > 0 {
            withAnimation(Swipe.ticked) { offset = 0 }
            if turning != nil { takeBack() } else if reminder.done { untick() } else { tick() }
        } else if wasArmed && offset < 0 && !asksToDelete() {
            leave()
        } else {
            withAnimation(Swipe.back) { offset = 0 }
            moveOn()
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
        armed = false
        guard !leaving else { return }
        withAnimation(Swipe.back) { offset = 0 }
        moveOn()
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
        let strength = min(max(right ? offset : -offset, 0) / Swipe.revealFull, 1)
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
        .opacity(strength)
        // Only what the row uncovers (its own fill is see-through), cut along the row's round end so the two read as one
        // piece (Tim, 2026-12-22). It reaches half a point under that end, so no light shows between them.
        .mask {
            shape.overlay { shape.offset(x: offset + (right ? 0.5 : -0.5)).blendMode(.destinationOut) }
                .compositingGroup()
        }
        // Swiped to delete, a little of the red under the row as well, moving with it: without the bin, which would show
        // through too.
        .background { shape.fill(NudgeColor.swipeDelete).opacity(right ? 0 : Swipe.haze * strength).offset(x: offset) }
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
