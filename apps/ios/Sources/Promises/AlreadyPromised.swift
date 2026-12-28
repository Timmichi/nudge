import NudgeUI
import SwiftUI

/// "You already promised to call Mom on Fri." (specs/008-stars-streak, "A second promise of the same kind"; Tim,
/// 2026-12-27): you're about to make a promise of a kind you already promised them for that day.
struct AlreadyPromised {
    let promise: PromiseItem
    /// Who the new one is for that it's already promised to.
    let friends: [PromiseItem.Friend]
    let today: String

    /// nil when none of `promises` is that kind for one of them on the new promise's day, or on any of its dates when it
    /// repeats. It names the first.
    init?(
        _ kind: CountsAs, with friendIds: [String], on day: String, repeats: PromiseCalls.RepeatDates? = nil,
        among promises: [PromiseItem], today: String
    ) {
        let theirs = { (promise: PromiseItem) in promise.openFriends.filter { friendIds.contains($0.id) } }
        let sameDay = promises.filter { repeats?.comesOn($0.day) ?? ($0.day == day) }
        let fits = sameDay.filter { $0.countsAs == kind && !theirs($0).isEmpty }
        guard let promise = fits.min(by: { $0.day < $1.day }) else { return nil }
        self.promise = promise
        self.friends = theirs(promise)
        self.today = today
    }

    var title: String {
        let names = PromiseItem.joined(friends.map { plainName($0.shortName) })
        return "You already promised to \(KindWords.doing(promise.countsAs, with: names)) "
            + "\(PromisedDay.words(promise.day, today: today))."
    }
}

extension TodayStore {
    /// The question about a new promise for `day`: against the days Today has, and Coming up after them.
    func alreadyPromised(
        _ kind: CountsAs, with friendIds: [String], on day: String, repeats: Components.Schemas.RepeatInput? = nil
    ) -> AlreadyPromised? {
        guard let board, let today = board.days.first?.date else { return nil }
        let week = Set(board.days.map(\.date))
        return AlreadyPromised(
            kind, with: friendIds, on: day, repeats: repeats.flatMap(PromiseCalls.RepeatDates.init),
            among: promises + comingUpPromises().filter { !week.contains($0.day) }, today: today)
    }

    /// The same for a nudge's Promise, with the kind as its sheet shows it. One from an earlier day is promised for today.
    func alreadyPromised(_ nudge: TodayBoard.Item, on day: String) -> AlreadyPromised? {
        alreadyPromised(
            inPlace[nudge.id]?.shown.countsAs ?? nudge.editableCountsAs, with: nudge.friends.map(\.id),
            on: max(day, board?.days.first?.date ?? day))
    }

    /// Makes a promise from a sheet, or from Today's question: it asks first in the sheet's place, or the sheet closes
    /// and the promise is made.
    func promiseOrAsk(_ asked: AlreadyPromised?, make: @escaping @MainActor () async -> Void) {
        if let asked {
            sheet = .alreadyPromised(asked, make: make)
        } else {
            sheet = nil
            Task { await make() }
        }
    }
}

/// The question. Closing it makes nothing.
struct AlreadyPromisedSheet: View {
    let asked: AlreadyPromised
    let photos: ContactPhotos
    let friends: FriendsStore
    /// The new promise's card, when the question is a page over it.
    var back: SheetBack? = nil
    let change: () -> Void
    let another: () -> Void

    var body: some View {
        NudgeSheet(back: back) {
            PromisedTop(
                title: asked.title, promise: asked.promise, friend: asked.friends.first, photos: photos,
                friends: friends)
        } footer: {
            NudgeButton("Change that one", kind: .choice, action: change)
            NudgeButton("Make another", kind: .choice, action: another)
        }
        .modifier(QuestionBackground(isPage: back != nil))
    }
}

/// The top of a question about a promise you made: whose it is, the question, and the promise's own words.
struct PromisedTop: View {
    let title: String
    let promise: PromiseItem
    let friend: PromiseItem.Friend?
    let photos: ContactPhotos
    let friends: FriendsStore

    var body: some View {
        FriendSheetTop(
            title, detail: promise.titleWithTime,
            name: friends.all.first { $0.id == friend?.id }?.initialsName ?? friend?.shortName ?? "",
            photo: photos.photo(for: friend?.contactId))
    }
}
