import NudgeUI
import SwiftUI

/// "You promised to call Mom today. Was this that call?" (specs/008-stars-streak, "Was this that call?"; Tim,
/// 2026-12-26): what you're logging is of the kind you promised, so it may be the promise.
struct WasThatIt {
    let promise: PromiseItem
    /// Who you did it with and promised it to: only their part is kept.
    let friends: [PromiseItem.Friend]
    /// The day it happened when that's an earlier one; nil is today.
    let day: String?
    let today: String
    /// The nudge you ticked off, which Yes answers too. nil for "Catch up with Mom": keeping the promise answers that.
    let nudgeId: String?

    /// Every part still open is one you logged, so the whole promise is kept.
    var friendIds: [String]? {
        let ids = friends.map(\.id)
        return promise.openFriends.allSatisfy { ids.contains($0.id) } ? nil : ids
    }

    var title: String {
        let names = PromiseItem.joined(friends.map { plainName($0.shortName) })
        return "You promised to \(KindWords.doing(promise.countsAs, with: names)) "
            + "\(PromisedDay.words(promise.day, today: today)). \(question)"
    }

    /// "Was this that dinner?" would need the promise's own words, which can be anything: only a call and a text have
    /// a word of their own.
    private var question: String {
        switch promise.countsAs {
        case .call: "Was this that call?"
        case .text: "Was this that text?"
        case .meetUp, .play, .give, .help, .thinkOfThem: "Was this it?"
        }
    }
}

/// The day of a promise in a sentence: "today", "tomorrow", "on Fri", "on Fri Dec 18" from a week away, before or after.
enum PromisedDay {
    static func words(_ day: String, today: String) -> String {
        if day < LocalDay.adding(-6, to: today) {
            let date = LocalDay.words(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
            return "on " + date.replacingOccurrences(of: ",", with: "")
        }
        let words = MoveCost.words(day, today: today)
        return ["today", "tomorrow"].contains(words) ? words : "on \(words)"
    }
}

extension TodayStore {
    /// The question about what you did with `friendIds`; nil when none of them has an open promise of that kind due
    /// today or late that can be kept on `day`. Of several, the one longest late.
    func wasThatIt(
        _ kind: CountsAs, with friendIds: [String], on day: String? = nil, ticked nudge: TodayBoard.Item? = nil
    ) -> WasThatIt? {
        guard let today = board?.days.first else { return nil }
        let day = day == today.date ? nil : day
        let fits = today.open.compactMap { item -> PromiseItem? in
            guard let promise = item.promise, promise.countsAs == kind, promise.day <= today.date,
                promise.openFriends.contains(where: { friendIds.contains($0.id) })
            else { return nil }
            // An earlier day only keeps a late one, from the day the server says.
            if let day { return item.doneFrom.map { $0 <= day } == true ? promise : nil }
            return promise
        }
        guard let promise = fits.min(by: { $0.day < $1.day }) else { return nil }
        return WasThatIt(
            promise: promise, friends: promise.openFriends.filter { friendIds.contains($0.id) }, day: day,
            today: today.date, nudgeId: nudge?.kind == .rhythm ? nil : nudge?.id)
    }

    /// Something you did, from a sheet: the question takes the sheet's place, or it closes (or asks `next`) and what
    /// you did is saved with `log`. `next` waits for either answer.
    func logOrAsk(
        _ kind: CountsAs, with friendIds: [String], on day: String? = nil, ticked nudge: TodayBoard.Item? = nil,
        then next: RememberAsk? = nil, log: @escaping @MainActor () async -> Void
    ) {
        if let asked = wasThatIt(kind, with: friendIds, on: day, ticked: nudge) {
            sheet = .wasThatIt(asked, then: next, log: log)
            return
        }
        sheet = next.map { .remember($0) }
        Task { await log() }
    }

    /// Done on a bubble. A promise's own done never asks: it's that promise you're keeping.
    func logOrAsk(
        _ item: TodayBoard.Item, as kind: CountsAs, friendIds: [String]? = nil, on day: String? = nil,
        then next: RememberAsk? = nil, log: @escaping @MainActor () async -> Void
    ) {
        let ids = item.promise == nil ? friendIds ?? item.friends.map(\.id) : []
        logOrAsk(kind, with: ids, on: day, ticked: item, then: next, log: log)
    }

    /// Yes, that was it: the promise is kept the normal way, and what you logged isn't saved as well.
    func thatWasIt(_ asked: WasThatIt) async {
        await keep(asked.promise, friendIds: asked.friendIds, on: asked.day, ticked: asked.nudgeId)
    }
}

/// The question. Closing it saves nothing.
struct WasThatItSheet: View {
    let asked: WasThatIt
    let photos: ContactPhotos
    let friends: FriendsStore
    let yes: () -> Void
    let no: () -> Void

    var body: some View {
        let first = asked.friends.first
        NudgeSheet {
            FriendSheetTop(
                asked.title, detail: asked.promise.titleWithTime,
                name: friends.all.first { $0.id == first?.id }?.initialsName ?? first?.shortName ?? "",
                photo: photos.photo(for: first?.contactId))
        } footer: {
            NudgeButton("Yes, that was it", action: yes)
            NudgeButton("No, keep my promise", kind: .choice, action: no)
        }
        .modifier(QuestionBackground())
    }
}

/// White in light, as a sheet at full height is, so a maroon button under a question's glass never glows through its
/// words. Dark's sheets are near-black already.
struct QuestionBackground: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        if scheme == .dark {
            content
        } else {
            content.presentationBackground(NudgeColor.paper)
        }
    }
}
