import NudgeUI
import SwiftUI

extension View {
    /// Today's one presentation for all its sheets, over either tab.
    func todaySheet(
        _ store: TodayStore, photos: ContactPhotos, friends: FriendsStore, waits: @autoclosure @escaping () -> Bool
    ) -> some View {
        nudgeSheet(
            isPresented: Binding {
                store.sheet != nil && !waits()
            } set: {
                // iOS can write this too when a sheet closes to wait, and it would never come back.
                if !$0, !waits() { store.sheet = nil }
            },
            height: store.sheetShown?.height ?? .fit, id: store.sheetShownId
        ) {
            if let sheet = store.sheetShown, let id = store.sheetShownId {
                TodaySheetView(sheet: sheet, store: store, photos: photos, friends: friends).id(id)
                    // Answered: nothing on it does more as it slides away.
                    .environment(\.nudgeSheetIsOpen, SheetIsOpen(id) { store.sheet != nil && store.sheetShownId == id })
                    .allowsHitTesting(store.sheet != nil)
            }
        }
    }
}

/// The sheet Today's store asks for (`TodaySheet`), drawn over either tab.
struct TodaySheetView: View {
    let sheet: TodaySheet
    let store: TodayStore
    let photos: ContactPhotos
    let friends: FriendsStore

    var body: some View {
        switch sheet {
        case .card(let mode):
            PromiseSheet(mode, store: store, photos: photos, friends: friends) { store.sheet = nil }
        case .cantMakeIt(let promise):
            CantMakeItSheet(promise: promise, store: store, photos: photos)
        case .stillWant(let promise, let flameOut):
            StillWantSheet(promise: promise, flameOut: flameOut, store: store)
        case .stopRepeating(let promise):
            StopRepeatingSheet(promise: promise, store: store)
        case .changeRepeat(let promise, let question):
            ChangeRepeatSheet(promise: promise, question: question, store: store)
        case .dayTaken(let promise, let day):
            DayTakenSheet(promise: promise, day: day, store: store)
        case .newDay(let promise, let cancelled, let flameOut):
            NewDaySheet(promise: promise, cancelled: cancelled, flameOut: flameOut, store: store, photos: photos)
        case .askedDay(let question):
            AskedDaySheet(question: question, store: store)
        case .askedEvery(let asked):
            RepeatAskSheet(asked: asked, store: store, photos: photos)
        case .count(let asked):
            CountAskSheet(asked: asked, store: store, photos: photos, friends: friends)
        case .wasThatIt(let asked, let next, let log):
            let next = next.map { TodaySheet.remember($0) }
            WasThatItSheet(asked: asked, photos: photos, friends: friends) {
                store.sheet = next
                Task { await store.thatWasIt(asked) }
            } no: {
                store.sheet = next
                Task { await log() }
            }
        case .alreadyPromised(let asked, let make):
            AlreadyPromisedSheet(asked: asked, photos: photos, friends: friends) {
                store.sheet = .card(.edit(asked.promise))
            } another: {
                store.sheet = nil
                Task { await make() }
            }
        case .nudge(let id):
            NudgeDetailsSheet(id: id, store: store, photos: photos, friends: friends)
        case .showUp(let id, let kind):
            ShowUpSheet(id: id, opened: kind, store: store, photos: photos, friends: friends)
        case .welcomeBack(let waiting):
            WelcomeBackHost(waiting: waiting, store: store, photos: photos, friends: friends)
        case .remember(let ask):
            RememberHost(ask: ask, store: store)
        case .stillWantNudge(let asked):
            StillWantNudgeSheet(asked: asked, store: store)
        case .streak(let side):
            StreakAndStarsSheet(
                api: store.api, today: store.board?.days.first?.date ?? "", flame: store.board?.flame,
                promised: store.board?.latePromises ?? [],
                noRhythms: !friends.all.isEmpty && friends.all.allSatisfy { $0.rhythmDays == nil },
                name: { id in friends.all.first { $0.id == id }?.name ?? store.board?.name(ofFriend: id) },
                opensOn: side, onNext: { store.startANewFlame($0) })
        case .reminder(let friendId, let day, let what, let details, let fromBubbleId):
            ReminderSheet(
                friendId: friendId, day: day, what: what, details: details, fromBubbleId: fromBubbleId, store: store,
                photos: photos, friends: friends
            ) { store.sheet = nil }
        case .keepReminder(let reminder, let ping):
            KeepReminderSheet(reminder: reminder, ping: ping, store: store)
        case .deleteRepeating(let reminder):
            DeleteRepeatingSheet(reminder: reminder, store: store)
        case .editReminder(let reminder, let what, let page):
            ReminderSheet(editing: reminder, what: what, page: page, store: store, photos: photos, friends: friends) {
                store.sheet = nil
            }
        }
    }
}

