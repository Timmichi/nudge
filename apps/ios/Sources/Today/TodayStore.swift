import Foundation
import NudgeUI
import Observation
import SwiftUI

/// Today's board and what you do on it (specs/004-today; specs/005-promises steps 9 and 13): it reads GET /v1/today,
/// answers promises, and shows the pill under the day strip. An answer shows at once: the bubble leaves the board
/// before the server has answered. If the save can't get through, it's tried twice more quietly; if it still can't,
/// the board is put back as it was and the pill says "Couldn't save · Try again" (spec F3, decided 2026-12-06).
@MainActor @Observable final class TodayStore {
    /// The pill under the day strip (the toast; board "Exploring · F4 promises", d).
    struct Pill: Identifiable, Equatable {
        enum Kind: Equatable {
            /// The done pill: for friends, the kind and their names; for yourself (`kind` nil), its words. `noStars` is
            /// the second line saying why nothing was added ("Already got stars for Noah today"); `weekFull` on the one that
            /// reached the week's 800, which brings "Full week ★" under it.
            case done(CountsAs?, String, stars: Int, keptYourWord: Int, noStars: String? = nil, weekFull: Bool = false)
            /// What you changed: "Called off" over "Basketball with Sam".
            case note(String, detail: String?)
            /// A save that didn't get through; tapping it tries again.
            case couldntSave
            /// A change from a sheet that didn't get through after the sheet closed: "Couldn't save your change" over
            /// its words; tapping it tries again (specs/013-edit-in-place).
            case couldntSaveChange(String)
            /// "Rhythm with Noah renewed · next due Dec 16", after the done pill (board "F5 done pills", DECIDED).
            case renewed(String)
            /// A nudge promised in one tap: "Promised for today · Add a time" (board "Exploring · one-tap promise",
            /// DECIDED 2026-12-15), or "Promised for Wed · renews rhythm" for a rhythm nudge (no time asked there).
            case promised(String, bubbleId: String, renewsRhythm: Bool)
        }

        let id: String
        let kind: Kind
        /// What Undo takes back; nil when there's nothing to undo.
        let undo: Undo?
        /// The tab it shows on, the one it was raised on: Today's under its strip, another's over that tab (Tim,
        /// 2026-12-16: a done pill shouldn't follow you to Coming up and Friends).
        let tab: TabBar.Tab
    }

    /// A change Undo can take back for 6 s (the server allows 10).
    struct Undo: Equatable {
        /// What's changed: a bubble, or a reminder's (by its id).
        let bubbleId: String
        /// The change's id, or a reminder answer's action id.
        let changeId: String
        /// The stars it earned, which Undo takes back (0 for a change that earned none).
        var stars = 0
        /// A reminder's, and which: its answer (done, New day), its delete, or its making (Remind me).
        var reminder: ReminderUndo?
    }

    enum ReminderUndo: Equatable { case answer, delete, made }

    /// A moment to play over Today (spec F3 and F7): a bubble just done, with the stars it shows; then, once the keep
    /// is saved, its Kept your word bonus. Each has its own id, so the same one twice plays twice.
    struct Moment: Equatable {
        enum Kind: Equatable {
            case done(stars: Int)
            case keptYourWord(Int)
        }

        let id = UUID()
        let bubbleId: String
        let kind: Kind
        /// The stars' chip total has these stars in it, so the header holds them back until they land. False for a
        /// total the store didn't take (an older answer arriving after a newer one, or no total known yet).
        let counted: Bool
    }

    private(set) var result: TodayBoard.Result?
    private(set) var pill: Pill?
    /// The promise a one-tap Promise just made, for Add a time before Today has read it again.
    private var promised: PromiseItem?
    /// Nudges being promised now: a second tap before the answer does nothing.
    private var promising: Set<String> = []
    /// The day Today's strip shows, the server's date; nil for today.
    var shownDay: String?
    private(set) var moment: Moment?
    /// Bubbles sent to another day with Not today, by id, and the day ("2026-12-23"): shown there from the moment
    /// they're sent until Today is read again after the save.
    private var sentTo: [String: String] = [:]
    /// Your stars, the header's chip: from Today, and from each answer that pays some; nil until one has said.
    private(set) var starTotal: Int?
    /// This week's stars (Monday 3 AM to Monday 3 AM), from Today; nil until it has said.
    private(set) var weekStars: Int?
    /// The week's limit (main spec F7), and where the stars chip starts showing the week against it ("770 / 800").
    static let weekLimit = 800
    static let weekShownFrom = 700
    /// The week for the stars chip, with no stars flying.
    var chipWeek: Int? { Self.chipWeek(weekStars, flying: 0) }

