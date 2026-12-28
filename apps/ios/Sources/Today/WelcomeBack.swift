import Foundation
import NudgeUI
import SwiftUI

/// A Show up now that sent you out of Nudge (to Messages, a call or Directions), kept on the phone so welcome back can
/// ask how it went (specs/007-hold-drop, "What you can do" 3). Nothing of it goes to the server.
struct WaitingShowUp: Codable, Equatable {
    let bubbleId: String
    /// Whose part "We talked" finishes: the friend texted or called when the bubble is for several; nil, everyone on
    /// it (Directions, or a bubble for one friend).
    let friendIds: [String]?
    /// The Nudge day it started on ("YYYY-MM-DD"; a Nudge day starts at 3 AM). Welcome back asks only on that day.
    let day: String
    /// Text or Call, tapped on a due friend's sheet; nil, the bubble's own kind.
    var kind: CountsAs?
    /// Nudge went to the background since it started: you really left for Messages, the call or Maps, rather than
    /// cancelling the system's "Call Noah?" and staying.
    var left = false
}

/// The waiting Show up now, on this phone. One at a time: a newer one takes its place.
struct ShowUpMemory {
    var defaults = UserDefaults.standard
    private static let key = "waitingShowUp"

    func read() -> WaitingShowUp? {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(WaitingShowUp.self, from: $0) }
    }

    func save(_ waiting: WaitingShowUp) {
        defaults.set(try? JSONEncoder().encode(waiting), forKey: Self.key)
    }

    func clear() { defaults.removeObject(forKey: Self.key) }
}

/// Nudge's day for a moment, by the phone's clock and time zone: it starts at 3 AM, so 1:30 AM is still yesterday.
enum NudgeDay {
    static func of(_ now: Date) -> String {
        date(at: now).formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
    }

    /// A moment on the calendar date Nudge's day has: 1:30 AM Tuesday gives one on Monday.
    static func date(at now: Date, calendar: Calendar = .current) -> Date {
        // By the clock, not three hours back: on the day clocks go forward, 3 AM is only two hours after midnight.
        guard isPastMidnight(now, calendar: calendar) else { return now }
        return calendar.date(byAdding: .day, value: -1, to: now) ?? now
    }

    /// Midnight to 3 AM: the date has changed and Nudge's day hasn't ended yet.
    static func isPastMidnight(_ now: Date, calendar: Calendar = .current) -> Bool {
        calendar.component(.hour, from: now) < BottomLine.dayStartsAtHour
    }

    /// The next 3 AM.
    static func end(after now: Date, calendar: Calendar = .current) -> Date? {
        calendar.nextDate(
            after: now, matching: DateComponents(hour: BottomLine.dayStartsAtHour, minute: 0, second: 0),
            matchingPolicy: .nextTime)
    }
}

/// Welcome back's words for a waiting Show up now (frame `Show up · C · welcome back`). Never "he" or "she": the app
/// doesn't know, so "Didn't reach Noah", not the frame's "Didn't reach him".
struct WelcomeBackWords {
    let showUp: ShowUp
    /// Today's date on the board: a promise shown up for ahead of its day stays on that day, not "open today".
    let today: String?
    let friendIds: [String]?

    /// The friends it covers, as the board names them.
    var friends: [TodayBoard.Friend] {
        guard let friendIds else { return showUp.item.friends }
        return showUp.item.friends.filter { friendIds.contains($0.id) }
    }

    private var names: String { PromiseItem.joined(friends.map { plainName($0.shortName) }) }

    var question: String { "How did it go with \(names)?" }
    var notReached: String { "Didn't reach \(names)" }

    /// What not reaching them means: nothing is saved, and the bubble stays as it was.
    var foot: String {
        let stays =
            !showUp.isPromise
            ? "It stays on Today"
            : showUp.answering.day == today ? "The promise stays open today" : "The promise stays on Today"
        return showUp.kind == .call ? "No answer? \(stays)" : "Not yet? \(stays)"
    }
}

/// Welcome back over Today, from Today's board by the bubble's id: once the bubble is answered elsewhere it closes by
/// itself. "We talked" (the kind's words) is F4's done, for the friends it covered only; "Didn't reach Noah" and "Not
/// yet" save nothing.
struct WelcomeBackHost: View {
    let waiting: WaitingShowUp
    let store: TodayStore
    let photos: ContactPhotos
    let friends: FriendsStore

    var body: some View {
        if let showUp = store.sheetBoard?.showUp(waiting.bubbleId, as: waiting.kind) {
            let words = WelcomeBackWords(
                showUp: showUp, today: store.board?.days.first?.date, friendIds: waiting.friendIds)
            let face = words.friends.first ?? showUp.item.friends.first
            WelcomeBackSheet(
                person: Bubble.Person(
                    name: face.map(fullName) ?? "", shortName: face?.shortName,
                    photo: photos.photo(for: face?.contactId)),
                question: words.question, done: showUp.doneWords, notReached: words.notReached, foot: words.foot,
                onDone: {
                    // Then anything to remember, after a text, a call or a meet-up.
                    store.logOrAsk(
                        showUp.item, as: showUp.kind, friendIds: waiting.friendIds,
                        then: RememberAsk.after(showUp, friendIds: waiting.friendIds)
                    ) {
                        await store.finish(showUp, friendIds: waiting.friendIds)
                    }
                },
                onNotReached: { store.sheet = nil },
                onNotYet: { store.sheet = nil })
        } else {
            Color.clear.onAppear { store.sheet = nil }
        }
    }

    /// The friend's whole name for their initials, as Friends has it; the bubble's short name before Friends loads.
    private func fullName(_ friend: TodayBoard.Friend) -> String {
        friends.all.first { $0.id == friend.id }?.initialsName ?? friend.shortName
    }
}
