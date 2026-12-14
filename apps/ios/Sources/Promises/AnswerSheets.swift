import NudgeUI
import SwiftUI

/// The sheet Today's store asks for (`TodaySheet`), drawn by HomeView over either tab.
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
            CantMakeItSheet(promise: promise, store: store)
        case .stillWant(let promise):
            StillWantSheet(promise: promise, store: store)
        case .newDay(let promise, let cancelled):
            NewDaySheet(promise: promise, cancelled: cancelled, store: store, photos: photos)
        case .nudge(let id):
            NudgeDetailsSheet(id: id, store: store, friends: friends)
        case .stillWantNudge(let asked):
            StillWantNudgeSheet(asked: asked, store: store)
        }
    }
}

/// "I can't make it", on its day (spec F4, "Editing" and section 5; the final Sheet/call-off): calling it off today
/// counts as broken, so it asks first, with Keep the promise as the main button. "Sam cancelled" (one for each friend
/// still on it) costs nothing. A promise to yourself has no "… cancelled". The pip and streak lines are F7's.
struct CantMakeItSheet: View {
    let promise: PromiseItem
    let store: TodayStore

    var body: some View {
        NudgeSheet(eyebrow: "\(promise.withWhom) · Today") {
            Text("Call off this promise?").font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
            Text("It's today, so calling it off counts as a broken promise.").font(NudgeFont.text)
                .foregroundStyle(NudgeColor.inkSoft)
        } footer: {
            NudgeButton("Keep the promise") { store.sheet = nil }
            NudgeButton("Call it off", systemImage: "xmark", kind: .setAside) {
                store.sheet = nil
                Task { await store.callOff(promise, onItsDay: true) }
            }
            ForEach(promise.openFriends, id: \.id) { friend in
                NudgeButton("\(friend.shortName) cancelled", kind: .quiet) {
                    // The next sheet opens once it's saved, so "Went anyway" or a new day can't reach Nudge first.
                    store.sheet = nil
                    Task { await store.friendCancelled(promise, friend: friend) }
                }
            }
        }
    }
}

/// "Still want to…?", right after Call it off (the final Sheet/call-off · still want to?): Pick a new day, Remind me
/// (reminders come with F11, so it says so) or Skip. Swiping it away skips it.
struct StillWantSheet: View {
    let promise: PromiseItem
    let store: TodayStore

    var body: some View {
        NudgeSheet(eyebrow: "\(promise.withWhom) · Called off") {
            Text("Still want to?").font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
            Text("Not today, but maybe another day this week?").font(NudgeFont.text)
                .foregroundStyle(NudgeColor.inkSoft)
        } footer: {
            NudgeButton("Pick a new day") { store.sheet = .newDay(promise, cancelled: nil) }
            HStack(spacing: NudgeSpace.xl) {
                NudgeButton("Remind me", kind: .quiet) {
                    store.sheet = nil
                    store.show(.soon)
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
    let store: TodayStore
    let photos: ContactPhotos
    @State private var day: String?
    @State private var calendarShown = false
    @Environment(\.nudgeSheetExpanded) private var expanded

    private var today: String { store.board?.days.first?.date ?? promise.day }

    var body: some View {
        NudgeSheet(eyebrow: "\(promise.withWhom) · \(cancelled.map { "\($0.shortName) cancelled" } ?? "Called off")") {
            if let cancelled {
                Text("\(cancelled.shortName) can't make it. Another day?").font(NudgeFont.heading)
                    .foregroundStyle(NudgeColor.ink)
                Text("Plans change. Pick one that works for you both.").font(NudgeFont.text)
                    .foregroundStyle(NudgeColor.inkSoft)
            } else {
                Text("Pick a new day").font(NudgeFont.heading).foregroundStyle(NudgeColor.ink)
            }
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
        } footer: {
            NudgeButton(
                day.map {
                    "Promise it · \(LocalDay.words($0, .dateTime.weekday(.abbreviated).month(.abbreviated).day()))"
                } ?? "Promise it"
            ) {
                guard let day else { return }
                store.sheet = nil
                Task { await store.newDay(promise, day: day) }
            }
            .disabled(day == nil)
            if let cancelled {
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

/// What "Still want to do this?" asks about: your words on a rhythm nudge another catch-up renewed.
struct StillWantNudge: Equatable {
    let bubbleId: String
    /// "Rhythm with Noah renewed · next due Dec 16", the sheet's top line.
    let renewed: String
    let text: String
    let friend: PromiseItem.Friend
}

/// "Still want to do this?", after another catch-up renewed a rhythm nudge in your own words (the final
/// Sheet/rhythm-kept · still want to?): Make it a promise (your words, for the same friend), Remind me (reminders come
/// with F11, so it says so) or Skip. Swiping it away skips it. Nudge's own words just go, so they never ask.
struct StillWantNudgeSheet: View {
    let asked: StillWantNudge
    let store: TodayStore

    var body: some View {
        NudgeSheet(eyebrow: asked.renewed) {
            Text("That counted as your catch-up. Still want to do this?").font(NudgeFont.heading)
                .foregroundStyle(NudgeColor.ink)
            NudgeField("You wrote this on \(asked.friend.shortName)'s rhythm bubble") {
                Text(asked.text).font(NudgeFont.text).foregroundStyle(NudgeColor.ink)
            }
        } footer: {
            NudgeButton("Make it a promise", systemImage: "calendar.badge.plus") {
                store.sheet = .card(.new([asked.friend], text: asked.text))
            }
            NudgeButton("Remind me", systemImage: "bell", kind: .outlined) {
                store.sheet = nil
                store.show(.soon)
            }
            NudgeButton("Skip", kind: .quiet) { store.sheet = nil }
        }
    }
}
