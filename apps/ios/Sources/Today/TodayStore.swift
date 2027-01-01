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
        /// The line under "Deleted".
        static let deletedTo = "In Settings → Recently deleted for 30 days"

        enum Kind: Equatable {
            /// The done pill: the kind and the friends' names. `noStars` is
            /// the second line saying why nothing was added ("Already got stars for Noah today"); `weekFull` on the one
            /// that reached the week's 800, which brings "Full week ★" under it.
            case done(CountsAs, String, stars: Int, keptYourWord: Int, noStars: String? = nil, weekFull: Bool = false)
            /// What you changed: "Called off" over "Basketball with Sam", on one line however long. A `sentence` of the
            /// app's own ("Pick a later one") shows whole instead.
            case note(String, detail: String?, sentence: Bool = false)
            /// A save that didn't get through; tapping it tries again.
            case couldntSave
            /// A change from a sheet that didn't get through after the sheet closed: "Couldn't save your change" over
            /// its words; tapping it tries again (specs/013-edit-in-place).
            case couldntSaveChange(String)
            /// "Caught up with Noah · next due Dec 16", after the done pill (board "F5 done pills", DECIDED).
            case renewed(String)
            /// A nudge promised in one tap: "Promised for today · Add a time" (board "Exploring · one-tap promise",
            /// DECIDED 2026-12-15).
            case promised(String, bubbleId: String)
            /// The server's no to a change of yours: "Couldn't save “Coffee with Leo”" and why. It stays until you
            /// close it (specs/020-offline, "Saving"). `next`: there's another after it.
            case refused(String?, why: String?, next: Bool)
            /// Several: tap for each.
            case refusedSeveral(Int)
        }

        let id: String
        let kind: Kind
        /// What Undo takes back; nil when there's nothing to undo.
        fileprivate(set) var undo: Undo?
        /// The tab it shows on, the one it was raised on: Today's under its strip, another's over that tab (Tim,
        /// 2026-12-16: a done pill shouldn't follow you to Coming up and Friends).
        let tab: TabBar.Tab

        /// Until you close it.
        var stays: Bool {
            switch kind {
            case .refused, .refusedSeveral: true
            default: false
            }
        }
    }

    /// A change Undo can take back for 6 s (the server allows 10).
    struct Undo: Equatable {
        /// What's changed: a bubble, or a reminder's (by its id).
        let bubbleId: String
        /// The change's id, or a reminder answer's action id.
        let changeId: String
        /// The stars it earned, which Undo takes back (0 for a change that earned none).
        var stars = 0
        /// A reminder's, and which: its answer (done, New day), its move from its row, its delete, or its making (Remind
        /// me).
        var reminder: ReminderUndo?
        /// The repeat Stop repeating ended, which Undo starts again.
        var regularId: String?
        /// The nudge a kept promise answered too ("Yes, that was it"), which comes back with it.
        var nudge: Nudge?
        /// Not saved yet: `changeId` is the id of the change waiting on this phone.
        var waiting = false

        struct Nudge: Equatable {
            let id: String
            let changeId: String
        }
    }

    /// `promised`: a promise made from its question, whose Undo also brings back the reminder it replaced.
    enum ReminderUndo: Equatable { case done, newDay, moved, delete, made, promised }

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
        /// The friends it was done with, who light up where the bubble was: only Sam, when only Sam's part was kept.
        var friends: [TodayBoard.Friend] = []
    }

    private(set) var result: TodayBoard.Result?
    /// The day of a saved copy too old to show ("2026-12-22"), for "Last updated Tue Dec 22".
    private(set) var lastReadOn: String?
    var pill: Pill? { passingPill ?? refusedPill }
    /// One that goes by itself.
    private var passingPill: Pill?
    /// The server's no to changes of yours, until you've closed each.
    let refused: UnsentList<RefusedChange>
    /// Tapped, so they show one by one.
    private var refusedOpen = false
    /// The promise a one-tap Promise just made, for Add a time before Today has read it again.
    private var promised: PromiseItem?
    /// Nudges being promised now: a second tap before the answer does nothing.
    private var promising: Set<String> = []
    /// Nudges promised for today since Today was last read: each shows as a promise where it sits, with its card once
    /// the server has made it.
    private var turning: [String: (sent: PromiseCalls.Fields, made: PromiseItem?)] = [:]
    /// The day Today's strip shows, the server's date; nil for today.
    var shownDay: String?
    private(set) var moment: Moment?
    /// Your stars, the header's chip: from Today, and from each answer that pays some; nil until one has said.
    private(set) var starTotal: Int?
    /// This week's stars (Monday 3 AM to Monday 3 AM), from Today; nil until it has said.
    private(set) var weekStars: Int?
    /// The most stars a week pays, from Today; nil until it has said.
    private(set) var weekLimit: Int?
    /// The stars chip shows the week against its limit ("370 / 400") within this many of it (specs/008-stars-streak).
    static let weekShownWithin = 50
    /// The week for the stars chip, with no stars flying.
    var chipWeek: (stars: Int, limit: Int)? { Self.chipWeek(weekStars, limit: weekLimit, flying: 0) }

    /// The week for the stars chip: `week` without the stars still flying to it, near the limit and never past it
    /// (even while a done is on its way); nil for the total.
    static func chipWeek(_ week: Int?, limit: Int?, flying: Int) -> (stars: Int, limit: Int)? {
        guard let week, let limit, week - flying >= limit - weekShownWithin else { return nil }
        return (min(week - flying, limit), limit)
    }
    /// Saves that moved the stars, numbered as they start, so an older answer's total arriving late is ignored.
    private var starMoves = 0
    /// Runs after every save that went through, once Today has been read again: Coming up reads again too.
    var afterSave: (() async -> Void)?
    /// Runs once a promise is made: its notifications are on for everyone (specs/012-reminders, decision 7). HomeView
    /// asks iOS's question; a store with nothing set asks nothing.
    var askToNotify: () -> Void = {}
    /// The promises after today that Coming up has.
    var comingUpPromises: () -> [PromiseItem] = { [] }
    /// Who has a promise on each day after today, as Coming up last read it.
    var promisedAhead: () -> [(day: String, friendIds: [String])] = { [] }
    /// The sheet that's open over Today or Friends: a promise's card, or a question after an answer. HomeView shows it.
    var sheet: TodaySheet? {
        didSet {
            if sheet != nil {
                closing = nil
                if oldValue == nil { opening += 1 }
            } else if let oldValue {
                closing = Closing(sheet: oldValue, board: board, edits: oldValue.editing.flatMap { inPlace[$0] })
            }
            // A sheet's changes in place go as it closes, or as another sheet takes its place.
            if let id = oldValue?.editing, id != sheet?.editing { closeCard(id) }
            // "Move Gym to 7 PM?" closed with no answer: the changes go.
            if case .changeRepeat(let promise, _) = oldValue { inPlace[promise.id]?.drop() }
            if let id = sheet?.editing { inPlace[id]?.reopen() }
            // Any sheet but the question's own day picker, or what its answer asks first, moves on from it.
            switch sheet {
            case nil, .askedDay, .alreadyPromised: break
            default: endQuestion()
            }
        }
    }
    /// The sheet that closed last, with the board and the changes it showed. It keeps them while it slides away, as an
    /// answer takes its bubble off Today at once.
    private var closing: Closing?
    private struct Closing {
        let sheet: TodaySheet
        let board: TodayBoard?
        let edits: InPlaceEdits?
    }
    /// What the sheet on screen shows: the open one, or the one sliding away.
    var sheetShown: TodaySheet? { sheet ?? closing?.sheet }
    /// Which opening of it this is: opened again while it still slides away, a sheet starts afresh.
    private var opening = 0
    var sheetShownId: String? { sheetShown.map { "\($0.id)-\(opening)" } }
    /// The board that sheet reads.
    var sheetBoard: TodayBoard? { closing == nil ? board : closing?.board }
    /// The changes it shows for a bubble.
    func sheetEdits(_ id: String) -> InPlaceEdits? {
        if let closing, closing.sheet.editing == id { closing.edits } else { inPlace[id] }
    }
    /// The question a new reminder just raised, with its faint bubble (`PromiseQuestion.swift`).
    var question: PromiseQuestion?
    /// A promise just made for tomorrow from its question: its bubble floats into tomorrow's pill.
    var flying: String?
    /// Reminders ticked, or brought back, that the server doesn't have yet: Today shows each as last swiped.
    var answering: [String: ReminderAnswer] = [:]
    /// Each reminder's latest turn, answered or not (`takeTurn`).
    var line: [String: ReminderTurn] = [:]
    /// Each reminder's Undo on its way, until Today shows what it put back: whether it was saved.
    private(set) var undosOnTheirWay: [String: Task<Bool, Never>] = [:]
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
    private let lastUpdated: LastUpdated
    let clock: any Clock<Duration>
    let retryPause: Duration
    /// The saves behind "Couldn't save · Try again", each sent again with the same ids; `words` for a sheet's change.
    private var retries: [(bubble: String?, words: String?, send: () async -> Void)] = []
    /// Those Try again is sending, still to go out.
    private var resending: [(bubble: String?, words: String?, send: () async -> Void)] = []
    /// The Skips of nudges a kept promise answered that are still out, by the promise's change: each gives back the
    /// Skip's change, or nil when it didn't save.
    private var skipping: [String: Task<Undo.Nudge?, Never>] = [:]
    /// Each bubble's changes from its sheet, saved in the background, while it's open or a save is still out.
    var inPlace: [String: InPlaceEdits] = [:]
    /// What Coming up last said of each repeat, for its question's words.
    var repeats: [String: PromiseCalls.RepeatDates] = [:]
    /// Each promise's reminder as a save this run answered it (a switch, its pings, a move), for a promise past
    /// Today's 7 days, where no Today read brings it. A promise's card clears its own when it opens.
    var promiseReminders: [String: ReminderItem] = [:]
    /// Reads started, and the latest one whose answer is showing: an older read that finishes late is ignored.
    private var readsStarted = 0
    private var readShown = 0
    /// Today as the server last sent it. What shows is this less the bubbles answered since: those still being saved,
    /// and those saved but not yet on a board read since.
    private(set) var serverBoard: TodayBoard?
    private(set) var saving: Set<String> = []
    /// Times an answer given here finished today, Nudge's optional bubbles aside: the all-clear moment plays for these,
    /// not for a board read again with nothing left (a new day, another phone).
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
    /// The chat, the box, the tray, the drawer, Settings, a note or another's sheet is over the tab, which HomeView keeps
    /// up to date: a question that waited doesn't open over it.
    var covered = false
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
    /// Did it and Skip the server hasn't answered (specs/020-offline, "Saving").
    let waiting: UnsentList<WaitingChange>
    /// Of those, the ones on their way now.
    private var onTheirWay: Set<String> = []
    /// The one of them that waited and is being sent now: nothing newer goes ahead of it.
    private var goingOut: String?
    private var sendingWaiting: Task<Void, Never>?
    /// Asked to send again while that was on its way: the connection may have come back since it began.
    private var sendAgain = false
    /// A read didn't wait for all of it: Today is read again once it's answered.
    private var readTooSoon = false
    /// The stars of what's waiting, which the server's total doesn't have yet.
    private var waitingStars: Int { waitingStars(on: serverBoard) }

    /// Less those the server counted though its answer never came: their bubble isn't open on its own board.
    private func waitingStars(on board: TodayBoard?) -> Int {
        waiting.all.reduce(0) { sum, change in
            let counted =
                change.mayHaveArrived && change.bubbleId != change.id
                && board?.days.contains { $0.open.contains { $0.id == change.bubbleId } } == false
            return sum + (change.undone || counted ? 0 : change.stars)
        }
    }
    /// Reads of Today that follow an answer, still on their way.
    private var readsAfterAnswer = 0
    /// An answer, or the read after it, is on its way: what it does to the flame isn't known yet.
    var settling: Bool { unanswered > 0 || readsAfterAnswer > 0 }
    /// The board was read since you opened Nudge and since the check-in closed: the flame's full screens go by it.
    private(set) var fresh = false

    /// - Parameters:
    ///   - clock: what times the pill and the pauses between retries (a fake one in tests).
    ///   - showUps: where a Show up now that sent you out of Nudge waits for welcome back (a test's own defaults).
    ///   - waiting: your account's changes the server hasn't answered; in memory only unless given.
    ///   - refused: what the server said no to, until you've seen it; in memory only unless given.
    ///   - lastUpdated: told how each read went.
    init(
        api: Client, clock: any Clock<Duration> = ContinuousClock(), retryPause: Duration = .milliseconds(700),
        showUps: ShowUpMemory = ShowUpMemory(),
        waiting: UnsentList<WaitingChange> = UnsentList(key: "", defaults: nil),
        refused: UnsentList<RefusedChange> = UnsentList(key: "", defaults: nil),
        lastUpdated: LastUpdated = LastUpdated()
    ) {
        self.waiting = waiting
        self.refused = refused
        self.lastUpdated = lastUpdated
        self.api = api
        self.clock = clock
        self.retryPause = retryPause
        self.showUps = showUps
        // A check-in tap that paid or took back stars moves the chip at once (specs/008-stars-streak, "Each tap
        // counts"). The observer holds this store weakly, so it outlives nothing.
        NotificationCenter.default.addObserver(forName: StarsNow.moved, object: nil, queue: .main) {
            [weak self] note in
            guard let stars = note.object as? StarsNow else { return }
            MainActor.assumeIsolated { self?.checkInMoved(stars) }
        }
    }

    /// The stars as a check-in tap's answer counted them. A read that began before it doesn't overwrite them.
    func checkInMoved(_ stars: StarsNow) {
        starMoves += 1
        starTotal = stars.total + waitingStars
        weekStars = stars.week + waitingStars
    }

    /// Show up now just sent you to Messages, a call or Directions, from its sheet: welcome back asks how it went when
    /// you're back, the same Nudge day (specs/007-hold-drop, "What you can do" 3).
    func leftForShowUp(_ id: String, as kind: CountsAs? = nil, friendIds: [String]?, now: Date = .now) {
        showUps.save(WaitingShowUp(bubbleId: id, friendIds: friendIds, day: NudgeDay.of(now), kind: kind))
    }

    /// iOS didn't open it after all (a number it refuses): nothing to ask about.
    func stayedForShowUp() {
        showUps.clear()
    }

    /// What shows may no longer be so: only a read started after this makes it `fresh` again.
    func outdated() {
        fresh = false
        readShown = readsStarted
    }

    /// Nudge went to the background. Only a Show up now whose sheet is still open is waiting: one closed since (the
    /// call cancelled at "Call Noah?", say) is forgotten, so leaving Nudge later for something else asks nothing.
    func wentAway() {
        outdated()
        guard var waiting = showUps.read() else { return }
        guard case .showUp(waiting.bubbleId, _)? = sheet else {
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
        // An answer that finished in the background read Today then.
        outdated()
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
        case .showUp(let id, _) where id == waiting.bubbleId: break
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

    /// Shows Today as this phone last read it, when nothing is showing or only days that are over (specs/020-offline,
    /// "Opening"). The server's answer replaces it. False when that leaves nothing to show.
    @discardableResult func openSaved() async -> Bool {
        let today = NudgeDay.of(.now)
        func showsToday() -> Bool { board != nil && serverBoard?.days.first.map { $0.date >= today } == true }
        guard !showsToday() else { return true }
        let copy = await TodayBoard.saved(api, from: today)
        // The server answered meanwhile.
        guard !showsToday() else { return true }
        guard let copy else { return board != nil }
        guard !copy.board.days.isEmpty else {
            lastReadOn = copy.readOn
            return false
        }
        if starTotal == nil, let stars = copy.board.stars {
            starTotal = stars.total + waitingStars(on: copy.board)
            weekStars = stars.week + waitingStars(on: copy.board)
            weekLimit = stars.weekLimit
        } else if TodayBoard.isNewWeek(today, since: copy.readOn) {
            weekStars = 0
        }
        closeAnsweredSheet(on: copy.board)
        // The flame's screens wait for the server's board.
        fresh = false
        serverBoard = copy.board
        lastUpdated.opened(.today)
        redraw()
        return true
    }

    /// Reads Today, once what's waiting has been sent, or after 5 s of that on a weak signal. A failed read keeps the
    /// board already showing, or opens the saved one; the next one tries again.
    func load() async {
        await sendWaiting(upTo: .seconds(5))
        let settled = saved
        readsStarted += 1
        let read = readsStarted
        lastUpdated.started(.today)
        defer { lastUpdated.ended(.today) }
        let moves = starMoves
        let loaded = await TodayBoard.load(from: api)
        // A newer load replaced this one (Try again, back from Settings, a new day, a save's own read): its answer is
        // the one that counts.
        guard !Task.isCancelled, read > readShown else { return }
        readShown = read
        guard case .loaded(let board) = loaded else {
            // A newer read on its way says how it went itself.
            if read == readsStarted { lastUpdated.missed(.today) }
            let opened = await openSaved()
            if !opened { result = .failed }
            return
        }
        lastReadOn = nil
        lastUpdated.answered(.today)
        // Saved before this read began, so this board already has them answered.
        saved.subtract(settled)
        turning = turning.filter { $0.value.made == nil }
        // The stars as the server counts them, unless they've moved here since this read began, or a save that moves
        // them is still on its way: that one's own total comes with its answer, and the next read has it.
        if let stars = board.stars, moves == starMoves, unanswered == 0 {
            starTotal = stars.total + waitingStars(on: board)
            weekStars = stars.week + waitingStars(on: board)
        }
        if let limit = board.stars?.weekLimit { weekLimit = limit }
        fresh = true
        closeAnsweredSheet(on: board)
        // After those, so a sheet that closes keeps the board that still has its bubble.
        serverBoard = board
        redraw()
        askWelcomeBack()
    }

    /// Closes a sheet about something that isn't on `board` anymore.
    private func closeAnsweredSheet(on board: TodayBoard) {
        // A nudge answered elsewhere (Did it on another device) has left today's list, the one its sheet reads: the sheet
        // would be empty, so it closes.
        if case .nudge(let id) = sheet, board.days.first?.open.first(where: { $0.id == id })?.nudge == nil {
            sheet = nil
        }
        // So does Show up now's, once its bubble has been answered or can't be shown up for.
        if case .showUp(let id, _) = sheet, board.showUp(id) == nil {
            sheet = nil
        }
        // And welcome back's.
        if case .welcomeBack(let waiting) = sheet, board.showUp(waiting.bubbleId) == nil {
            sheet = nil
        }
        // And a question about a promise that has been answered or moved.
        if let promise = sheet?.askedAbout, !stillOpen(promise, on: board) { sheet = nil }
    }

    /// One for a day further off than Today has isn't known to have changed.
    private func stillOpen(_ promise: PromiseItem, on board: TodayBoard) -> Bool {
        // Made or changed here, and the server hasn't heard.
        if waiting.all.contains(where: { !$0.undone && ($0.made ?? $0.changed)?.id == promise.id }) { return true }
        guard let last = board.days.last?.date, promise.day <= last else { return true }
        return board.days.contains { $0.open.contains { $0.id == promise.id && $0.promise?.day == promise.day } }
    }

    /// Shows a nudge's new words, saved, before Today is read again: a read that fails keeps this board.
    func show(_ id: String, words: TodayBoard.Words) {
        // A read started before this has the old words: its answer no longer counts.
        readShown = readsStarted
        serverBoard = serverBoard?.with(id, words)
        redraw()
    }

    /// Shows a nudge as the promise the server has made of it, or gone from Today for a later day, before Today is read
    /// again: a read that fails keeps this board.
    private func show(_ made: PromiseItem, _ sent: PromiseCalls.Fields, today: String) {
        // A read started before this still has the nudge: its answer no longer counts.
        readShown = readsStarted
        // A new one goes on its own day, as Today never had it.
        if made.day <= today || serverBoard?.item(made.id) == nil {
            saved.remove(made.id)
            turning[made.id] = (sent, made)
        } else {
            saved.insert(made.id)
        }
        redraw()
    }

    /// Undone: until Today is read again, the bubble shows as it was when Today was last read.
    private func showAgain(_ id: String) {
        readShown = readsStarted
        saved.remove(id)
        turning[id] = nil
        redraw()
    }

    /// The server has a reminder ticked, or not, before Today is read again.
    func savedDone(_ id: String, _ done: Bool) {
        // A read started before this may have it the old way: its answer no longer counts.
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

    /// Its row has a reminder as its change or Undo left it, before Today is read again: a read that fails keeps this
    /// board. One that had left the tray comes back with the read, in its place.
    func savedReminder(_ reminder: ReminderItem) {
        guard var board = serverBoard, let row = board.reminders.firstIndex(where: { $0.id == reminder.id })
        else { return }
        // A read started before this may have it on the other day: its answer no longer counts.
        readShown = readsStarted
        var reminder = reminder
        // How late it is comes only with Today, and on the same day it's as late as it was.
        if reminder.day == board.reminders[row].day { reminder.daysLate = board.reminders[row].daysLate }
        board.reminders[row] = reminder
        serverBoard = board
        redraw()
    }

    /// The bubble `id` is on its way to tomorrow: as it leaves Today it floats into tomorrow's pill.
    func isSentAway(_ id: String) -> Bool { flying == id }

    /// Shows the server's board less the bubbles answered since. An answer that wasn't saved is neither saving nor saved,
    /// so its bubble is back where it was. A reminder's tick shows as last swiped, whatever a read says, until the server
    /// has it.
    func redraw() {
        guard let serverBoard else { return }
        let waits = waiting.all.filter { !$0.undone }
        var board = serverBoard
        for (id, promise) in turning {
            board = board.promising(id, promise.sent, made: promise.made)
            if let made = promise.made { board = board.adding(made) }
        }
        board = board.hiding(saving.union(saved))
        // In the order you made them, so one that's promised and then done is gone.
        for change in waits {
            if change.leaves(on: serverBoard.days.first?.date ?? "") {
                board = board.answered(change.bubbleId, doneToday: change.doneToday)
            }
            if let changed = change.changed, !saving.union(saved).contains(changed.id) {
                board = board.changing(to: changed)
            }
            if !saving.union(saved).contains(change.bubbleId) {
                board.reminders = change.shown(in: board.reminders, on: serverBoard.days.first?.date ?? "")
            }
            guard let made = change.made else { continue }
            board = board.promising(made.id, .init(made), made: made).adding(made)
        }
        for (at, reminder) in board.reminders.enumerated() {
            if let answer = answering[reminder.id] { board.reminders[at].done = answer.done }
        }
        result = .loaded(board)
    }

    /// Forgets the board, so the screen shows it loading again (Try again).
    func forget() { result = nil }

    /// The flame has shown `days` (POST /streak/seen): it ends `wentUp` on Today, on every phone. False when it didn't
    /// get through: then the flame rolls up again the next time the app opens.
    @discardableResult func streakShown(_ days: Int) async -> Bool {
        guard case .noContent = try? await api.streakSeen(body: .json(.init(days: days, lostOn: nil))) else {
            return false
        }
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
        passingPill = shown
        pillsShown += 1
        Task {
            try? await clock.sleep(for: shownFor)
            if passingPill?.id == shown.id { passingPill = nil }
        }
    }

    /// Did it: stars, the bonus if earned, and Undo. "I went anyway" sends only Sam's id. Its pings stop with
    /// it on the server, with nothing asked (Tim, 2026-12-22). `day` is an earlier one, on a late promise ("I did it
    /// earlier"); nil is today. `ticked` is the nudge you ticked off when it was this promise: it goes too.
    func keep(
        _ promise: PromiseItem, friendIds: [String]? = nil, on day: String? = nil, ticked nudgeId: String? = nil
    ) async {
        let actionId = UUID().uuidString
        let madeAt = Date.now
        let picked = promise.friends.filter { friendIds?.contains($0.id) ?? ($0.state == "open") }
        let with = (picked.isEmpty ? promise.friends : picked).map {
            TodayBoard.Friend(id: $0.id, shortName: $0.shortName, contactId: $0.contactId)
        }
        // By what the bubble shows, on whichever day it's kept from.
        let shown = board?.days.lazy.compactMap { $0.open.first(where: { $0.id == promise.id })?.stars }.first ?? 0
        // The bubble leaves Today unless friends not in `friendIds` are still on it ("I went anyway" keeps Priya's part).
        let leaves = friendIds.map { ids in promise.openFriends.allSatisfy { ids.contains($0.id) } } ?? true
        // Retried on its own key when only some friends' parts are kept: Priya's keep doesn't drop Sam's "went anyway".
        let key = friendIds.map { "\(promise.id)/\($0.sorted().joined(separator: ","))" } ?? promise.id
        let done = startDone(promise.id, promise.countsAs, with: with, shown: shown)
        // Part of a promise, or one that answers a nudge too, still waits for Try again.
        let change =
            leaves && nudgeId == nil
            ? WaitingChange(
                id: actionId, bubbleId: promise.id, what: .done(friendIds: friendIds, day: day), madeAt: madeAt,
                stars: shown, name: promise.line) : nil
        await save(
            "Keep", hiding: leaves ? promise.id : nil, bubble: key, stars: done.moved,
            waiting: change.map { ($0, .done(promise.countsAs, done.names, stars: shown, keptYourWord: 0)) }
        ) { [api] in
            await PromiseCalls.keep(
                api, id: promise.id, actionId: actionId, friendIds: friendIds, day: day, madeAt: madeAt)
        } then: { [weak self] kept in
            self?.finish(done, kept, undoing: promise.id)
            if let nudgeId { self?.answerToo(nudgeId, with: kept.changeId) }
        }
    }

    /// The nudge a kept promise answered leaves Today at no cost, and the promise's Undo brings it back. The server may
    /// have ended it with the promise, so a refusal says nothing.
    private func answerToo(_ nudgeId: String, with changeId: String) {
        let actionId = UUID().uuidString
        let madeAt = Date.now
        skipping[changeId] = Task {
            var answered: Undo.Nudge?
            await save(
                "Skip", hiding: nudgeId, wanted: { false },
                { [api] in await NudgeCalls.skip(api, id: nudgeId, actionId: actionId, madeAt: madeAt) },
                then: { [self] skipped in
                    answered = .init(id: nudgeId, changeId: skipped)
                    if passingPill?.undo?.changeId == changeId { passingPill?.undo?.nudge = answered }
                })
            skipping[changeId] = nil
            return answered
        }
    }

    /// Something done on its way to the server: whose bubble left, what was done and with whom, and the stars the
    /// header moved by.
    struct Done {
        let bubbleId: String
        let countsAs: CountsAs
        let names: String
        let moved: Int
        fileprivate let move: Int
        /// The server allows Undo for 10 s from here; one saved later on Try again shows no Undo it would refuse.
        fileprivate let started = ContinuousClock.now
    }

    /// The header's stars move at once by what was `shown` (when the total is known); the answer then says the real
    /// total.
    func startDone(_ bubbleId: String, _ countsAs: CountsAs, with friends: [TodayBoard.Friend], shown: Int) -> Done {
        starMoves += 1
        moment = Moment(
            bubbleId: bubbleId, kind: .done(stars: shown), counted: starTotal != nil, friends: friends)
        return Done(
            bubbleId: bubbleId, countsAs: countsAs, names: PromiseItem.joined(friends.map { plainName($0.shortName) }),
            moved: starTotal == nil ? 0 : shown, move: starMoves)
    }

    /// Saved: the real stars, the bonus if earned, and the done pill. `undoing` is the bubble Undo takes back.
    func finish(_ done: Done, _ kept: PromiseCalls.Kept, undoing id: String) {
        // Only the newest save's total counts: answers can arrive out of order.
        let newest = done.move == starMoves
        if newest { starTotal = kept.starTotal + waitingStars }
        // The week moved by what the bubble showed; it paid what it paid (a 40 can pay 30 at the limit). Every answer
        // settles its own part, in any order.
        weekStars = weekStars.map { $0 - done.moved + kept.stars + kept.keptYourWord }
        if kept.keptYourWord > 0 {
            moment = Moment(bubbleId: done.bubbleId, kind: .keptYourWord(kept.keptYourWord), counted: newest)
        }
        show(
            .done(
                done.countsAs, done.names, stars: kept.stars, keptYourWord: kept.keptYourWord,
                noStars: Self.noStars(kept.noneBecause, names: done.names), weekFull: kept.weekFull),
            undo: Self.undo(id, kept.changeId, stars: kept.stars + kept.keptYourWord, since: done.started))
        showRenewed(kept.renewed, stillWant: kept.stillWant, flame: kept.flame)
    }

    /// Call it off: free before its day, let go of from then on (the sheet asked first). Answers whether it was saved, so the
    /// screen can ask "Still want to…?".
    @discardableResult
    func callOff(_ promise: PromiseItem, onItsDay: Bool, stillWant: Bool = true) async -> Bool {
        let late = isLate(promise)
        // Read before it's saved: once it's let go, the flame is already out.
        let putsOut = (onItsDay || late) && board?.flameAtStake(promise) == true
        let change = WaitingChange(
            id: UUID().uuidString, bubbleId: promise.id, what: late ? .letGo : .callOff(onItsDay: onItsDay),
            madeAt: .now, name: promise.line)
        let calledOffPill = Pill.Kind.note(putsOut ? "Let go · your flame is out" : "Called off", detail: promise.line)
        let started = ContinuousClock.now
        let isSaved = await save("Call off", hiding: promise.id, waiting: (change, calledOffPill)) { [api] in
            late
                ? await PromiseCalls.letGo(api, id: promise.id, actionId: change.id, madeAt: change.madeAt)
                : await PromiseCalls.callOff(
                    api, id: promise.id, actionId: change.id, onItsDay: onItsDay, madeAt: change.madeAt)
        } then: { [weak self] calledOff in
            guard let self else { return }
            self.show(
                calledOffPill,
                undo: Self.undo(promise.id, calledOff.changeId, since: started))
            // The second date in a row: "Stop repeating…?", once Undo is gone.
            if calledOff.askToEnd, promise.repeats != nil { return self.askToStop(promise) }
            // Saved, even on a later Try again: "Still want to?". Only if nothing else has opened since: a slow save
            // never replaces a card being edited.
            if stillWant, self.sheet == nil { self.sheet = .stillWant(promise, flameOut: putsOut) }
        }
        // Waiting on this phone: it asks the same.
        if stillWant, sheet == nil, waiting[change.id]?.undone == false {
            sheet = .stillWant(promise, flameOut: putsOut)
        }
        return isSaved
    }

    /// Call it off, from the card or a drop: before its day it's free and goes at once; on its day or late it lets
    /// go of it, so it asks first.
    func startCallOff(_ promise: PromiseItem, today: String, stillWant: Bool = true) {
        if promise.day <= today {
            sheet = .cantMakeIt(promise)
        } else {
            // A repeating date's changes go with it, for this date only.
            inPlace[promise.id]?.asks = false
            sheet = nil
            Task { await callOff(promise, onItsDay: false, stillWant: stillWant) }
        }
    }

    /// Promise, in one tap (specs/011-one-tap-promise): the nudge becomes your promise for `day` with its own words,
    /// details and kind. The pill offers Add a time.
    func promise(_ nudge: TodayBoard.Item, on day: String, today: String) async {
        // A nudge from an earlier day still on Today is promised for today: the server refuses a day gone by.
        await promise(nudge, PromiseTap(nudge, day: max(day, today), edits: inPlace[nudge.id]), today: today)
    }

    /// Sends it, and Try again sends it the same way. At the tap the nudge turns into the promise where it sits, or
    /// leaves Today for a later day; a save that fails puts it back.
    private func promise(_ nudge: TodayBoard.Item, _ tap: PromiseTap, today: String) async {
        guard promising.insert(nudge.id).inserted else { return }
        let staysOnToday = tap.fields.day == today
        if staysOnToday {
            turning[nudge.id] = (tap.fields, nil)
            redraw()
        }
        let answered: () -> Void = { [weak self] in
            self?.turning[nudge.id] = nil
            self?.promising.remove(nudge.id)
        }
        let friends = nudge.friends.map {
            PromiseItem.Friend(id: $0.id, shortName: $0.shortName, contactId: $0.contactId, state: "open")
        }
        let change = WaitingChange(
            id: tap.actionId, bubbleId: nudge.id,
            what: .promise(PromiseItem(id: nudge.id, tap.fields, friends: friends)), madeAt: .now)
        let promisedPill = Pill.Kind.promised(Self.promisedFor(tap.fields.day, today: today), bubbleId: nudge.id)
        await save(
            "Promise", hiding: staysOnToday ? nil : nudge.id, bubble: nudge.id, answered: answered,
            waiting: (change, promisedPill)
        ) { [waiting, api] in
            let fields = await tap.send()
            await waiting.change(change.id) {
                $0.what = .promise(PromiseItem(id: nudge.id, fields, friends: friends))
            }
            return await NudgeCalls.promise(
                api, id: nudge.id, actionId: tap.actionId, fields, madeAt: change.madeAt)
        } then: { [weak self] answer in
            // As the server holds it: a promise made by an earlier try whose answer was lost keeps its own day and
            // bonus, and Add a time opens it before Today reads again.
            let made = answer.promise
            // The nudge's changes went into the promise: its own sheet starts afresh.
            self?.dropEdits(of: nudge.id)
            self?.promised = made
            self?.show(made, tap.fields, today: today)
            // Undo gives back the same nudge (specs/011-one-tap-promise, I3), while the server still would.
            self?.show(
                .promised(Self.promisedFor(made.day, today: today), bubbleId: nudge.id),
                undo: answer.changeId.flatMap { Self.undo(nudge.id, $0, since: tap.sentAt) })
            self?.askToNotify()
        }
        if case .promise(let made) = waiting[change.id]?.what {
            dropEdits(of: nudge.id)
            promised = made
            askToNotify()
        }
    }

    /// A sheet a drop opens once the bubble has floated home: unless a sheet opened meanwhile or the bubble left
    /// Today.
    func openAfterDrop(_ sheet: TodaySheet, for id: String) {
        guard self.sheet == nil, board?.days.first?.open.contains(where: { $0.id == id }) == true else { return }
        self.sheet = sheet
    }

    /// "today", "tomorrow", "Thu 17" in the week ahead, then "Mon, Dec 28": the day words of the promised pill.
    static func promisedFor(_ day: String, today: String) -> String {
        if day == today { return "today" }
        if day == LocalDay.adding(1, to: today) { return "tomorrow" }
        if day <= LocalDay.adding(6, to: today) { return LocalDay.words(day, .dateTime.weekday(.abbreviated).day()) }
        return LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// Add a time, from the promised pill: the promise's own card, with its Time of day question. The pill goes, and its
    /// Undo with it: a saved time is a later change the server's Undo would refuse.
    func addTime(_ bubbleId: String) {
        passingPill = nil
        // Today's copy once it has read the promise again; until then (or if that read failed), the one just saved.
        guard let promise = board?.promise(bubbleId) ?? promised.flatMap({ $0.id == bubbleId ? $0 : nil }) else {
            return
        }
        sheet = .card(.edit(promise))
    }

    /// Skip a nudge: no, for good, at no cost. Undo puts it back.
    func skip(_ nudge: PromiseItem) async {
        let change = WaitingChange(
            id: UUID().uuidString, bubbleId: nudge.id, what: .skip, madeAt: .now, name: nudge.line)
        let skipped = Pill.Kind.note("Skipped", detail: nudge.text)
        let started = ContinuousClock.now
        await save("Skip", hiding: nudge.id, waiting: (change, skipped)) { [api] in
            await change.send(api)
        } then: { [weak self] changeId in
            self?.show(skipped, undo: Self.undo(nudge.id, changeId, since: started))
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

    /// Its day has gone by, so the server takes it as a missed promise.
    func isLate(_ promise: PromiseItem) -> Bool { (board?.days.first?.date).map { promise.day < $0 } ?? false }

    /// "Sam cancelled", from its day on: no cost. Answers whether it was saved, so the screen can offer another day.
    @discardableResult
    func friendCancelled(_ promise: PromiseItem, friend: PromiseItem.Friend) async -> Bool {
        // The bubble leaves Today only when Sam was the last one still on it.
        let last = promise.openFriends.map(\.id) == [friend.id]
        let late = isLate(promise)
        let actionId = UUID().uuidString
        // Each friend's part is its own save: Priya's going through doesn't drop Sam's waiting for Try again.
        return await save("Friend cancelled", hiding: last ? promise.id : nil, bubble: "\(promise.id)/\(friend.id)") {
            [api] in
            late
                ? await PromiseCalls.cancelledLate(
                    api, id: promise.id, day: promise.day, friendId: friend.id, actionId: actionId)
                : await PromiseCalls.friendCancelled(api, id: promise.id, friendId: friend.id)
        } then: { [weak self] _ in
            // Saved, even on a later Try again: "Sam can't make it. Another day?".
            if let self, self.sheet == nil { self.sheet = .newDay(promise, cancelled: friend) }
        }
    }

    /// Pick a new day: a new promise that makes up for this one, for whoever `cancelled` or everyone it didn't happen
    /// with.
    func newDay(_ promise: PromiseItem, day: String, cancelled: PromiseItem.Friend? = nil) async {
        let id = UUID().uuidString.lowercased()
        var fields = PromiseCalls.Fields(promise)
        fields.day = day
        fields.time = nil
        fields.partOfDay = nil
        let friends = cancelled.map { [$0] } ?? promise.friends.filter { $0.state != "done" }
        let made = PromiseItem(
            id: id, fields,
            friends: friends.map { .init(id: $0.id, shortName: $0.shortName, contactId: $0.contactId, state: "open") })
        let change = WaitingChange(id: id, bubbleId: promise.id, what: .newDay(made), madeAt: .now)
        let when = LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
        // The new promise is for the friends whose part didn't happen, not always all of them: its words only.
        let promised = Pill.Kind.note("Promised for \(when)", detail: promise.text)
        await save("New day", hiding: nil, waiting: (change, promised)) { [api] in
            await change.send(api)
        } then: { [weak self] _ in
            guard let self else { return }
            show(made, .init(made), today: serverBoard?.days.first?.date ?? "")
            show(promised)
            askToNotify()
        }
    }

    /// Delete, before its day: to Settings → Recently deleted, where it can be restored for 30 days.
    func delete(_ promise: PromiseItem) async {
        let change = WaitingChange(
            id: UUID().uuidString.lowercased(), bubbleId: promise.id, what: .delete, madeAt: .now, name: promise.line)
        let deleted = Pill.Kind.note("Deleted", detail: Pill.deletedTo, sentence: true)
        await save("Delete", hiding: promise.id, waiting: (change, deleted)) { [api] in
            await change.send(api)
        } then: { [weak self] _ in
            self?.show(deleted)
        }
    }

    /// Makes a new promise, from its card. With no answer it's kept on this phone, and shows on its day. Answers the
    /// server's no, for the card to say; nil when there's none.
    func make(_ promise: PromiseItem, reminder: NewReminder) async -> String? {
        let change = WaitingChange(
            id: promise.id, bubbleId: promise.id, what: .make(promise, reminder), madeAt: .now)
        waiting.add([change])
        onTheirWay.insert(change.id)
        let answer = await Saving.send("Make", pause: retryPause, clock: clock) { [api] in await change.send(api) }
            .waitingForSignIn
        onTheirWay.remove(change.id)
        if case .failed(let neverLeft) = answer {
            if !neverLeft { waiting.change(change.id) { $0.mayHaveArrived = true } }
            lastUpdated.missed(tab)
            redraw()
            return nil
        }
        settle(change.id, answer)
        // An answer that couldn't be read may well have saved: Today, read again, shows whether it did.
        guard case .refused(let reason) = answer, reason != Saving.unreadable else { return nil }
        return reason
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
            self?.show(.note("Added to", detail: promise.text))
        }
    }

    /// The pill offering Undo for `bubbleId`'s change goes: a later change has made that Undo one the server refuses.
    func dropUndo(for bubbleId: String) {
        if passingPill?.undo?.bubbleId == bubbleId { passingPill = nil }
    }

    /// Undo on the pill.
    func undo(_ change: Undo) async {
        passingPill = nil
        undos += 1
        starMoves += 1
        if change.waiting { return await takeBack(change.changeId) }
        // A tick's shows at once, like a swipe back.
        if change.reminder == .done, let ticked = board?.reminders.first(where: { $0.id == change.bubbleId }) {
            return await answer(ticked, done: false, undoing: change.changeId)
        }
        await sendUndo(change)
    }

    /// In line with what else is sent for a reminder.
    private func sendUndo(_ change: Undo) async {
        guard change.reminder != nil else {
            var change = change
            // Undo tapped before the nudge's Skip was answered: it takes that back too, so wait to hear its change.
            if change.nudge == nil, let skip = skipping[change.changeId] { change.nudge = await skip.value }
            _ = await send(change, in: nil)
            return
        }
        let turn = takeTurn(change.bubbleId)
        let sending = Task { await send(change, in: turn) }
        undosOnTheirWay[change.bubbleId] = sending
        _ = await sending.value
        if undosOnTheirWay[change.bubbleId] == sending { undosOnTheirWay[change.bubbleId] = nil }
    }

    /// One that fails says nothing over a newer tick or delete.
    private func send(_ change: Undo, in turn: ReminderTurn?) async -> Bool {
        let id = change.bubbleId
        // A stop's own: a later delete drops the stop, never its Undo.
        let key =
            change.regularId != nil
            ? Self.undoing(Self.repeating(id))
            : change.reminder == .moved || change.reminder == .newDay ? Self.undoing(id) : id
        // The stars it earned go back at once, and come back if the undo can't be saved.
        return await save(
            "Undo", hiding: nil, bubble: key, stars: -change.stars, turn: turn,
            again: { [weak self] in await self?.sendUndo(change) },
            wanted: { turn == nil || !overtaken(id) }, ended: { turn != nil && key != id && line[id] !== turn },
            { [api] in
                switch change.reminder {
                case .done, .newDay, .moved:
                    await ReminderCalls.undo(api, id: id, actionId: change.changeId).map { $0 }
                case .delete: await ReminderCalls.restore(api, id: id).map { _ in nil }
                case .made: await ReminderCalls.forget(api, id: id).map { _ in nil }
                case .promised: await PromiseCalls.takeBack(api, id: id).map { _ in nil }
                case nil:
                    if let regularId = change.regularId {
                        await RegularCalls.undoEnd(api, id: regularId).map { _ in nil }
                    } else {
                        await PromiseCalls.undo(api, id: id, change).map { _ in nil }
                    }
                }
            },
            then: { [weak self] (reminder: ReminderItem?) in
                guard let self else { return }
                if let reminder { savedReminder(reminder) }
                // The newest, as a promise may have been changed before it was done.
                if change.regularId == nil,
                    let undone = waiting.answered.last(where: {
                        $0.hasUndo && $0.undoes == id && $0.reminderUndo == change.reminder
                    })
                {
                    waiting.dropAnswered([undone.id])
                }
                if change.reminder == nil, change.regularId == nil { showAgain(id) }
                // Undone, a call-off's "Still want to?" or new day no longer applies.
                if self.sheet?.promiseId == id { self.sheet = nil }
            }
        )
    }

    /// "Couldn't save · Try again": every save that didn't get through, sent again.
    func tryAgain() async {
        resending += retries
        retries = []
        passingPill = nil
        // One at a time: a change made meanwhile can still drop one that hasn't gone out.
        while !resending.isEmpty { await resending.removeFirst().send() }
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

    /// The words Nudge wrote the bubble's texts from are gone, or a catch-up answered it: the drafts go, as the server's
    /// do (spec 007), so Text Leo writes a new one.
    func dropDrafts(of id: String) {
        drafts = drafts.filter { !$0.key.hasPrefix("\(id) ") }
    }

    /// The reminder was changed, done or deleted. Of what waits to be tried again, Promise it would make the promise from
    /// its old words and delete it, and a move's Undo would be refused.
    func dropStale(of reminderId: String) {
        dropRetries(of: Self.promise(insteadOf: reminderId))
        dropRetries(of: Self.undoing(reminderId))
    }

    /// A reminder was swiped again: an older tick or delete of it waiting to be tried again would undo that.
    func dropRetries(of reminderId: String) {
        resending.removeAll { $0.bubble == reminderId }
        guard retries.contains(where: { $0.bubble == reminderId }) else { return }
        retries.removeAll { $0.bubble == reminderId }
        if retries.isEmpty, passingPill?.kind == .couldntSave { passingPill = nil }
    }

    /// What Promise it and a move's Undo are known by.
    static func promise(insteadOf reminderId: String) -> String { "\(reminderId)/promise" }
    static func undoing(_ reminderId: String) -> String { "\(reminderId)/undo" }

    /// Sends one save for `bubble` (the one `hiding`, unless said). The bubble `hiding` leaves Today at once; once
    /// saved, `then` shows its pill and Today is read again. If the server says no, Today is read again (it knows best)
    /// and the pill says why. If it never answers, the bubble comes back, with "Couldn't save · Try again", which
    /// resends the very same save. Saves can overlap: each puts back only its own bubble, and a newer answer for a
    /// bubble drops an older one still waiting for Try again.
    /// `stars` moves the header's total at once, by this save's own amount, and back if it's refused or can't be
    /// saved (not for an answer that couldn't be read, which may well have saved); Try again moves it again.
    /// `again` is what Try again does instead of resending this very save; one no longer `wanted` when it fails says
    /// nothing. `ended`: an Undo that something newer has ended on the server; with no answer it isn't tried again.
    /// `turn`: a reminder's place in line, waited for before this is sent, and over once it's answered. With `answered`,
    /// that runs at the answer instead, and ends it unless something else goes in it.
    /// `waiting`: a change that's kept on this phone until it's answered. With no answer its bubble stays gone and its
    /// pill shows, if it has one and is still `wanted`, with an Undo; it goes out before Today is next read.
    @discardableResult
    func save<Value: Sendable>(
        _ name: String, hiding: String?, bubble: String? = nil, stars: Int = 0,
        turn: ReminderTurn? = nil, answered: (() -> Void)? = nil, again: (() async -> Void)? = nil,
        wanted: () -> Bool = { true }, ended: () -> Bool = { false },
        waiting change: (sent: WaitingChange, pill: Pill.Kind?)? = nil,
        _ attempt: @escaping @Sendable () async -> Saving.Answer<Value>, then: @escaping (Value) -> Void
    ) async -> Bool {
        let startedOn = tab
        if let change {
            // A second swipe goes in the first one's turn, ahead of what already waits for that turn to end.
            waiting.add([change.sent]) {
                turn?.came == true && $0.bubbleId == change.sent.bubbleId && isHeldBack($0.id)
            }
            onTheirWay.insert(change.sent.id)
        }
        if let hiding {
            let answered = board?.days.first?.open.first { $0.id == hiding }
            saving.insert(hiding)
            redraw()
            // An optional one finishes the day only as the last thing on it.
            if let answered, let today = board?.days.first, answered.counts ? today.finished : today.open.isEmpty {
                clears += 1
                clearing = true
            }
        }
        moveStars(by: stars)
        // A change from the bubble's sheet goes first, so an answer never arrives before the words it was given.
        if let key = bubble ?? hiding, let edits = inPlace[String(key.prefix { $0 != "/" })] { await edits.settle() }
        // The pill showing stays until this save has one of its own, so a call-off's Undo outlasts Pick a new day.
        unanswered += 1
        await turn?.comes()
        var answer: Saving.Answer<Value>
        // What still waits about this bubble goes first, or this waits too.
        let about = (bubble ?? hiding ?? turn?.id).map { String($0.prefix { $0 != "/" }) }
        var isBehind = false
        if let change {
            isBehind = await isBehindAnother(change.sent.bubbleId, before: change.sent.id)
            // Undo of what it was about took it off the list meanwhile.
            if waiting[change.sent.id] == nil { isBehind = true }
        } else if let about {
            isBehind = await isBehindAnother(about)
        }
        if isBehind {
            answer = .failed(neverLeft: true)
        } else {
            answer = await Saving.send(name, pause: retryPause, clock: clock, attempt)
        }
        if let answered { answered() } else { turn?.end() }
        unanswered -= 1
        if let hiding { saving.remove(hiding) }
        // In the same turn as `then` below, which sets the answer's pill and moments.
        if unanswered == 0 { clearing = false }
        if let change {
            let id = change.sent.id
            onTheirWay.remove(id)
            answer = answer.waitingForSignIn
            if case .failed(let neverLeft) = answer {
                if !neverLeft { waiting.change(id) { $0.mayHaveArrived = true } }
                lastUpdated.missed(startedOn)
                // An older answer for this bubble waiting for Try again is stale.
                retries.removeAll { $0.bubble == change.sent.bubbleId }
                redraw()
                guard let pill = change.pill, waiting[id]?.undone == false, wanted() else { return false }
                answerTab = startedOn
                show(
                    pill,
                    undo: change.sent.hasUndo
                        ? Undo(bubbleId: change.sent.bubbleId, changeId: id, stars: change.sent.stars, waiting: true)
                        : nil)
                answerTab = nil
                return false
            }
            settle(id, answer)
        }
        switch answer {
        case .saved(let value):
            if let hiding { saved.insert(hiding) }
            // A newer answer for the same bubble has gone through: an older one waiting for Try again is stale. In line,
            // what a newer one ends went as that was made.
            if turn == nil, let key = bubble ?? hiding { retries.removeAll { $0.bubble == key } }
            // Its pill shows where the save started. One that couldn't save shows on the tab showing (below), so
            // Try again is always in sight.
            answerTab = startedOn
            readsAfterAnswer += 1
            then(value)
            answerTab = nil
            await load()
            readsAfterAnswer -= 1
            // Not waited for, so a slow Coming up read never holds back the next save on Try again.
            if let afterSave { Task { await afterSave() } }
            return true
        case .refused(let reason):
            if reason != Saving.unreadable { moveStars(by: -stars) }
            redraw()
            // Said before Today is read: what waited for this answer can have a pill of its own by then.
            if reason != Saving.unreadable, wanted() {
                let atStake = board.flatMap { board in hiding.flatMap(board.promise).map(board.flameAtStake) } ?? false
                let why = Self.why(reason, flameAtStake: atStake)
                if let change {
                    dropLater(than: change.sent)
                    refuse(change.sent, why)
                } else {
                    show(.note("Couldn't save that", detail: why, sentence: true))
                }
            }
            await load()
            // An answer the phone couldn't read may well have saved: Today, read again, shows which, and Coming up
            // reads again too, where a promise for a later day shows.
            if reason == Saving.unreadable, let afterSave { Task { await afterSave() } }
            return false
        case .failed:
            moveStars(by: -stars)
            redraw()
            guard wanted() else { return false }
            if ended() {
                // Try again stays for anything else that couldn't be saved.
                let why = Pill.Kind.note("Couldn't save that", detail: Self.why("nothing_to_undo"), sentence: true)
                show(retries.isEmpty ? why : .couldntSave)
                return false
            }
            retries.append(
                (
                    bubble ?? hiding, nil,
                    again ?? { [weak self] in
                        if let turn {
                            self?.join(turn)
                            // It ends the Undo of what was sent again before it.
                            self?.dropUndo(for: turn.id)
                        }
                        await self?.save(
                            name, hiding: hiding, bubble: bubble, stars: stars, turn: turn,
                            attempt, then: then)
                    }
                ))
            show(.couldntSave)
            return false
        }
    }

    /// Keeps a change from a card on this phone while it's sent, ahead of an answer to the same bubble that waits for
    /// it. Whether it isn't to be sent now: an earlier one is still to go first, or Undo of that took it off the list.
    func startWaiting(_ change: WaitingChange) async -> Bool {
        moveStars(by: change.stars)
        waiting.add([change]) { $0.bubbleId == change.bubbleId && isHeldBack($0.id) }
        onTheirWay.insert(change.id)
        let isBehind = await isBehindAnother(change.bubbleId, before: change.id)
        return isBehind || waiting[change.id] == nil
    }

    /// Whether it was tapped but hasn't gone out, since it waits for something else about its bubble.
    private func isHeldBack(_ id: String) -> Bool { onTheirWay.contains(id) && goingOut != id }

    /// Whether a change from a card, now that its send is over, stays on this phone: it does with no answer.
    func stillWaits<Value>(_ change: WaitingChange, after answer: Saving.Answer<Value>) -> Bool {
        onTheirWay.remove(change.id)
        guard case .failed(let neverLeft) = answer else {
            settle(change.id, answer)
            if case .refused = answer { moveStars(by: -change.stars) }
            return false
        }
        if !neverLeft { waiting.change(change.id) { $0.mayHaveArrived = true } }
        lastUpdated.missed(tab)
        redraw()
        return true
    }

    /// Answered, so it's off the list. Saved, Coming up keeps it until it's read again.
    private func settle<Value>(_ id: String, _ answer: Saving.Answer<Value>) {
        if case .saved = answer { waiting.answer(id) } else { waiting.remove(id) }
    }

    /// The pill says no to it until you close it, in place of the one that said it was done.
    private func refuse(_ change: WaitingChange, _ why: String?) {
        refused.add([RefusedChange(id: change.id, name: change.shownName, why: why)])
        if passingPill?.undo?.changeId == change.id { passingPill = nil }
    }

    /// The changes made after it to what it makes. None has gone out, since this goes first. Once it's `undone`, only
    /// those its Undo took: you may have promised the same nudge again since.
    private func later(than change: WaitingChange, undone: Bool = false) -> [WaitingChange] {
        guard let made = change.makes else { return [] }
        let next = waiting.all.firstIndex { $0.id == change.id }.map { $0 + 1 } ?? 0
        return waiting.all[next...].filter {
            $0.bubbles.contains(made) && (!undone || $0.undoneWith == change.id)
        }
    }

    /// What it was going to make was never saved, or was undone, so later changes to that go too.
    private func dropLater(than change: WaitingChange, undone: Bool = false) {
        for later in later(than: change, undone: undone) {
            if !later.undone { moveStars(by: -later.stars) }
            waiting.remove(later.id)
            if passingPill?.undo?.changeId == later.id { passingPill = nil }
        }
    }

    private var refusedPill: Pill? {
        guard let first = refused.all.first else { return nil }
        let count = refused.all.count
        let one = count == 1 || refusedOpen
        return Pill(
            id: "refused \(one ? first.id : "\(count)")",
            kind: one ? .refused(first.name, why: first.why, next: count > 1) : .refusedSeveral(count), tab: tab)
    }

    /// Tapped the pill for several: each in turn.
    func openRefused() { refusedOpen = true }

    /// Closed the one showing.
    func closeRefused() {
        guard let first = refused.all.first else { return }
        refused.remove(first.id)
        if refused.all.isEmpty { refusedOpen = false }
    }

    /// Whether an earlier change to the same bubble still waits, once those have been sent: they go in the order made.
    func isBehindAnother(_ bubbleId: String, before id: String? = nil) async -> Bool {
        func before() -> [WaitingChange] {
            waiting.all.prefix { $0.id != id }.filter { $0.bubbles.contains(bubbleId) }
        }
        guard !before().isEmpty else { return false }
        await sendWaiting()
        // One on its way from its own tap has gone out already, so what can't wait goes after it.
        return before().contains { id != nil || !onTheirWay.contains($0.id) }
    }

    /// Undo of a change still waiting: one the server can't have leaves the list; one it may have is undone there.
    private func takeBack(_ id: String) async {
        guard let change = waiting[id], !change.undone else { return }
        moveStars(by: -change.stars)
        guard change.mayHaveArrived || onTheirWay.contains(id) else {
            dropLater(than: change)
            waiting.remove(id)
            return redraw()
        }
        // The server may say it's too late to undo: later ones come back then.
        for later in later(than: change) where !later.undone {
            moveStars(by: -later.stars)
            waiting.change(later.id) {
                $0.undone = true
                $0.undoneWith = id
            }
        }
        waiting.change(id) { $0.undone = true }
        redraw()
        // The run on its way may have passed it already: the read's own run asks for its Undo.
        await sendingWaiting?.value
        await load()
    }

    /// Signing out: nothing waiting stays on the phone.
    func forgetWaiting() {
        waiting.forget()
        refused.forget()
    }

    /// Sends what's waiting, in order. One that can't get through holds up only later ones about the same bubble.
    /// `longest`: how long to wait for that; the rest still goes, and Today is read again after it.
    func sendWaiting(upTo longest: Duration? = nil) async {
        guard !waiting.all.isEmpty else { return }
        sendAgain = sendingWaiting != nil
        let run =
            sendingWaiting
            ?? Task {
                var (answered, offline) = await sendEachWaiting()
                while offline, sendAgain {
                    sendAgain = false
                    let again = await sendEachWaiting()
                    answered = answered || again.answered
                    offline = again.offline
                }
                sendingWaiting = nil
                defer { readTooSoon = false }
                if answered, readTooSoon { Task { await load() } }
            }
        sendingWaiting = run
        guard let longest else { return await run.value }
        let limit = Task { [clock] in try? await clock.sleep(for: longest) }
        Task {
            await run.value
            limit.cancel()
        }
        await limit.value
        if sendingWaiting == run { readTooSoon = true }
    }

    /// Whether the server answered any, and whether it stopped with no connection.
    private func sendEachWaiting() async -> (answered: Bool, offline: Bool) {
        var stuck: Set<String> = []
        var answered = false
        var offline = false
        for id in waiting.all.map(\.id) {
            guard let change = waiting[id] else { continue }
            guard !onTheirWay.contains(id), stuck.isDisjoint(with: change.bubbles) else {
                stuck.formUnion(change.bubbles)
                continue
            }
            onTheirWay.insert(id)
            goingOut = id
            var answer = await change.send(api).waitingForSignIn
            // Read after the send: Undo may have been tapped meanwhile.
            let undone = waiting[id]?.undone == true
            var arrived = false
            if undone, case .saved(let changeId) = answer {
                arrived = true
                answer = await change.undo(api, changeId).waitingForSignIn
            }
            onTheirWay.remove(id)
            goingOut = nil
            // Signed out meanwhile.
            guard waiting[id] != nil else { continue }
            if case .failed(let neverLeft) = answer {
                // No connection at all: the rest can't go either.
                if neverLeft {
                    offline = true
                    break
                }
                waiting.change(id) { $0.mayHaveArrived = true }
                stuck.formUnion(change.bubbles)
                continue
            }
            if undone { waiting.remove(id) } else { settle(id, answer) }
            answered = true
            // A read from before this doesn't have it.
            starMoves += 1
            switch answer {
            case .saved(let changeId) where !undone:
                let today = serverBoard?.days.first?.date ?? ""
                if let made = change.made {
                    show(made, .init(made), today: today)
                } else if let changed = change.changed {
                    // A read started before this still has it as it was: its answer no longer counts.
                    readShown = readsStarted
                    serverBoard = serverBoard?.changing(to: changed)
                } else if change.leaves(on: today) {
                    saved.insert(change.bubbleId)
                } else if let rows = serverBoard?.reminders {
                    readShown = readsStarted
                    serverBoard?.reminders = change.shown(in: rows, on: today)
                }
                if passingPill?.undo?.changeId == id {
                    passingPill?.undo = Undo(
                        bubbleId: change.undoes, changeId: changeId, stars: change.stars, reminder: change.reminderUndo)
                }
            case .refused(let reason):
                if !undone { moveStars(by: -change.stars) }
                // Only too late to undo leaves what it made there for the later ones.
                if arrived, reason == "too_late" {
                    // It's done after all, and the last read may have counted it already: Today is read again.
                    readTooSoon = true
                    for later in later(than: change, undone: true) {
                        moveStars(by: later.stars)
                        waiting.change(later.id) {
                            $0.undone = false
                            $0.undoneWith = nil
                        }
                    }
                } else if undone {
                    dropLater(than: change, undone: true)
                }
                guard reason != Saving.unreadable else { break }
                // One you undid says nothing, unless it's too late to undo.
                if !undone {
                    dropLater(than: change)
                    refuse(change, Self.why(reason))
                } else if reason == "too_late" {
                    show(.note("Couldn't save that", detail: Self.why(reason), sentence: true))
                }
            case .saved: dropLater(than: change, undone: true)
            case .failed: break
            }
            redraw()
        }
        if answered, let afterSave { Task { await afterSave() } }
        return (answered, offline)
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
        case "week_full": "Full week of stars"
        default: nil
        }
    }

    /// The server's reason, in words. `flameAtStake`: calling off the promise it's about puts out the flame.
    private static func why(_ reason: String, flameAtStake: Bool = false) -> String? {
        switch reason {
        case "not_open": "It was already answered."
        case "too_old": "That was more than 6 days ago."
        case "no_ping": "Every reminder time has passed. Add a later one first."
        case "too_late": "Too late to undo."
        case "not_found": "It isn't in Nudge anymore."
        case "nothing_to_undo": "It can't be undone now. You can still change it yourself."
        case "not_its_day": "That's only for its day."
        case "would_break":
            "It's today, so calling it off \(flameAtStake ? "puts out your flame" : "counts as a miss")."
        case "nothing_to_make_up": "There's nothing to make up for."
        case "on_its_day", "in_check_in": "It's its day now, so it can't be deleted."
        case "not_skippable", "not_rhythm": "That isn't an answer for this one."
        case "same_rule_day", "pings_out_of_reach", "locked_on_its_day", "past_day": InPlaceEdits.why(reason)
        default: nil
        }
    }
}

/// The sheets HomeView shows for Today's store, one at a time; setting another swaps it in place.
enum TodaySheet {
    case card(PromiseSheet.Mode)
    /// From its day on, calling it off counts as a miss, so it asks first.
    case cantMakeIt(PromiseItem)
    /// Right after a call-off: Pick a new day, Remind me or Skip.
    case stillWant(PromiseItem, flameOut: Bool)
    /// Stop repeating, from its card or after the second date in a row called off.
    case stopRepeating(PromiseItem)
    /// The card of a repeating date closed with changes: for this date, or for every date from today on?
    case changeRepeat(PromiseItem, RepeatQuestion)
    /// Moved onto a day that already has a date of the same repeat: Skip this one or Keep it.
    case dayTaken(PromiseItem, day: String)
    /// After another catch-up renewed a rhythm nudge in your own words: Make it a promise, Remind me or Skip.
    case stillWantNudge(StillWantNudge)
    /// The pill at the top of Today: the streak and stars page, open on the side that was tapped.
    case streak(StreakStarsSide)
    /// Pick a new day, after a call-off or after "Sam cancelled" (`cancelled`).
    case newDay(PromiseItem, cancelled: PromiseItem.Friend?, flameOut: Bool = false)
    /// Pick a day, on the question after a new reminder.
    case askedDay(PromiseQuestion)
    /// "Also promise it?", after a new reminder that repeats.
    case askedEvery(RepeatAsk)
    /// "Did you catch up?", after a reminder about a friend is ticked.
    case count(CountAsk)
    /// "Was this that call?": what you logged is of a kind you promised them.
    case wasThatIt(WasThatIt, then: RememberAsk? = nil, log: @MainActor () async -> Void)
    /// "You already promised to call Mom on Fri.", before a second promise of that kind is made.
    case alreadyPromised(AlreadyPromised, make: @MainActor () async -> Void)
    /// A nudge's details sheet, by the bubble's id: it reads the bubble from the board, so a reroll shows in place.
    case nudge(String)
    /// Show up now on a nudge or a promise, by the bubble's id (spec F6): one sheet, its part by the bubble's kind,
    /// or by `as`: Text or Call, tapped on a due friend's sheet.
    case showUp(String, as: CountsAs? = nil)
    /// Back from Messages, a call or Directions: how did it go?
    case welcomeBack(WaitingShowUp)
    /// After a done on a Text, Call or Meet up from Show up now: anything to remember about them?
    case remember(RememberAsk)
    /// The reminder card, new: for a friend or nobody (nil), starting on `day` (nil for today). From Remind me instead,
    /// with the nudge's words and the nudge it answers.
    case reminder(friendId: String?, day: String?, what: String = "", details: String = "", fromBubbleId: String? = nil)
    /// A reminder ticked with a ping still to come: "It still pings you Fri at 9 AM".
    case keepReminder(ReminderItem, ReminderItem.Ping)
    /// Delete on a reminder that repeats: this date only, or the repeat?
    case deleteRepeating(ReminderItem)
    /// A reminder's card, to change it: a row tapped in the tray, or Edit in its menu. From the tray's words, with what
    /// was typed there; from its time, on the day picker.
    case editReminder(ReminderItem, what: String? = nil, page: ReminderPage? = nil)

    /// How tall: every sheet on Today is as tall as what's on it; a promise's, new or not, keeps the rest a swipe up
    /// away (frames Sheet/details · promise and Sheet/new-promise), Pick a new day fits its seven days (full height
    /// once "Another date…" shows the month), and a nudge's fields and four answers (frame Sheet/details · rhythm nudge).
    var height: NudgeSheetHeight { .fit }

    /// The promise a question after an answer is about; nil for the card.
    var promiseId: String? {
        switch self {
        case .card, .nudge, .showUp, .welcomeBack, .remember, .stillWantNudge, .streak,
            .reminder, .editReminder, .keepReminder, .deleteRepeating, .askedDay, .askedEvery, .count, .wasThatIt,
            .alreadyPromised:
            nil
        case .cantMakeIt(let promise), .stillWant(let promise, _), .stopRepeating(let promise),
            .changeRepeat(let promise, _), .dayTaken(let promise, _), .newDay(let promise, _, _):
            promise.id
        }
    }

    /// The promise "Was this that call?" or "You already promised" asks about.
    var askedAbout: PromiseItem? {
        switch self {
        case .wasThatIt(let asked, _, _): asked.promise
        case .alreadyPromised(let asked, _): asked.promise
        default: nil
        }
    }

    /// The bubble whose words, day and details this sheet changes in place.
    var editing: String? {
        switch self {
        case .card(.edit(let promise)): promise.id
        case .nudge(let id): id
        default: nil
        }
    }

    /// Tells one sheet from another, so a new one starts afresh.
    var id: String {
        switch self {
        case .card(let mode): "card-\(mode.id)"
        case .cantMakeIt(let promise): "cant-\(promise.id)"
        case .stillWant(let promise, _): "still-\(promise.id)"
        case .stopRepeating(let promise): "stop-repeating-\(promise.id)"
        case .changeRepeat(let promise, _): "change-repeat-\(promise.id)"
        case .dayTaken(let promise, _): "day-taken-\(promise.id)"
        case .newDay(let promise, _, _): "new-day-\(promise.id)"
        case .askedDay(let question): "asked-day-\(question.id)"
        case .askedEvery(let asked): "asked-every-\(asked.id)"
        case .count(let asked): "count-\(asked.id)"
        case .wasThatIt(let asked, _, _): "was-that-it-\(asked.promise.id)"
        case .alreadyPromised(let asked, _): "already-promised-\(asked.promise.id)"
        case .nudge(let id): "nudge-\(id)"
        case .streak: "streak"
        case .showUp(let id, _): "show-up-\(id)"
        case .welcomeBack(let waiting): "welcome-back-\(waiting.bubbleId)"
        case .remember(let ask): "remember-\(ask.bubbleId)"
        case .stillWantNudge(let asked): "still-nudge-\(asked.bubbleId)"
        case .reminder: "reminder-new"
        case .keepReminder(let reminder, _): "keep-reminder-\(reminder.id)"
        case .deleteRepeating(let reminder): "delete-repeating-\(reminder.id)"
        case .editReminder(let reminder, _, _): "reminder-\(reminder.id)"
        }
    }
}

extension TodayBoard {
    /// The board without some bubbles: answered, they leave at once. The strip's counts wait for the next read, apart
    /// from an optional one's, which may have been skipped: its friend isn't shown as done until the server says so.
    func hiding(_ ids: Set<String>) -> TodayBoard {
        var board = self
        board.days = days.map { day in
            let optional = day.open.filter { ids.contains($0.id) && !$0.counts }
            let faces = day.faces.map { face in
                Day.Face(
                    friendID: face.friendID, name: face.name, contactId: face.contactId,
                    count: face.count - optional.filter { $0.friends.contains { $0.id == face.friendID } }.count)
            }
            return Day(
                date: day.date, name: day.name, open: day.open.filter { !ids.contains($0.id) }, faces: faces,
                done: day.done, total: day.total)
        }
        // A reminder ticked, moved or deleted leaves the tray the same way.
        board.reminders = reminders.filter { !ids.contains($0.id) }
        return board
    }
}