    /// The week for the stars chip: `week` without the stars still flying to it, from 700 and never past the limit
    /// (even while a done is on its way); nil for the total.
    static func chipWeek(_ week: Int?, flying: Int) -> Int? {
        week.map { $0 - flying }.flatMap { $0 >= weekShownFrom ? min($0, weekLimit) : nil }
    }
    /// Saves that moved the stars, numbered as they start, so an older answer's total arriving late is ignored.
    private var starMoves = 0
    /// Runs after every save that went through, once Today has been read again: Coming up reads again too.
    var afterSave: (() async -> Void)?
    /// The sheet that's open over Today or Friends: a promise's card, or a question after an answer. HomeView shows it.
    var sheet: TodaySheet? {
        didSet {
            // A sheet's changes in place go as it closes, or as another sheet takes its place.
            if let id = oldValue?.editing, id != sheet?.editing { inPlace[id]?.close() }
            if let id = sheet?.editing { inPlace[id]?.reopen() }
            // A question kept for after the sheet that was up ("It still pings you at 6 PM" after We met up's).
            if sheet == nil, let next = nextSheet {
                nextSheet = nil
                sheet = next
            }
        }
    }
    /// Asked once the open sheet closes.
    private var nextSheet: TodaySheet?
    /// Reminders whose done or not done is being saved: another for the same one waits until it's in, so the server
    /// never gets them in the wrong order.
    var answeringReminders: Set<String> = []
    /// A promise's reminder marked done by "Mark it done too", by promise, from when it's sent: undoing the promise
    /// undoes it too, also when the Undo comes before the done is saved.
    private var remindersDoneWith: [String: ReminderDoneWith] = [:]
    private struct ReminderDoneWith {
        let reminderId: String
        let actionId: String
        var saved = false
        /// The promise's Undo came first: the reminder is undone once its done is saved.
        var promiseUndone = false
    }
    /// The Show up now welcome back will ask about, kept on the phone.
    private let showUps: ShowUpMemory
    /// Text drafts by bubble and friend ("b1 f1"), kept while the app runs, so closing Show up now (to Messages and
    /// back) and opening it again finds your words, edits and Undo, and asks Nudge for no new first draft.
    var drafts: [String: TextDraftDesk] = [:]
    /// A friend's page to open over the tabs (a nudge's "Nudges about Noah" row), by the friend's id. HomeView shows it.
    var friendPage: String?
    /// A day for Today to go to, by its place on the strip (0 is today, 1 tomorrow): a tapped notification.
    var goToDay: Int?
    let api: Client
    let clock: any Clock<Duration>
    let retryPause: Duration
    /// The saves behind "Couldn't save · Try again", each sent again with the same ids; `words` for a sheet's change.
    private var retries: [(bubble: String?, words: String?, send: () async -> Void)] = []
    /// Each bubble's changes from its sheet, saved in the background, while it's open or a save is still out.
    var inPlace: [String: InPlaceEdits] = [:]
    /// Each promise's reminder as a save this run answered it (a switch, its pings, a move), for a promise past
    /// Today's 7 days, where no Today read brings it. A promise's card clears its own when it opens.
    var promiseReminders: [String: ReminderItem] = [:]
    /// Reads started, and the latest one whose answer is showing: an older read that finishes late is ignored.
    private var readsStarted = 0
    private var readShown = 0
    /// Today as the server last sent it. What shows is this less the bubbles answered since: those still being saved,
    /// and those saved but not yet on a board read since.
    private var serverBoard: TodayBoard?
    private var saving: Set<String> = []
    /// Times an answer given here took the last open bubble off Today: the all-clear moment plays for these, not for a
    /// board read again with nothing left (a new day, another phone).
    private(set) var clears = 0
    /// Today was just cleared here and answers are still on their way: the all-clear moment waits for them, since they
    /// bring the done pills and Kept your word, which play first (spec F3). Every answer, not only the last bubble's: an
    /// earlier keep still waiting, or a keep for some of a bubble's friends ("I went anyway"), brings its own pills.
    private(set) var clearing = false
    /// Saves sent and not yet answered, whether or not they hide a bubble.
    private var unanswered = 0
    /// Undos tapped: the all-clear moment stops at once, before the undone bubble is back on the board.
    private(set) var undos = 0
    /// The renewed rhythm's line, waiting for the done pill's Undo to go; leaving Today skips it.
    var renewing: Task<Void, Never>?
    /// Whether Today is showing; a renewed line is only for the visit that kept the rhythm.
    var onToday = true
    /// Pills shown so far: one that took another's place is a new one, even after it's gone.
    private(set) var pillsShown = 0
    /// The tab showing, which HomeView keeps up to date: where a new pill shows.
    var tab = TabBar.Tab.today
    /// While a saved answer shows its pill: the tab where that save started, so a done answered after you've gone to
    /// another tab still shows on Today.
    private var answerTab: TabBar.Tab?
    /// A roll whose outcome isn't known, so trying the same roll again resends it.
    var pendingRoll: PendingRoll?
    /// The nudge a roll is on its way for: the sheet stays locked until its answer, and no second roll starts.
    var rolling: String?
    /// A roll the consent sheet is stopping, before Allow: the sheet asks, and Allow rolls it again. Not now drops it.
    var rollWaitingOnConsent: (id: String, how: NudgeCalls.Reroll)?
    /// Allow is on its way to the server: the sheet's spinner shows.
    var allowingRoll = false
    private var saved: Set<String> = []

    /// - Parameters:
    ///   - clock: what times the pill and the pauses between retries (a fake one in tests).
    ///   - showUps: where a Show up now that sent you out of Nudge waits for welcome back (a test's own defaults).
    init(
        api: Client, clock: any Clock<Duration> = ContinuousClock(), retryPause: Duration = .milliseconds(700),
        showUps: ShowUpMemory = ShowUpMemory()
    ) {
        self.api = api
        self.clock = clock
        self.retryPause = retryPause
        self.showUps = showUps
        // A check-in tap that paid or took back stars moves the chip at once (specs/008-stars-streak, "Each tap
        // counts"). The observer holds this store weakly, so it outlives nothing.
        NotificationCenter.default.addObserver(forName: CheckInStore.starsMoved, object: nil, queue: .main) {
            [weak self] note in
            guard let stars = note.object as? StarsNow else { return }
            MainActor.assumeIsolated { self?.checkInMoved(stars) }
        }
    }

    /// The stars as a check-in tap's answer counted them. A read that began before it doesn't overwrite them.
    func checkInMoved(_ stars: StarsNow) {
        starMoves += 1
        starTotal = stars.total
        weekStars = stars.week
    }

    /// Show up now just sent you to Messages, a call or Directions, from its sheet: welcome back asks how it went when
    /// you're back, the same Nudge day (specs/007-hold-drop, "What you can do" 3).
    func leftForShowUp(_ id: String, friendIds: [String]?, now: Date = .now) {
        showUps.save(WaitingShowUp(bubbleId: id, friendIds: friendIds, day: NudgeDay.of(now)))
    }

    /// iOS didn't open it after all (a number it refuses): nothing to ask about.
    func stayedForShowUp() {
        showUps.clear()
    }

    /// Nudge went to the background. Only a Show up now whose sheet is still open is waiting: one closed since (the
    /// call cancelled at "Call Noah?", say) is forgotten, so leaving Nudge later for something else asks nothing.
    func wentAway() {
        guard var waiting = showUps.read() else { return }
        guard case .showUp(waiting.bubbleId)? = sheet else {
            if !waiting.left { showUps.clear() }
            return
        }
        waiting.left = true
        showUps.save(waiting)
    }

