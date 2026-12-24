import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Everyone on a promise as a row of faces (spec F4, "Everyone on a promise"; Tim, 2026-12-21): tap a face on the
/// swiped-up card for "Remove", and Undo puts them back.
@MainActor struct PromiseFacesTests {
    /// Taco night with Sam, Priya and Leo, Sat Dec 26, at Priya's place.
    private static let taco = PromiseCalls.Fields(
        text: "Taco night", details: "", countsAs: .meetUp, day: "2026-12-26", time: nil, place: "Priya's",
        friendIds: ["sam", "priya", "leo"])
    private static let onIt: [PromiseItem.Friend] = ["sam", "priya", "leo"].map {
        .init(id: $0, shortName: $0.capitalized, contactId: nil, state: "open")
    }

    /// Break: Undo after Remove putting Priya back at the end, or not at all (the board's frame 6: "Undo brings Priya
    /// back in her old place").
    @Test func undoPutsThemBackInTheSamePlace() async {
        let edits = InPlaceEdits(Self.taco, clock: ContinuousClock()) { _, _, _ in
            .saved(changeId: nil)
        } undoMove: { _ in
            .saved(changeId: nil)
        }
        var next = edits.shown
        next.friendIds.removeAll { $0 == "priya" }
        edits.change(next)
        await until { edits.line == .saved }
        #expect(edits.saved.friendIds == ["sam", "leo"])
        edits.undo()
        await until { edits.saved.friendIds.count == 3 }
        #expect(edits.shown.friendIds == ["sam", "priya", "leo"])
    }

    /// Break: a tap on a face offering Remove from the promise's day on, when nobody can come off, not even a friend
    /// added today; or never offering it before its day.
    @Test func noRemoveFromThePromisesDayOn() {
        let ids = Self.taco.friendIds + ["mia"]
        for id in ["priya", "mia"] {
            #expect(!PromiseFaces.removable(id, friendIds: ids, savedFriends: Self.onIt, fromItsDay: true))
            #expect(PromiseFaces.removable(id, friendIds: ids, savedFriends: Self.onIt, fromItsDay: false))
        }
        // Someone whose part is answered stays, any day.
        let answered = [PromiseItem.Friend(id: "priya", shortName: "Priya", contactId: nil, state: "done")]
        #expect(!PromiseFaces.removable("priya", friendIds: ids, savedFriends: answered, fromItsDay: false))
    }

    /// Break: Remove offered on the only friend, which would leave a promise with nobody on it.
    @Test func theOnlyFriendCantComeOff() {
        #expect(!PromiseFaces.removable("sam", friendIds: ["sam"], savedFriends: Self.onIt, fromItsDay: false))
        #expect(PromiseFaces.removable("sam", friendIds: ["sam", "leo"], savedFriends: Self.onIt, fromItsDay: false))
    }

    /// Break: on its day, a friend put on a moment ago can be unticked in the friend list, which the server refuses.
    @Test func aFriendAddedOnItsDayIsLockedInTheList() {
        #expect(PromiseFaces.stays("mia", savedFriends: Self.onIt, fromItsDay: true))
        #expect(!PromiseFaces.stays("mia", savedFriends: Self.onIt, fromItsDay: false))
    }

    /// Break: "Who else?" offering friends already on the promise, or changing the Friends tab's order.
    @Test func whoElseOffersOnlyFriendsNotOnIt() {
        let friends = ["mia", "sam", "noah", "leo"].map {
            FriendItem(
                id: $0, name: $0.capitalized, firstName: $0.capitalized, middleName: nil, lastName: nil,
                contactId: nil, rhythmDays: nil, birthday: nil, pips: 3, onBreak: nil, status: "")
        }
        let offered = PromiseFaces.addable(friends, on: Self.taco.friendIds, photo: { _ in nil })
        #expect(offered.map(\.id) == ["mia", "noah"])
    }

    /// Break: the ↻ badge on a friend whose rhythm it doesn't renew, or missing on one it does.
    @Test func theBadgeIsOnlyOnFriendsWhoseRhythmItRenews() {
        let faces = PromiseFaces.faces(Self.onIt, renewing: ["priya"], photo: { _ in nil })
        #expect(faces.map(\.renews) == [false, true, false])
    }

    /// Waits, in real time (up to 5 s), until `done` holds.
    private func until(_ done: () -> Bool) async {
        for _ in 0..<5000 where !done() { try? await Task.sleep(for: .milliseconds(1)) }
    }
}
