import Combine
import NudgeUI
import OpenAPIRuntime
import SwiftUI

/// Today with your real bubbles (specs/004-today): loads GET /v1/today each time HomeView has sent your time zone (on
/// opening and on coming to the front: the server's "today" is in that zone) and when the date changes. With no
/// friends yet it shows the empty Today. A failed reload keeps the board you can see; the next one tries again.
struct TodayScreen: View {
    /// The board and its answers, HomeView's one copy.
    let store: TodayStore
    /// Friends' contact photos, HomeView's one copy (shared with Friends).
    let photos: ContactPhotos
    /// Bumped by HomeView to load again.
    let refresh: Int
    /// ≡: opens the drawer.
    var onMenu: () -> Void = {}
    /// The empty Today's "Add a friend".
    var onAddFriend: () -> Void = {}
    /// The check-in's unanswered questions, behind the "2 to answer" pill. Any other pill (a done, an Undo) shows
    /// first.
    var toAnswer: (count: Int, open: () -> Void)? = nil
    /// The check-in sheet is up: the flame rolls up once it's gone.
    var checkInOpen = false
    /// The check-in may still open by itself: it goes before the flame's full screens, since its answers can change them.
    var checkInFirst = false
    /// The flame's full screens, HomeView's one copy.
    let flameScreens: FlameScreens
    /// A friend's name, for one with nothing on today.
    var friendName: (String) -> String? = { _ in nil }
    /// The flame rolling up (specs/008-stars-streak).
    @State private var flame = FlameMoment()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Bumped here to load again (Try again, a new day).
    @State private var attempt = 0
    /// A drop on Promise, Show up now or Call it off waiting for its bubble to float home before the sheet opens; leaving Today drops it.
    @State private var afterDrop: Task<Void, Never>?
    /// The flame screen's button was tapped, and what it opens is on its way.
    @State private var catchingUp = false
    /// Today is the tab showing; it stays mounted under the others (spec 009).
    @Environment(\.tabShown) private var shown