    /// Back at the front of the phone. A Show up now still waiting without Nudge having gone to the background was
    /// never left for (the call cancelled at "Call Noah?", which only covers Nudge for a moment): it's forgotten, so
    /// switching apps later for something else asks nothing.
    func cameBack(now: Date = .now) {
        if let waiting = showUps.read(), !waiting.left { showUps.clear() }
        askWelcomeBack(now: now)
    }

    /// Back in Nudge: welcome back opens over Show up now when you left from it the same Nudge day and the bubble is
    /// still open on Today. Once asked it's forgotten, whatever the answer (swiping it away is Not yet). Another day it
    /// asks nothing: the bubble is answered like any other from an earlier day.
    func askWelcomeBack(now: Date = .now) {
        guard let waiting = showUps.read(), waiting.left else { return }
        guard waiting.day == NudgeDay.of(now) else {
            showUps.clear()
            return
        }
        // Read on the way back (Nudge was closed while you were away); asked once Today has read it.
        guard let board else { return }
        guard board.showUp(waiting.bubbleId) != nil else {
            showUps.clear()
            return
        }
        switch sheet {
        case nil: break
        case .showUp(let id) where id == waiting.bubbleId: break
        // Another sheet is open: you've moved on, so it asks nothing, now or later.
        default:
            showUps.clear()
            return
        }
        showUps.clear()
        sheet = .welcomeBack(waiting)
    }

    var board: TodayBoard? {
        guard case .loaded(let board) = result else { return nil }
        return board
    }

    /// Reads Today. A failed read keeps the board already showing; the next one tries again.
    func load() async {
        let settled = saved
        readsStarted += 1
        let read = readsStarted
        let moves = starMoves
        let loaded = await TodayBoard.load(from: api)
        // A newer load replaced this one (Try again, back from Settings, a new day, a save's own read): its answer is
        // the one that counts.
        guard !Task.isCancelled, read > readShown else { return }
        readShown = read
        if case .loaded = result, loaded == .failed { return }
        guard case .loaded(let board) = loaded else {
            result = loaded
            return
        }
        // Saved before this read began, so this board already has them answered, and those sent on in their new place.
        saved.subtract(settled)
        sentTo = sentTo.filter { saving.contains($0.key) || saved.contains($0.key) }
        // The stars as the server counts them, unless they've moved here since this read began, or a save that moves
        // them is still on its way: that one's own total comes with its answer, and the next read has it.
        if let stars = board.stars, moves == starMoves, unanswered == 0 {
            starTotal = stars.total
            weekStars = stars.week
        }
        serverBoard = board
        redraw()
        // A nudge answered elsewhere (another device: Did it, or Not today, which moves it to tomorrow) has left today's
        // list, the one its sheet reads: the sheet would be empty, so it closes.
        if case .nudge(let id) = sheet, board.days.first?.open.first(where: { $0.id == id })?.nudge == nil {
            sheet = nil
        }
        // A rhythm nudge's day sheet (a drop on Promise) reads the same list.
        if case .promiseDay(let id) = sheet, board.days.first?.open.first(where: { $0.id == id })?.nudge == nil {
            sheet = nil
        }
        // So does Show up now's, once its bubble has been answered or can't be shown up for.
        if case .showUp(let id) = sheet, board.showUp(id) == nil {
            sheet = nil
        }
        // And welcome back's.
        if case .welcomeBack(let waiting) = sheet, board.showUp(waiting.bubbleId) == nil {
            sheet = nil
        }
        askWelcomeBack()
    }

    /// Shows a nudge's new words, saved, before Today is read again: a read that fails keeps this board.
    func show(_ id: String, words: TodayBoard.Words) {
        // A read started before this has the old words: its answer no longer counts.
        readShown = readsStarted
        serverBoard = serverBoard?.with(id, words)
        redraw()
    }

    /// Shows a reminder ticked, or not, before it's saved, so it moves under Done (or back) at once.
    func showDone(_ id: String, _ done: Bool) {
        // A read started before this has it the old way: its answer no longer counts.
        guard var board = serverBoard else { return }
        readShown = readsStarted
        board.reminders = board.reminders.map { reminder in
            guard reminder.id == id else { return reminder }
            var changed = reminder
            changed.done = done
            return changed
        }
        serverBoard = board
        redraw()
    }

    /// The bubble `id` is on its way to another day with Not today: as it leaves Today it floats into that day's pill.
    func isSentAway(_ id: String) -> Bool { sentTo[id] != nil }

    /// The bubble `id` is still open on Today, not answered nor being answered.
    func isOnToday(_ id: String) -> Bool { board?.days.first?.open.contains { $0.id == id } == true }

    /// Shows the server's board less the bubbles answered since, and those sent to another day (Not today) already on
    /// it. A send that wasn't saved is neither saving nor saved, so it's back where it was.
    private func redraw() {
        guard let serverBoard else { return }
        let answered = saving.union(saved)
        let sent = sentTo.filter { answered.contains($0.key) }
        result = .loaded(serverBoard.moving(sent).hiding(answered.subtracting(sent.keys)))
    }

    /// Forgets the board, so the screen shows it loading again (Try again).
    func forget() { result = nil }

    /// The moment after the check-in has shown for `day` (POST /check-in/finished/seen): it and every earlier day's
    /// won't play again, on any phone. False when it didn't get through: then it plays again on a later open.
    /// The streak's full screen has shown `days` (POST /streak/seen): it ends `wentUp` on Today. False when it didn't
    /// get through; the screen only plays from the check-in's moment, which has its own seen, so it's left at that.
    @discardableResult func streakShown(_ days: Int) async -> Bool {
        guard case .noContent = try? await api.streakSeen(body: .json(.init(days: days, lostOn: nil))) else {
            return false
        }
        return true
    }

    @discardableResult func finishedShown(_ day: String) async -> Bool {
        guard case .noContent = try? await api.checkInFinishedSeen(body: .json(.init(day: day))) else { return false }
        return true
    }