/// "I can't make it", from its day on (specs/008-stars-streak, "The streak"): calling it off then is letting go, so it
/// says what that costs first, with Keep the promise as the main button. "Sam cancelled" (one for each friend still on
/// it, with their face and "Costs nothing") is free. Both are bordered options, never maroon (Tim, 2026-12-14).
struct CantMakeItSheet: View {
    let promise: PromiseItem
    let store: TodayStore
    let photos: ContactPhotos

    var body: some View {
        let flame = store.sheetBoard?.flameToLose ?? 0
        let today = store.board?.days.first?.date
        // The server takes "Mom cancelled" for 6 days after it.
        let canCancel = LocalDay.adding(6, to: promise.day) >= today ?? promise.day
        NudgeSheet(
            eyebrow: promise.line, eyebrowEnd: "· \(Self.when(promise.day, today: today))",
            title: "Call off this promise?",
            message: Self.message(
                flame: flame, friends: promise.openFriends.map { plainName($0.shortName) }, canCancel: canCancel)
        ) {
            NudgeButton("Keep the promise") { store.sheet = nil }
            ForEach(canCancel ? promise.openFriends : [], id: \.id) { friend in
                NudgeButton(
                    "\(plainName(friend.shortName)) cancelled", detail: "Costs nothing",
                    person: Bubble.Person(name: friend.shortName, photo: photos.photo(for: friend.contactId)),
                    kind: .setAside
                ) {
                    // The next sheet opens once it's saved, so "Went anyway" or a new day can't reach Nudge first.
                    store.sheet = nil
                    Task { await store.friendCancelled(promise, friend: friend) }
                }
            }
            NudgeButton(
                "Call it off", detail: Self.detail(flame: flame, friends: promise.openFriends.count),
                systemImage: "xmark", kind: .setAside
            ) {
                store.sheet = nil
                Task { await store.callOff(promise, onItsDay: true) }
            }
        }
    }

    /// "Today", or "1 day late".
    nonisolated static func when(_ day: String, today: String?) -> String {
        guard let today, day < today else { return "Today" }
        var late = 1
        while LocalDay.adding(late, to: day) < today { late += 1 }
        return TodayBoard.Item.late(late)
    }

    /// Both ways out: "This puts out your 22-day flame, and Mom shows Drifting. If Mom cancelled, it costs nothing."
    /// A promise with no friend on it can't make anyone late, so it only counts as a miss.
    nonisolated static func message(flame: Int, friends names: [String], canCancel: Bool = true) -> String {
        guard let last = names.last else { return "It counts as a miss." }
        let who = names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " or " + last
        let cost = LetGoWords.cost(flame: flame, names: names)
        return canCancel ? "\(cost) If \(who) cancelled, it costs nothing." : cost
    }

    nonisolated static func detail(flame: Int, friends: Int) -> String {
        flame > 0 && friends > 0 ? "Puts out your flame" : "Counts as a miss"
    }
}

/// "Still want to…?", right after Call it off (the final Sheet/call-off · still want to?): Pick a new day, Remind me (a
/// reminder for today, saved at once) or Skip. Swiping it away skips it.
struct StillWantSheet: View {
    let promise: PromiseItem
    /// Calling it off put the flame out.
    let flameOut: Bool
    let store: TodayStore
    @Environment(PushNotifications.self) private var push: PushNotifications?

    var body: some View {
        NudgeSheet(
            eyebrow: promise.line, eyebrowEnd: flameOut ? "· Let go" : "· Called off", title: "Still want to?",
            message: flameOut
                ? "A new day won't bring the flame back, but you can still do it."
                : "Not today, but maybe another day this week?"
        ) {
            NudgeButton("Pick a new day") { store.sheet = .newDay(promise, cancelled: nil, flameOut: flameOut) }
            HStack(spacing: NudgeSpace.xl) {
                NudgeButton("Remind me", kind: .quiet) {
                    store.sheet = nil
                    // A reminder is for one friend or Just me: with several friends it's Just me, in the promise's words.
                    let friendId = promise.friends.count == 1 ? promise.friends.first?.id : nil
                    let push = push
                    Task {
                        await store.remindMe(
                            friendId: friendId, what: promise.text, askPush: { await push?.askAfterSave() })
                    }
                }
                NudgeButton("Skip", kind: .quiet) { store.sheet = nil }
            }
        }
    }
}

/// Pick a new day (the final Sheet/pick-a-new-day; after "Sam cancelled", board "Exploring · F4 promises", f, option C,
/// wording 1): the next 7 days as tiles, "Another date…" for the month, and "Promise it · Fri, Dec 11", which makes a
/// new promise that makes up for this one. After "Sam cancelled", a quiet "Went anyway? Mark it done" keeps Sam's part
/// ("I went anyway": stars and a streak day, not a catch-up with Sam).
struct NewDaySheet: View {
    let promise: PromiseItem
    let cancelled: PromiseItem.Friend?
    /// Calling it off put the flame out.
    let flameOut: Bool
    let store: TodayStore
    let photos: ContactPhotos
    @State private var day: String?