    var body: some View {
        Group {
            switch store.result {
            case nil:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .nudgeSky()
            case .loaded(let board) where board.asksForAFriend:
                EmptyTodayView(
                    streak: board.streak, stars: store.starTotal ?? 0,
                    week: store.chipWeek, flame: board.flame?.state, daysLate: board.flame?.daysLate ?? 0,
                    onMenu: onMenu, onStreak: { store.sheet = .streak($0) }, onAddFriend: onAddFriend)
            case .loaded(let board):
                TodayView(
                    board: board, photos: photos, stars: store.starTotal ?? 0, week: store.weekStars,
                    weekLimit: store.weekLimit, onMenu: onMenu,
                    onStreak: { store.sheet = .streak($0) },
                    onOpen: { open($0, board: board) },
                    onDrop: { id, action in drop(id, on: action, board: board) },
                    onLift: { afterDrop?.cancel() },
                    onDayShown: { store.shownDay = $0 }, goToDay: store.goToDay, onWentToDay: { store.goToDay = nil },
                    pill: pill, moment: store.moment, clears: store.clears,
                    clearing: store.clearing || flameFirst, covered: fullScreen, undos: store.undos,
                    streak: flame.days(board), streakGlow: flame.glow, sentAway: store.isSentAway,
                    asking: store.question.map { ($0.item(today: board.days.first?.date ?? ""), $0.promised) })
            case .failed:
                // The menu (Settings) and the frame's tabs stay reachable, so a board that won't load never blocks
                // signing out, deleting or Friends.
                VStack(spacing: NudgeSpace.m) {
                    Spacer()
                    Text("Couldn't reach Nudge.").font(NudgeFont.textStrong).foregroundStyle(NudgeColor.ink)
                    NudgeButton("Try again", kind: .outlined) {
                        store.forget()
                        attempt += 1
                    }
                    Spacer()
                    Color.clear.frame(height: NudgeChrome.bottomHeight)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topLeading) {
                    MenuButton(onSoftPage: false, action: onMenu)
                        .padding(.horizontal, NudgeChrome.headerSide).padding(.top, 2)
                }
                .nudgeFadesUnderGlass()
                .nudgeSky()
            }
        }
        .task(id: [attempt, refresh]) {
            await store.load()
            guard !Task.isCancelled else { return }
            // Read from Contacts on every load (opening, coming to the front), so a new photo there shows up here.
            if let board = store.board { await photos.load(board.contactIds) }
        }
        // Back from a pushed page (Settings), or another tab changed to Today or away from it.
        .onAppear { follow(shown: shown) }
        .onChange(of: shown) { _, shown in follow(shown: shown) }
        // Today's own full screens cover it without leaving it.
        .onDisappear { if !fullScreen { leave() } }
        // Only on Today, with nothing over it. A sheet opening first makes it wait; it plays once.
        .task(id: FlameKey(wentUp: store.board?.flame?.wentUp, ready: flameReady)) {
            guard flameReady, let wentUp = store.board?.flame?.wentUp else { return }
            await flame.play(wentUp, reduceMotion: reduceMotion) {
                // Its own task: a sheet opening ends this one, and the server still hears.
                Task { await store.streakShown(wentUp.to) }
            }
        }
        // The flame rolling up: one medium haptic. A colour day's full screen has its own.
        .sensoryFeedback(.impact(weight: .medium), trigger: flame.shown) { _, _ in flame.milestone == nil }
        .task(id: screenReady ? flameDue : nil) {
            guard screenReady, let due = flameDue else { return }
            // Saved comes after the stars have landed, as the all-clear moment does.
            let wait = due.friendId == nil ? NudgeMotion.AllClear.after : FlameMoment.beat
            guard (try? await Task.sleep(for: wait)) != nil else { return }
            flameScreens.show(due)
        }
        // One left open overnight is about yesterday.
        .onChange(of: store.board?.days.first?.date) { flameScreens.close() }
        .fullScreenCover(isPresented: .constant(fullScreen)) {
            if let screen = flameScreens.showing {
                FlameScreen(screen.kind, line: screen.line, button: screen.button) {
                    // One change, or the screen slides away.
                    FlameMoment.still {
                        flameScreens.close()
                        if let id = screen.friendId { catchUp(with: id) }
                    }
                } onClose: {
                    flameScreens.close()
                }
            } else if let days = flame.milestone {
                StreakMilestone(days: days) { flame.carryOn() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) {
            _ in attempt += 1
        }
        // The server's words change at 6 pm ("Rhythm · due today" becomes "due tonight"), so load again then.
        .task(id: attempt) {
            guard let sixPM = Self.nextSixPM(after: .now) else { return }
            try? await Task.sleep(for: .seconds(sixPM.timeIntervalSinceNow))
            if !Task.isCancelled { attempt += 1 }
        }
    }

    private func follow(shown: Bool) {
        if shown { store.onToday = true } else { leave() }
    }

    /// Another tab took Today's place, or Today closed.
    private func leave() {
        afterDrop?.cancel()
        store.leftToday()
    }

    /// A promise opens its card; a nudge its details sheet. Any day's: a promise on another day opens its card too. A
    /// nudge's sheet answers it, and answering happens on its day, so only today's nudge opens one.
    private func open(_ id: String, board: TodayBoard) {
        guard let item = board.days.lazy.flatMap(\.open).first(where: { $0.id == id }) else { return }
        if let promise = item.promise {
            store.sheet = .card(.edit(promise))
        } else if item.nudge != nil, board.days.first?.open.contains(where: { $0.id == id }) == true {
            store.sheet = .nudge(id)
        }
    }

    /// The flame screen's button: once it has closed, the friend's bubble opens, or their page with nothing on today.
    private func catchUp(with friendId: String) {
        afterDrop?.cancel()
        catchingUp = true
        afterDrop = Task {
            try? await Task.sleep(for: NudgeMotion.Hold.sheetAfterDrop)
            catchingUp = false
            guard !Task.isCancelled, store.sheet == nil, let board = store.board else { return }
            if let bubble = board.lateBubble(for: friendId) {
                open(bubble.id, board: board)
            } else {
                store.friendPage = friendId
            }
        }
    }

    /// A held bubble dropped on an action: the same store call its sheet's button makes. On a later day only a promise
    /// lifts, with Already showed up and Call it off (`HoldAction.actions(for:laterDay:)`).
    private func drop(_ id: String, on action: HoldAction, board: TodayBoard) {
        guard let today = board.days.first,
            let day = board.days.first(where: { $0.open.contains { $0.id == id } }),
            let bubble = day.open.first(where: { $0.id == id }), let item = bubble.answering(on: day.date)
        else { return }
        switch action {
        // "Catch up with Leo" asks what you did, on its sheet.
        case .didIt where bubble.kind == .rhythm: openAfterDrop(id, .nudge(id))
        case .didIt, .showedUp: Task { await store.keep(item) }
        // One tap, as the sheet's Promise (specs/011-one-tap-promise): promised for the nudge's own day. A rhythm
        // nudge, whose day is a real choice, opens its PROMISE FOR row once the bubble has floated home.
        case .promise:
            if bubble.kind == .rhythm {
                openAfterDrop(id, .promiseDay(id))
            } else {
                Task { await store.promise(bubble, on: bubble.nudge?.day ?? today.date, today: today.date) }
            }
        // Show up now on a promise: its sheet, the same way.
        case .showUpNow: openAfterDrop(id, .showUp(id))
        case .skip: Task { await store.skip(item) }
        case .callOff:
            // The bubble floats back first, then the question comes up (on a later day it's free, so it goes at once):
            // unless a sheet opened meanwhile, or the promise left the board, or Today closed.
            afterDrop?.cancel()
            afterDrop = Task {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled, store.sheet == nil,
                    store.board?.days.contains(where: { $0.open.contains { $0.id == id } }) == true
                else { return }
                store.startCallOff(item, today: today.date)
            }
        }
    }

    /// Opens `sheet` once the dropped bubble has floated home (the prototype's 0.3 s): unless a sheet opened meanwhile,
    /// the bubble left the board, or Today closed.
    private func openAfterDrop(_ id: String, _ sheet: TodaySheet) {
        afterDrop?.cancel()
        afterDrop = Task {
            try? await Task.sleep(for: NudgeMotion.Hold.sheetAfterDrop)
            guard !Task.isCancelled else { return }
            store.openAfterDrop(sheet, for: id)
        }
    }

    /// The pill under the strip: the done pills, a change with Undo, a note, or "Couldn't save · Try again", which tries
    /// again when tapped. Each has its own id; its kind says what it can change into in place.
    private var pill: (id: String, kind: String, view: AnyView)? {
        // A pill raised on another tab stays there.
        if let pill = store.pill, pill.tab == .today {
            return (pill.id, "message", AnyView(TodayPill(pill: pill, store: store)))
        }
        guard let toAnswer, toAnswer.count > 0 else { return nil }
        return ("to answer", "to answer", AnyView(ToAnswerPill(toAnswer.count, open: toAnswer.open)))
    }

    /// Today shows with no sheet or page over it.
    private var inSight: Bool { shown && store.sheet == nil && store.friendPage == nil && !checkInOpen }

    /// No full screen of the flame's is on its way either, nor the sheet its button opens.
    private var flameReady: Bool { inSight && !flameFirst && !catchingUp }

    private var flameDue: FlameScreens.Screen? { flameScreens.due(store.board, name: friendName) }

    /// The check-in has had its turn, the board was read since, and nothing covers Today.
    private var screenReady: Bool {
        inSight && store.fresh && !store.settling && !store.covered && !checkInFirst && flame.milestone == nil
    }

    private var fullScreen: Bool { flame.milestone != nil || flameScreens.showing != nil }

    /// "You saved your flame" goes before the all-clear moment, so that waits: also while Today, read again after the
    /// answer, has yet to say whether it saved the flame.
    private var flameFirst: Bool {
        flameScreens.showing != nil || flameDue != nil
            || store.board?.flame?.save?.open == true && store.settling
    }

    /// When the flame can roll up: what it went up to, once Today shows with nothing over it.
    private struct FlameKey: Equatable {
        let wentUp: Flame.WentUp?
        let ready: Bool
    }

    /// The next 6 pm on this phone's clock, today's if it's still ahead.
    nonisolated static func nextSixPM(after now: Date, calendar: Calendar = .current) -> Date? {
        calendar.nextDate(
            after: now, matching: DateComponents(hour: 18, minute: 0, second: 0), matchingPolicy: .nextTime)
    }
}

extension TodayView {
    /// Today from the server's board. Photo circles show the friend's contact photo, or initials when there's none;
    /// the streak is the server's (at 0 the header shows the stars alone); the stars are your total, or this week's
    /// against its limit near it (`week`). `asking` is the promise a question is about, faint until it's promised.
    init(
        board: TodayBoard, photos: ContactPhotos, stars: Int, week: Int? = nil, weekLimit: Int? = nil,
        onMenu: @escaping () -> Void,
        onStreak: @escaping (StreakStarsSide) -> Void = { _ in },
        onOpen: ((String) -> Void)? = nil, onDrop: ((String, HoldAction) -> Void)? = nil,
        onLift: @escaping () -> Void = {}, onDayShown: @escaping (String?) -> Void = { _ in },
        goToDay: Int? = nil, onWentToDay: @escaping () -> Void = {},
        pill: (id: String, kind: String, view: AnyView)?, moment: TodayStore.Moment? = nil,
        clears: Int = 0, clearing: Bool = false, covered: Bool = false,
        undos: Int = 0, streak: Int? = nil, streakGlow: Bool = false,
        sentAway: @escaping (String) -> Bool = { _ in false },
        asking: (item: TodayBoard.Item, promised: Bool)? = nil
    ) {
        let face = { (face: TodayBoard.Day.Face) in
            StripFace(name: face.name, photo: photos.photo(for: face.contactId), count: face.count)
        }
        let today = board.days.first
        // On today a friend's photo stays grey until none of their bubbles that count is open (`TodayBoard.Day.left`).
        let todayFace = { (face: TodayBoard.Day.Face) in
            StripFace(
                name: face.name, photo: photos.photo(for: face.contactId), count: face.count,
                left: today?.left(for: face.friendID) ?? 0)
        }
        let bubble = { (item: TodayBoard.Item) in
            // A server from before these rules sends no weekly limit, and its own stars show.
            let upTo = weekLimit == nil ? nil : item.starsUpTo
            let day = today?.date ?? ""
            var bubble = Bubble(
                id: item.id, kind: item.kind, eyebrow: item.bubbleEyebrow(on: day), title: item.bubbleTitle,
                subline: item.bubbleLine,
                stars: upTo ?? item.starsShown,
                // The API sends a friend's short name only, so it also gives the initials.
                people: item.friends.map {
                    Bubble.Person(name: $0.shortName, shortName: $0.shortName, photo: photos.photo(for: $0.contactId))
                }, reminds: item.promise?.reminds == true)
            bubble.label = item.bubbleLabel(on: day)
            bubble.nudgeSays = item.nudgeSays
            bubble.starsUpTo = upTo != nil
            return bubble
        }
        var open = (today?.open ?? []).map(bubble)
        // Last, so the others keep their spots; and only where there's one free: a fifth would move them to the strip.
        if let asking, open.count < Self.spots.count, !open.contains(where: { $0.id == asking.item.id }) {
            var asked = bubble(asking.item)
            asked.asking = !asking.promised
            open.append(asked)
        }
        self.init(
            date: Self.headerDate(today?.date ?? ""),
            bubbles: open,
            todayFaces: (today?.countedFaces ?? []).map(todayFace),
            streak: streak ?? board.streak, stars: stars, done: today?.done ?? 0, total: today?.total ?? 0,
            days: board.days.dropFirst().map { day in
                StripDay(id: day.date, name: day.name, faces: day.faces.map(face))
            },
            nextDays: board.days.dropFirst().map { ($0.date, $0.open.map(bubble)) },
            onMenu: onMenu, onOpen: onOpen, onDrop: onDrop, onLift: onLift, onDayShown: onDayShown,
            goToDay: goToDay, onWentToDay: onWentToDay, pill: pill,
            moment: moment,
            day: today?.date ?? "", clears: clears, clearing: clearing, covered: covered, undos: undos)
        self.bonusOnOffer = Set(
            board.days.dropFirst().flatMap(\.open).filter { $0.promise?.keptYourWord == true }.map(\.id))
        self.week = week
        self.weekLimit = weekLimit
        self.flame = board.flame?.state
        self.daysLate = board.flame?.daysLate ?? 0
        let names = Dictionary(
            (today?.open ?? []).flatMap(\.friends).map { ($0.id, $0.shortName) },
            uniquingKeysWith: { first, _ in first })
        self.lastDay = board.flame?.lastDayWords(promised: board.latePromises) { names[$0] }
        self.onStreak = onStreak
        self.streakGlow = streakGlow
        self.sentAway = sentAway
    }

    /// "2026-12-08" → "Tue, Dec 8", a day's name on the strip's card.
    static func headerDate(_ date: String) -> String {
        let parsed = Date.ISO8601FormatStyle().year().month().day().dateSeparator(.dash)
        guard let day = try? parsed.parse(date) else { return date }
        // The date is a calendar day, not a moment: read and written in UTC so no time zone moves it.
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        style.timeZone = .gmt
        style.locale = Locale(identifier: "en_US")
        return day.formatted(style)
    }
}

/// The pill under the day strip, from Today's store: the done pills, a change with Undo, a note, or "Couldn't save ·
/// Try again", which tries again when tapped. Shown on Today, and on Coming up for a card opened
/// there.
struct TodayPill: View {
    let pill: TodayStore.Pill
    let store: TodayStore

    /// Always one `ToastStack`, whatever the message, so the next one changes the pill in place.
    var body: ToastStack {
        let undo = pill.undo.map { change -> () -> Void in { Task { await store.undo(change) } } }
        switch pill.kind {
        case .done(let kind, let words, let stars, let bonus, let noStars, let weekFull):
            return DoneToast(
                kind, with: words, stars: stars > 0 ? stars : nil, noStarsBecause: noStars,
                keptYourWord: bonus > 0 ? bonus : nil, weekFull: weekFull, undo: undo ?? {}
            ).stack(message: pill.id)
        case .note(let title, let detail, let sentence):
            return only(Toast(title, detail: detail, ownWords: !sentence, undo: undo))
        case .renewed(let words):
            return only(Toast(words, systemImage: "arrow.triangle.2.circlepath"))
        case .promised(let day, let id, let renewsRhythm):
            if renewsRhythm {
                return only(
                    Toast(
                        "Promised for \(day) · renews rhythm", systemImage: "arrow.triangle.2.circlepath", undo: undo))
            }
            return only(
                Toast(
                    "Promised for \(day)", systemImage: "calendar.badge.checkmark",
                    next: .init("Add a time") { store.addTime(id) }, undo: undo))
        case .couldntSave:
            return only(Toast("Couldn't save · Try again", systemImage: "arrow.clockwise", tap: tryAgain))
        case .couldntSaveChange(let words):
            return only(
                Toast(
                    "Couldn't save your change · Try again", detail: words, ownWords: true,
                    systemImage: "arrow.clockwise",
                    tap: tryAgain))
        }
    }

    private func only(_ toast: Toast) -> ToastStack { ToastStack(toast, message: pill.id) }

    private func tryAgain() { Task { await store.tryAgain() } }
}