    /// ＋ Promise: a new promise on the day Today's strip shows when Today is the tab showing (Tim, 2026-12-15: "the
    /// app should automatically detect if you're on a different day and default the promise to that day"); else today.
    func newPromise(onToday: Bool) {
        sheet = .card(.new([], day: startDay(onToday: onToday)))
    }

    /// The day a new promise or reminder starts on: the one Today's strip shows when Today is the tab showing, else
    /// nil (today). The empty screen (no friends, nothing open) shows today, whatever day the strip was on before it.
    func startDay(onToday: Bool) -> String? {
        let days = board?.days.map(\.date) ?? []
        return onToday && board?.asksForAFriend == false ? shownDay.flatMap { days.contains($0) ? $0 : nil } : nil
    }

    /// Shows a pill, which goes by itself when Undo's 6 s are up, or after `shownFor` (or when another takes its place).
    /// It shows on the tab showing, or for a saved answer, the tab where its save started.
    func show(_ kind: Pill.Kind, undo: Undo? = nil, shownFor: Duration = NudgeMotion.undoWindow) {
        let shown = Pill(id: undo?.changeId ?? UUID().uuidString, kind: kind, undo: undo, tab: answerTab ?? tab)
        pill = shown
        pillsShown += 1
        Task {
            try? await clock.sleep(for: shownFor)
            if pill?.id == shown.id { pill = nil }
        }
    }

    /// Already showed up: stars, the bonus if earned, and Undo. "I went anyway" sends only Sam's id.
    /// - Parameter now: for tests; else the time the save lands, which a Try again can make much later.
    func keep(_ promise: PromiseItem, friendIds: [String]? = nil, now: Date? = nil) async {
        let actionId = UUID().uuidString
        let named = promise.friends.filter { friendIds?.contains($0.id) ?? ($0.state == "open") }.map {
            plainName($0.shortName)
        }
        let names = named.isEmpty ? promise.friends.map { plainName($0.shortName) } : named
        // The header's stars move at once by what the bubble shows (when the total is known), on whichever day it's
        // kept from; the answer then says the real total.
        let shown = board?.days.lazy.compactMap { $0.open.first(where: { $0.id == promise.id })?.stars }.first ?? 0
        starMoves += 1
        let move = starMoves
        // The server allows Undo for 10 s from the keep itself; one saved later on Try again shows no Undo it would refuse.
        let started = ContinuousClock.now
        // The bubble leaves Today unless friends not in `friendIds` are still on it ("I went anyway" keeps Priya's part).
        let leaves = friendIds.map { ids in promise.openFriends.allSatisfy { ids.contains($0.id) } } ?? true
        // Retried on its own key when only some friends' parts are kept: Priya's keep doesn't drop Sam's "went anyway".
        let key = friendIds.map { "\(promise.id)/\($0.sorted().joined(separator: ","))" } ?? promise.id
        moment = Moment(bubbleId: promise.id, kind: .done(stars: shown), counted: starTotal != nil)
        let moved = starTotal == nil ? 0 : shown
        await save("Keep", hiding: leaves ? promise.id : nil, bubble: key, stars: moved) {
            [api] in
            await PromiseCalls.keep(api, id: promise.id, actionId: actionId, friendIds: friendIds)
        } then: { [weak self] kept in
            guard let self else { return }
            let done: Pill.Kind =
                promise.isForYourself
                ? .done(
                    nil, promise.text, stars: kept.stars, keptYourWord: kept.keptYourWord,
                    noStars: Self.noStars(kept.noneBecause, names: ""), weekFull: kept.weekFull)
                : .done(
                    promise.countsAs, PromiseItem.joined(names), stars: kept.stars, keptYourWord: kept.keptYourWord,
                    noStars: Self.noStars(kept.noneBecause, names: PromiseItem.joined(names)), weekFull: kept.weekFull)
            // Only the newest save's total counts: answers can arrive out of order.
            let newest = move == self.starMoves
            if newest { self.starTotal = kept.starTotal }
            // The week moved by what the bubble showed; it paid what it paid (a ★80 can pay +30 at the limit). Every
            // answer settles its own part, in any order.
            self.weekStars = self.weekStars.map { $0 - moved + kept.stars + kept.keptYourWord }
            if kept.keptYourWord > 0 {
                self.moment = Moment(
                    bubbleId: promise.id, kind: .keptYourWord(kept.keptYourWord), counted: newest)
            }
            self.show(
                done, undo: Self.undo(promise.id, kept.changeId, stars: kept.stars + kept.keptYourWord, since: started))
            self.showRenewed(kept.renewed, stillWant: kept.stillWant)
            // Done early with a ping still to come (spec 7): "It still pings you at 6 PM", once a sheet that's up
            // (We met up's "Anything to remember?") closes.
            if leaves, let reminder = promise.reminder, reminder.on, let ping = reminder.pingToCome(now: now ?? .now) {
                let ask = TodaySheet.keepReminder(reminder, ping, promiseId: promise.id)
                if self.sheet == nil { self.sheet = ask } else { self.nextSheet = ask }
            }
        }
    }

    /// Call it off: free before its day, broken on it (the sheet asked first). Answers whether it was saved, so the
    /// screen can ask "Still want to…?".
    @discardableResult
    func callOff(_ promise: PromiseItem, onItsDay: Bool) async -> Bool {
        let actionId = UUID().uuidString
        let started = ContinuousClock.now
        return await save("Call off", hiding: promise.id) { [api] in
            await PromiseCalls.callOff(api, id: promise.id, actionId: actionId, onItsDay: onItsDay)
        } then: { [weak self] changeId in
            guard let self else { return }
            self.show(
                .note("Called off", detail: promise.line), undo: Self.undo(promise.id, changeId, since: started))
            // Saved, even on a later Try again: "Still want to?".
            // Only if nothing else has opened since: a slow save never replaces a card being edited.
            if self.sheet == nil { self.sheet = .stillWant(promise) }
        }
    }

    /// Call it off, from the card or a drop: before its day it's free and goes at once; on its day it would count as
    /// broken, so it asks first.
    func startCallOff(_ promise: PromiseItem, today: String) {
        if promise.day == today {
            sheet = .cantMakeIt(promise)
        } else {
            sheet = nil
            Task { await callOff(promise, onItsDay: false) }
        }
    }