    private var today: String { store.board?.days.first?.date ?? promise.day }

    var body: some View {
        NudgeSheet(
            eyebrow: promise.line,
            eyebrowEnd: "· "
                + (cancelled.map { "\(plainName($0.shortName)) cancelled" } ?? (flameOut ? "Let go" : "Called off")),
            title: cancelled.map { "\(plainName($0.shortName)) can't make it. Another day?" } ?? "Pick a new day",
            message: cancelled == nil ? nil : "Plans change. Pick one that works for you both."
        ) {
            DayChoice(day: $day, today: today)
        } footer: {
            NudgeButton(DayChoice.promiseIt(day)) {
                guard let day else { return }
                store.sheet = nil
                Task { await store.newDay(promise, day: day, cancelled: cancelled) }
            }
            .disabled(day == nil)
            // The server marks a cancelled part done only on its day.
            if let cancelled, !store.isLate(promise) {
                NudgeButton("Went anyway? Mark it done", kind: .quiet) {
                    store.sheet = nil
                    Task { await store.keep(promise, friendIds: [cancelled.id]) }
                }
            } else {
                NudgeButton("Skip", kind: .quiet) { store.sheet = nil }
            }
        }
    }
}

/// A promise's day in a sheet: the next 7 days as tiles, and "Another date…" for the month.
struct DayChoice: View {
    @Binding var day: String?
    let today: String
    @State private var calendarShown = false
    @Environment(\.nudgeSheetExpanded) private var expanded

    var body: some View {
        if calendarShown {
            DayPicker(
                selection: Binding {
                    day ?? LocalDay.adding(1, to: today)
                } set: {
                    day = $0
                }, today: today,
                plans: [:])
        } else {
            DayTiles(selection: $day, days: DayTiles.week(after: today))
            NudgeButton("Another date…", systemImage: "calendar", kind: .outlined) {
                if day == nil { day = LocalDay.adding(1, to: today) }
                calendarShown = true
                // Full height for the month, so paging to a month with six weeks doesn't move the arrows.
                expanded?.wrappedValue = true
            }
            .fixedSize()
        }
    }

    /// "Promise it · Fri, Dec 11", the button under it.
    static func promiseIt(_ day: String?) -> String {
        guard let day else { return "Promise it" }
        return "Promise it · \(LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day()))"
    }
}

/// What "Still want to do this?" asks about: your words on a rhythm nudge another catch-up renewed.
struct StillWantNudge: Equatable {
    let bubbleId: String
    /// "Caught up with Noah · next due Dec 16", the sheet's top line.
    let renewed: String
    let text: String
    let friend: PromiseItem.Friend

    /// The top line in two parts, so the due day always shows whole after a long name: "Caught up with Noah"
    /// and "· next due Dec 16".
    var eyebrow: (words: String, end: String?) {
        guard let cut = renewed.range(of: " · ", options: .backwards) else { return (renewed, nil) }
        return (String(renewed[..<cut.lowerBound]), "· " + renewed[cut.upperBound...])
    }
}

/// "Still want to do this?", after another catch-up renewed a rhythm nudge in your own words (the final
/// Sheet/rhythm-kept · still want to?): Make it a promise (your words, for the same friend), Remind me (your words, a
/// reminder for that friend today, saved at once) or Skip. Swiping it away skips it. Nudge's own words just go, so they never ask.
struct StillWantNudgeSheet: View {
    let asked: StillWantNudge
    let store: TodayStore
    @Environment(PushNotifications.self) private var push: PushNotifications?

    var body: some View {
        NudgeSheet(
            eyebrow: asked.eyebrow.words, eyebrowEnd: asked.eyebrow.end,
            title: "You're caught up with \(plainName(asked.friend.shortName)). Still want to do this?"
        ) {
            NudgeField("You wrote") {
                Text(asked.text).font(NudgeFont.text).foregroundStyle(NudgeColor.ink)
            }
        } footer: {
            NudgeButton("Make it a promise", systemImage: "calendar.badge.plus") {
                store.sheet = .card(.new([asked.friend], text: asked.text))
            }
            NudgeButton("Remind me", systemImage: "bell", kind: .outlined) {
                store.sheet = nil
                let push = push
                Task {
                    await store.remindMe(
                        friendId: asked.friend.id, what: asked.text, askPush: { await push?.askAfterSave() })
                }
            }
            NudgeButton("Skip", kind: .quiet) { store.sheet = nil }
        }
    }
}
