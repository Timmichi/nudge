import Testing

@testable import Nudge

/// A friend's face appearing on a reminder from its words (Tim, 2026-12-22: no friend picker).
@MainActor struct NamedFriendTests {
    private static func friend(_ first: String, _ last: String? = nil, short: String? = nil) -> FriendItem {
        FriendItem(
            id: "\(first) \(last ?? "")", name: short ?? first, firstName: first, middleName: nil, lastName: last,
            contactId: nil, rhythmDays: nil, birthday: nil, pips: 0, onBreak: nil, status: "")
    }
    private let sam = friend("Sam", "Kim")
    private let noah = friend("Noah")

    private func only(_ words: String, _ friends: [FriendItem]) -> String? {
        NamedFriend(in: words, friends: friends).only
    }

    // Break: the name missed because of its case, an accent, punctuation or 's.
    @Test(arguments: [
        "Get Sam a gift", "call sam", "Pick up Sam's jersey", "Pick up Sam’s jersey", "Dinner (Sam)", "SAM: call",
        "Text Sam 🏀", "Lunch with Sam Kim", "Sam/tickets", "Sáms' no, Sam",
    ])
    func findsTheNameAsAWholeWord(_ words: String) {
        #expect(only(words, [sam, noah]) == sam.id)
    }

    // Break: a friend's face for "the same shirt".
    @Test(arguments: ["Buy the same shirt", "Call Samantha", "Order samples", "Sam-approved list", "Kim called", ""])
    func neverInsideAnotherWord(_ words: String) {
        #expect(only(words, [sam, noah]) == nil)
    }

    // Two Sams: the first name alone could be either. Break: the wrong Sam's face.
    @Test func aSharedFirstNameNeedsTheLastName() {
        let kim = Self.friend("Sam", "Kim", short: "Sam K.")
        let lee = Self.friend("Sam", "Lee", short: "Sam L.")
        #expect(only("Call Sam", [kim, lee]) == nil)
        #expect(NamedFriend(in: "Call Sam", friends: [kim, lee]).anyone == [kim.id, lee.id])
        #expect(only("Call Sam K", [kim, lee]) == kim.id)
        #expect(only("Call Sam Lee tomorrow", [kim, lee]) == lee.id)
        #expect(only("Call Sam Kim, then text Sam a photo", [kim, lee]) == kim.id)
    }

    // One friend per reminder. Break: the first of two shown as if it were only about them.
    @Test func twoFriendsShowNobody() {
        #expect(only("Buy Sam and Noah tickets", [sam, noah]) == nil)
        #expect(only("Sam's gift for Sam", [sam, noah]) == sam.id)
    }

    // Break: "I will call" showing Will, or "due May 5" showing May.
    @Test func aNameThatIsAlsoAWordNeedsItsCapital() {
        let will = Self.friend("Will", "Smith")
        let may = Self.friend("May")
        for words in ["I will call back", "Will it rain", "Buy milk. Will call later"] {
            #expect(only(words, [will]) == nil)
        }
        for words in ["Call Will", "Will's birthday cake", "text will smith"] {
            #expect(only(words, [will]) == will.id)
        }
        for words in ["Rent due May 5", "Trip in May", "Pay on 3 May", "I may go"] {
            #expect(only(words, [may]) == nil)
        }
        #expect(only("Call May in May", [may]) == may.id)
    }

    // Break: a friend saved with an emoji or an accent never found, or one of only emoji found everywhere.
    @Test func namesAsPeopleSaveThem() {
        let ingrid = Self.friend("Ingrid ❤️")
        let jose = Self.friend("José")
        let mary = Self.friend("Mary Jane", "Watson")
        let dog = Self.friend("🐶")
        #expect(only("Call Ingrid", [ingrid, dog]) == ingrid.id)
        #expect(only("call jose", [jose, dog]) == jose.id)
        #expect(only("Call Mary Jane", [mary]) == mary.id)
        #expect(only("Walk the 🐶", [dog]) == nil)
    }

    // One tap on × and they don't come back for the same words. Break: back at the next letter, or gone for good.
    @Test func removedStaysOffWhileTheWordsNameThem() {
        var face = ReminderFace()
        face.read("Call Sam", friends: [sam, noah])
        #expect(face.friendId == sam.id)
        face.remove("Call Sam", friends: [sam, noah])
        for words in ["Call Sam", "Call Sam tonight", "Call Sam and Noah", "Call Sam"] {
            face.read(words, friends: [sam, noah])
            #expect(face.friendId == nil)
        }
        face.read("Call Noah", friends: [sam, noah])
        #expect(face.friendId == noah.id)
        face.read("Call Sam", friends: [sam, noah])
        #expect(face.friendId == sam.id)
    }

    // Words cleared and typed again without a pause. Break: Sam still off, as `read` never saw him leave the words.
    @Test func removedComesBackOnceTheWordsHaveLeftThem() {
        var face = ReminderFace()
        face.read("Get Sam a gift", friends: [sam])
        face.remove("Get Sam a gift", friends: [sam])
        face.typed("Get Sam a gift soon", friends: [sam])
        face.read("Get Sam a gift soon", friends: [sam])
        #expect(face.friendId == nil)
        for words in ["", "Call", "Call Sam"] { face.typed(words, friends: [sam]) }
        face.read("Call Sam", friends: [sam])
        #expect(face.friendId == sam.id)
    }

    // Break: opening from Sam's page and losing Sam because the words don't say so, or another face as × is tapped.
    @Test func aFriendTheCardOpenedWithStaysUntilRemoved() {
        var face = ReminderFace(friendId: sam.id)
        face.read("Buy tickets for Noah", friends: [sam, noah])
        #expect(face.friendId == sam.id)
        face.remove("Buy tickets for Noah", friends: [sam, noah])
        face.read("Buy tickets for Noah", friends: [sam, noah])
        #expect(face.friendId == nil)
    }

    // Changing a saved reminder's words. Break: Sam's face left on "Call Noah", or one saved with nobody gaining a face
    // because its card was opened.
    @Test func aSavedReminderFollowsItsNewWords() {
        var face = ReminderFace(friendId: sam.id, savedWords: "Call Sam")
        face.read("Call Sam", friends: [sam, noah])
        #expect(face.friendId == sam.id)
        face.read("Call Noah", friends: [sam, noah])
        #expect(face.friendId == noah.id)
        var nobody = ReminderFace(friendId: nil, savedWords: "Call Sam")
        nobody.read("Call Sam tonight", friends: [sam, noah])
        #expect(nobody.friendId == nil)
    }

    // Renamed, they're the same friend; deleted, there's nobody. Break: a rename dropping the face from a reminder, or a
    // save refused because of someone no longer there. Friends not read yet decide nothing.
    @Test func aFriendRenamedOrDeleted() {
        let samuel = FriendItem(
            id: sam.id, name: "Samuel", firstName: "Samuel", middleName: nil, lastName: "Kim", contactId: nil,
            rhythmDays: nil, birthday: nil, pips: 0, onBreak: nil, status: "")
        var face = ReminderFace(friendId: sam.id, savedWords: "Call Sam")
        face.read("Call Sam", friends: [])
        #expect(face.friendId == sam.id)
        face.read("Call Sam", friends: [samuel, noah])
        #expect(face.friendId == sam.id)
        face.read("Call Sam", friends: [noah])
        #expect(face.friendId == nil)
    }
}