    /// Promise, in one tap (specs/011-one-tap-promise): the nudge becomes your promise for `day` with its own words,
    /// details and kind, and stays where it is on the board, now a promise. The pill offers Add a time.
    func promise(_ nudge: TodayBoard.Item, on day: String, today: String) async {
        guard promising.insert(nudge.id).inserted else { return }
        defer { promising.remove(nudge.id) }
        // A change from its sheet still out goes first; the promise takes the words as the sheet shows them, saved or
        // not (one that couldn't be saved isn't lost).
        let edits = inPlace[nudge.id]
        if let edits { await edits.settle() }
        let nudge = board?.item(nudge.id) ?? nudge
        let words = edits?.shown
        // A nudge from an earlier day still on Today is promised for today: the server refuses a day gone by.
        let day = max(day, today)
        let fields = PromiseCalls.Fields(
            text: words?.text ?? nudge.title, details: words?.details ?? nudge.nudge?.details ?? "",
            countsAs: words?.countsAs ?? nudge.editableCountsAs, day: day, time: nil, place: "",
            friendIds: nudge.friends.map(\.id))
        // Only a rhythm nudge's pill says so; any other offers Add a time, even one that also renews a rhythm.
        let renews = nudge.kind == .rhythm
        let actionId = UUID().uuidString
        let started = ContinuousClock.now
        await save("Promise", hiding: nil, bubble: nudge.id) { [api] in
            await NudgeCalls.promise(api, id: nudge.id, actionId: actionId, fields)
        } then: { [weak self] answer in
            // As the server holds it: a promise made by an earlier try whose answer was lost keeps its own day and
            // bonus, and Add a time opens it before Today reads again. The rhythm it renews is the nudge's (only
            // Today's list says).
            var made = answer.promise
            made.renewsRhythmFor = nudge.renewsRhythmFor
            // The nudge's changes went into the promise: its own sheet starts afresh.
            self?.dropEdits(of: nudge.id)
            self?.promised = made
            // Undo gives back the same nudge (specs/011-one-tap-promise, I3), while the server still would.
            self?.show(
                .promised(Self.promisedFor(made.day, today: today), bubbleId: nudge.id, renewsRhythm: renews),
                undo: answer.changeId.flatMap { Self.undo(nudge.id, $0, since: started) })
        }
    }

    /// A sheet a drop opens once the bubble has floated home: unless a sheet opened meanwhile or the bubble left
    /// Today; the day row only while it's still a nudge (a reload may have made it a promise).
    func openAfterDrop(_ sheet: TodaySheet, for id: String) {
        guard self.sheet == nil, let item = board?.days.first?.open.first(where: { $0.id == id }) else { return }
        if case .promiseDay = sheet, item.nudge == nil { return }
        self.sheet = sheet
    }

    /// "today", "tomorrow", "Thu 17" in the week ahead, then "Mon, Dec 28": the day words of the promised pill.
    static func promisedFor(_ day: String, today: String) -> String {
        if day == today { return "today" }
        if day == LocalDay.adding(1, to: today) { return "tomorrow" }
        if day <= LocalDay.adding(6, to: today) { return LocalDay.words(day, .dateTime.weekday(.abbreviated).day()) }
        return LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// Add a time, from the promised pill: the promise's own sheet with the time wheel open. The pill goes, and its
    /// Undo with it: a saved time is a later change the server's Undo would refuse.
    func addTime(_ bubbleId: String) {
        pill = nil
        // Today's copy once it has read the promise again; until then (or if that read failed), the one just saved.
        let onToday = board?.days.lazy.compactMap { $0.open.first { $0.id == bubbleId }?.promise }.first
        guard let promise = onToday ?? promised.flatMap({ $0.id == bubbleId ? $0 : nil }) else { return }
        sheet = .addTime(promise)
    }

    /// Skip a nudge: no, for good, at no cost. Undo puts it back.
    func skip(_ nudge: PromiseItem) async {
        let actionId = UUID().uuidString
        let started = ContinuousClock.now
        await save("Skip", hiding: nudge.id) { [api] in
            await NudgeCalls.skip(api, id: nudge.id, actionId: actionId)
        } then: { [weak self] changeId in
            self?.show(.note("Skipped", detail: nudge.text), undo: Self.undo(nudge.id, changeId, since: started))
        }
    }

    /// Not today: a rhythm nudge goes to tomorrow's board, and is there, with its friend in tomorrow's pill, at once.
    /// Undo brings it back to today's.
    func notToday(_ nudge: PromiseItem) async {
        let actionId = UUID().uuidString
        let started = ContinuousClock.now
        await save("Not today", hiding: nudge.id, toTomorrow: true) { [api] in
            await NudgeCalls.notToday(api, id: nudge.id, actionId: actionId)
        } then: { [weak self] changeId in
            self?.show(
                .note("Not today · back tomorrow", detail: nudge.text),
                undo: Self.undo(nudge.id, changeId, since: started))
        }
    }

    /// Undo for a change started at `started`, unless the server would refuse it by now: it allows 10 s from the change
    /// itself, which one saved late on Try again is past.
    static func undo(
        _ bubbleId: String, _ changeId: String, stars: Int = 0, since started: ContinuousClock.Instant
    ) -> Undo? {
        started.duration(to: .now) < .seconds(10) - NudgeMotion.undoWindow
            ? Undo(bubbleId: bubbleId, changeId: changeId, stars: stars) : nil
    }

    /// "Sam cancelled", on its day: no cost. Answers whether it was saved, so the screen can offer another day.
    @discardableResult
    func friendCancelled(_ promise: PromiseItem, friend: PromiseItem.Friend) async -> Bool {
        // The bubble leaves Today only when Sam was the last one still on it.
        let last = promise.openFriends.map(\.id) == [friend.id]
        // Each friend's part is its own save: Priya's going through doesn't drop Sam's waiting for Try again.
        return await save("Friend cancelled", hiding: last ? promise.id : nil, bubble: "\(promise.id)/\(friend.id)") {
            [api] in
            await PromiseCalls.friendCancelled(api, id: promise.id, friendId: friend.id)
        } then: { [weak self] _ in
            // Saved, even on a later Try again: "Sam can't make it. Another day?".
            if let self, self.sheet == nil { self.sheet = .newDay(promise, cancelled: friend) }
        }
    }

    /// Pick a new day: a new promise that makes up for this one.
    func newDay(_ promise: PromiseItem, day: String) async {
        let newId = UUID().uuidString
        await save("New day", hiding: nil) { [api] in
            await PromiseCalls.newDay(api, id: promise.id, newId: newId, day: day)
        } then: { [weak self] _ in
            guard let self else { return }
            let when = LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
            // The new promise is for the friends whose part didn't happen, not always all of them: its words only.
            self.show(.note("Promised for \(when)", detail: promise.text))
        }
    }

    /// Delete, before its day: to Settings → Recently deleted, where it can be restored for 30 days.
    func delete(_ promise: PromiseItem) async {
        await save("Delete", hiding: promise.id) { [api] in
            await PromiseCalls.delete(api, id: promise.id)
        } then: { [weak self] _ in
            self?.show(.note("Deleted", detail: "In Settings → Recently deleted for 30 days"))
        }
    }

    /// "Add Sam to it?": the friends on this card join the promise already on that day.
    func add(_ friendIds: [String], to promise: PromiseItem) async {
        let actionId = UUID().uuidString
        let before = PromiseCalls.Fields(promise)
        var after = before
        after.friendIds = Array((before.friendIds + friendIds.filter { !before.friendIds.contains($0) }).prefix(5))
        await save("Add to it", hiding: nil, bubble: promise.id) { [api, after] in
            await PromiseCalls.change(api, id: promise.id, actionId: actionId, from: before, to: after)
        } then: { [weak self] _ in
            self?.show(.note("Added to ‘\(promise.text)’", detail: nil))
        }
    }

    /// The pill offering Undo for `bubbleId`'s change goes: a later change has made that Undo one the server refuses.
    func dropUndo(for bubbleId: String) {
        if pill?.undo?.bubbleId == bubbleId { pill = nil }
    }

    /// Undo on the pill.
    func undo(_ change: Undo) async {
        pill = nil
        undos += 1
        starMoves += 1
        // The stars it earned go back at once, and come back if the undo can't be saved.
        await save("Undo", hiding: nil, bubble: change.bubbleId, stars: -change.stars) { [api] in
            switch change.reminder {
            case .answer:
                await ReminderCalls.undo(api, id: change.bubbleId, actionId: change.changeId).map { _ in Saving.Saved()
                }
            case .delete: await ReminderCalls.restore(api, id: change.bubbleId).map { _ in Saving.Saved() }
            case .made: await ReminderCalls.forget(api, id: change.bubbleId)
            case nil: await PromiseCalls.undo(api, id: change.bubbleId, changeId: change.changeId)
            }
        } then: { [weak self] _ in
            guard let self else { return }
            // Undone, a call-off's "Still want to?", new day or "It still pings you…" no longer applies.
            if self.nextSheet?.promiseId == change.bubbleId { self.nextSheet = nil }
            if self.sheet?.promiseId == change.bubbleId { self.sheet = nil }
            // Its reminder, marked done with it, comes back too: now, or once its done is saved.
            if change.reminder == nil, var done = self.remindersDoneWith[change.bubbleId] {
                if done.saved {
                    self.remindersDoneWith[change.bubbleId] = nil
                    self.undoReminder(done, of: change.bubbleId)
                } else if self.retries.contains(where: { $0.bubble == "\(change.bubbleId)/reminder-done" }) {
                    self.dropReminderDone(of: change.bubbleId)
                } else {
                    done.promiseUndone = true
                    self.remindersDoneWith[change.bubbleId] = done
                }
            }
        }
    }

    /// A promise's reminder done that couldn't get through, its promise undone meanwhile: Try again won't send it, as
    /// the reminder's own undo (10 seconds) would be too late by then.
    private func dropReminderDone(of promiseId: String) {
        retries.removeAll { $0.bubble == "\(promiseId)/reminder-done" }
        remindersDoneWith[promiseId] = nil
    }

    /// Brings back a promise's reminder marked done with it.
    private func undoReminder(_ done: ReminderDoneWith, of promiseId: String) {
        Task {
            await save("Undo", hiding: nil, bubble: "\(promiseId)/reminder-done") { [api] in
                await ReminderCalls.undo(api, id: done.reminderId, actionId: done.actionId)
            } then: { _ in
            }
        }
    }

    /// "Mark it done too" on a promise just done: no more pings, with no pill of its own, so the promise's Done pill
    /// and its Undo stay; that Undo brings the reminder back too.
    func markDone(_ reminder: ReminderItem, of promiseId: String) async {
        let actionId = UUID().uuidString
        remindersDoneWith[promiseId] = .init(reminderId: reminder.id, actionId: actionId)
        let saved = await save("Reminder done", hiding: nil, bubble: "\(promiseId)/reminder-done") { [api] in
            await ReminderCalls.done(api, id: reminder.id, actionId: actionId, withPromise: true)
        } then: { [weak self] _ in
            guard let self, var done = self.remindersDoneWith[promiseId], done.actionId == actionId else { return }
            if done.promiseUndone {
                self.remindersDoneWith[promiseId] = nil
                self.undoReminder(done, of: promiseId)
            } else {
                done.saved = true
                self.remindersDoneWith[promiseId] = done
            }
        }
        // Undone while it was out, and it couldn't get through.
        if !saved, let done = remindersDoneWith[promiseId], done.actionId == actionId, done.promiseUndone {
            dropReminderDone(of: promiseId)
        }
    }

    /// "Couldn't save · Try again": every save that didn't get through, sent again.
    func tryAgain() async {
        let waiting = retries
        retries = []
        pill = nil
        for retry in waiting { await retry.send() }
        // Some still couldn't get through: Try again stays on offer.
        if let words = retries.lazy.compactMap(\.words).first {
            show(.couldntSaveChange(words))
        } else if !retries.isEmpty {
            show(.couldntSave)
        }
    }

    /// A sheet's change that couldn't get through once its sheet had closed: the pill says so, and Try again sends it.
    func couldntSave(_ edits: InPlaceEdits, of id: String) {
        retries.removeAll { $0.bubble == id && $0.words != nil }
        retries.append(
            (
                id, edits.shown.text,
                {
                    edits.tryAgain()
                    await edits.settle()
                }
            ))
        show(.couldntSaveChange(edits.shown.text))
    }

    /// A roll, or a promise made from the nudge, takes its words from here: a sheet's change waiting to be tried again
    /// would put the old ones back.
    func dropEdits(of id: String) {
        inPlace[id] = nil
        retries.removeAll { $0.bubble == id && $0.words != nil }
    }

    /// Sends one save for `bubble` (the one `hiding`, unless said). The bubble `hiding` leaves Today at once; once
    /// saved, `then` shows its pill and Today is read again. If the server says no, Today is read again (it knows best)
    /// and the pill says why. If it never answers, the bubble comes back, with "Couldn't save · Try again", which
    /// resends the very same save. Saves can overlap: each puts back only its own bubble, and a newer answer for a
    /// bubble drops an older one still waiting for Try again.
    /// `stars` moves the header's total at once, by this save's own amount, and back if it's refused or can't be
    /// saved (not for an answer that couldn't be read, which may well have saved); Try again moves it again.
    /// `ifFailed` puts back what the caller showed at once, for a save that got no answer; a refused one shows Today as
    /// read again. `toTomorrow` (Not today): the bubble `hiding` shows on tomorrow's board and in its pill while it
    /// saves.
    @discardableResult
    func save<Value: Sendable>(
        _ name: String, hiding: String?, toTomorrow: Bool = false, bubble: String? = nil, stars: Int = 0,
        ifFailed: (() -> Void)? = nil,
        _ attempt: @escaping @Sendable () async -> Saving.Answer<Value>, then: @escaping (Value) -> Void
    ) async -> Bool {
        let startedOn = tab
        // Sent to tomorrow (Not today), it shows there while it saves; tomorrow as the board has it now, also on Try
        // again after 3 AM. Any other answer hides it, also one sent to tomorrow before.
        let wasSentTo = hiding.flatMap { sentTo[$0] }
        if let hiding { sentTo[hiding] = toTomorrow ? board?.days.dropFirst().first?.date : nil }
        if let hiding {
            let wasOnToday = board?.days.first?.open.contains { $0.id == hiding } == true
            saving.insert(hiding)
            redraw()
            if wasOnToday, board?.days.first?.open.isEmpty == true {
                clears += 1
                clearing = true
            }
        }
        moveStars(by: stars)
        // A change from the bubble's sheet goes first, so an answer never arrives before the words it was given.
        if let key = bubble ?? hiding, let edits = inPlace[String(key.prefix { $0 != "/" })] { await edits.settle() }
        // The pill showing stays until this save has one of its own, so a call-off's Undo outlasts Pick a new day.
        unanswered += 1
        let answer = await Saving.send(name, pause: retryPause, clock: clock, attempt)
        unanswered -= 1
        if let hiding {
            saving.remove(hiding)
            // Not saved: back where it was before this answer. A Not today that failed sends nothing to tomorrow
            // later; another answer that failed leaves a nudge already sent there on tomorrow.
            if case .saved = answer {} else { sentTo[hiding] = wasSentTo }
        }
        // In the same turn as `then` below, which sets the answer's pill and moments.
        if unanswered == 0 { clearing = false }
        switch answer {
        case .saved(let value):
            if let hiding { saved.insert(hiding) }
            // A newer answer for the same bubble has gone through: an older one waiting for Try again is stale.
            if let key = bubble ?? hiding { retries.removeAll { $0.bubble == key } }
            // Its pill shows where the save started. One that couldn't save shows on the tab showing (below), so
            // Try again is always in sight.
            answerTab = startedOn
            then(value)
            answerTab = nil
            await load()
            // Not waited for, so a slow Coming up read never holds back the next save on Try again.
            if let afterSave { Task { await afterSave() } }
            return true
        case .refused(let reason):
            if reason != Saving.unreadable { moveStars(by: -stars) }
            redraw()
            await load()
            // An answer the phone couldn't read may well have saved: Today, read again, shows which, and Coming up
            // reads again too, where a promise for a later day shows.
            if reason == Saving.unreadable, let afterSave { Task { await afterSave() } }
            if reason != Saving.unreadable { show(.note("Couldn't save that", detail: Self.why(reason))) }
            return false
        case .failed:
            moveStars(by: -stars)
            ifFailed?()
            redraw()
            retries.append(
                (
                    bubble ?? hiding, nil,
                    { [weak self] in
                        await self?.save(
                            name, hiding: hiding, toTomorrow: toTomorrow, bubble: bubble, stars: stars,
                            ifFailed: ifFailed, attempt, then: then)
                    }
                ))
            show(.couldntSave)
            return false
        }
    }

    /// Moves the header's stars, and this week's, when they're known.
    private func moveStars(by stars: Int) {
        guard stars != 0 else { return }
        if let total = starTotal { starTotal = max(0, total + stars) }
        if let week = weekStars { weekStars = max(0, week + stars) }
    }

    /// The done pill's second line when nothing was added, from the server's reason; the app never explains the math
    /// beyond this (Tim, 2026-12-15).
    static func noStars(_ because: String?, names: String) -> String? {
        switch because {
        case "friend_today": "Already got stars for \(names) today"
        // The server sends this for the 30-a-day cap and for the same words twice: words true for both.
        case "yourself_today": "No more stars for this today"
        case "week_full": "Full week of stars"
        default: nil
        }
    }

    /// The server's reason, in words.
    private static func why(_ reason: String) -> String? {
        switch reason {
        case "not_open": "It was already answered."
        case "no_ping": "Every reminder time has passed. Add a later one first."
        case "too_late": "Too late to undo."
        case "not_its_day": "That's only for its day."
        case "would_break": "It's its day now, so calling it off would break it."
        case "nothing_to_make_up": "There's nothing to make up for."
        case "on_its_day", "in_check_in": "It's its day now, so it can't be deleted."
        case "due_today": "It's due today, so it can't wait."
        case "not_skippable", "not_rhythm": "That isn't an answer for this one."
        default: nil
        }
    }
}

/// The sheets HomeView shows for Today's store, one at a time; setting another swaps it in place.
enum TodaySheet {
    case card(PromiseSheet.Mode)
    /// On its day: calling it off counts as broken, so it asks first.
    case cantMakeIt(PromiseItem)
    /// Right after a call-off: Pick a new day, Remind me or Skip.
    case stillWant(PromiseItem)
    /// After another catch-up renewed a rhythm nudge in your own words: Make it a promise, Remind me or Skip.
    case stillWantNudge(StillWantNudge)
    /// The stars chip: this week against 800, and what each kind is worth.
    case stars
    /// The streak chip: this month's days, never miss twice, the best and the next milestone.
    case streak
    /// Pick a new day, after a call-off or after "Sam cancelled" (`cancelled`).
    case newDay(PromiseItem, cancelled: PromiseItem.Friend?)
    /// A nudge's details sheet, by the bubble's id: it reads the bubble from the board, so a reroll shows in place.
    case nudge(String)
    /// Show up now on a nudge or a promise, by the bubble's id (spec F6): one sheet, its part by the bubble's kind.
    case showUp(String)
    /// Back from Messages, a call or Directions: how did it go?
    case welcomeBack(WaitingShowUp)
    /// After a done on a Text, Call or Meet up from Show up now: anything to remember about them?
    case remember(RememberAsk)
    /// The promise's card with its time wheel open: Add a time on the promised pill.
    case addTime(PromiseItem)
    /// A rhythm nudge dropped on Promise: its PROMISE FOR row, by the bubble's id.
    case promiseDay(String)
    /// The reminder card, new: for a friend or Just me (nil), starting on `day` (nil for today). From Remind me instead,
    /// with the nudge's words and the nudge it answers.
    case reminder(friendId: String?, day: String?, what: String = "", details: String = "", fromBubbleId: String? = nil)
    /// A reminder ticked with a ping still to come: "It still pings you Fri at 9 AM". `promiseId`: its promise was
    /// just done, so the reminder is the promise's (spec 7).
    case keepReminder(ReminderItem, ReminderItem.Ping, promiseId: String? = nil)
    /// A reminder's card, to change it: a row tapped in the tray, or Edit in its menu. From the tray's words, with what
    /// was typed there; from its time or who, on that picker.
    case editReminder(ReminderItem, what: String? = nil, page: ReminderPage? = nil)

    /// How tall: every sheet on Today is as tall as what's on it; a promise's, new or not, keeps the rest a swipe up
    /// away (frames Sheet/details · promise and Sheet/new-promise), Pick a new day fits its seven days (full height
    /// once "Another date…" shows the month), and a nudge's fields and four answers (frame Sheet/details · rhythm nudge).
    var height: NudgeSheetHeight { .fit }

    /// The promise a question after an answer is about; nil for the card.
    var promiseId: String? {
        switch self {
        case .card, .addTime, .nudge, .promiseDay, .showUp, .welcomeBack, .remember, .stillWantNudge, .stars, .streak,
            .reminder, .editReminder:
            nil
        case .keepReminder(_, _, let promiseId): promiseId
        case .cantMakeIt(let promise), .stillWant(let promise), .newDay(let promise, _): promise.id
        }
    }

    /// The bubble whose words, day and details this sheet changes in place.
    var editing: String? {
        switch self {
        case .card(.edit(let promise)), .addTime(let promise): promise.id
        case .nudge(let id): id
        default: nil
        }
    }

    /// Tells one sheet from another, so a new one starts afresh.
    var id: String {
        switch self {
        case .card(let mode): "card-\(mode.id)"
        case .addTime(let promise): "card-\(promise.id)"
        case .cantMakeIt(let promise): "cant-\(promise.id)"
        case .stillWant(let promise): "still-\(promise.id)"
        case .newDay(let promise, _): "new-day-\(promise.id)"
        case .nudge(let id): "nudge-\(id)"
        case .promiseDay(let id): "promise-day-\(id)"
        case .stars: "stars"
        case .streak: "streak"
        case .showUp(let id): "show-up-\(id)"
        case .welcomeBack(let waiting): "welcome-back-\(waiting.bubbleId)"
        case .remember(let ask): "remember-\(ask.bubbleId)"
        case .stillWantNudge(let asked): "still-nudge-\(asked.bubbleId)"
        case .reminder: "reminder-new"
        case .keepReminder(let reminder, _, _): "keep-reminder-\(reminder.id)"
        case .editReminder(let reminder, _, _): "reminder-\(reminder.id)"
        }
    }
}

extension TodayBoard {
    /// The board with bubbles sent to another day (Not today), by id and that day's date, already there: off the day
    /// they were on, after what's on their new day (a later day's board is its promises, then these), and their friends
    /// in its pill and total, as the server counts them there. One the server already has there stays as it is; the
    /// day it left keeps its counts until the next read, as with any answer.
    func moving(_ sent: [String: String]) -> TodayBoard {
        var board = self
        for (id, date) in sent {
            guard let to = board.days.firstIndex(where: { $0.date == date }),
                !board.days[to].open.contains(where: { $0.id == id }),
                let item = board.days.lazy.flatMap(\.open).first(where: { $0.id == id })
            else { continue }
            board.days = board.days.map { day in
                day.date == date ? day.adding(item) : day.without(id)
            }
        }
        return board
    }

    /// The board without some bubbles: answered, they leave at once. The strip's counts wait for the next read.
    func hiding(_ ids: Set<String>) -> TodayBoard {
        var board = self
        board.days = days.map { day in
            Day(
                date: day.date, name: day.name, open: day.open.filter { !ids.contains($0.id) }, faces: day.faces,
                done: day.done, total: day.total)
        }
        // A reminder ticked, moved or deleted leaves the tray the same way.
        board.reminders = reminders.filter { !ids.contains($0.id) }
        return board
    }
}
