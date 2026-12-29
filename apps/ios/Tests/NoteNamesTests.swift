import Testing

@testable import Nudge

/// The face that shows by itself while you type (spec 015, "One running list"): the server's rule on the phone, with
/// the server's own cases (apps/api/src/rules/note-tags.test.ts), so the two agree.
struct NoteNamesTests {
    private static func friend(_ id: String, _ name: String, _ firstName: String? = nil) -> FriendItem {
        FriendItem(
            id: id, name: name, firstName: firstName ?? name, middleName: nil, lastName: nil, contactId: nil,
            rhythmDays: nil, birthday: nil, pips: 0, onBreak: nil, status: "")
    }
    private let priya = friend("priya", "Priya")
    private let noah = friend("noah", "Noah ❤️")
    private let samKim = friend("sam-kim", "Sam K.", "Sam")
    private let samOrtiz = friend("sam-ortiz", "Sam O.", "Sam")
    private var friends: [FriendItem] { [priya, noah, samKim, samOrtiz] }

    // Break: "Noah" missed because he's saved with a heart, or Sam found inside "samba".
    @Test func eachFriendNamedAsAWholeWordShowsInYourFriendsOrder() {
        #expect(NoteNames.found(in: "Noah and Priya got the job", friends: friends).friendIds == ["priya", "noah"])
        #expect(NoteNames.found(in: "Noah's knee, again", friends: friends).friendIds == ["noah"])
        #expect(NoteNames.found(in: "Learning the samba", friends: friends) == .init())
    }

    // Tim, 2026-12-28: a friend's name typed in lower case showed no face. Break: a capital asked of every name again.
    @Test func aNameCountsInLowerCase() {
        let dinner = "Dinner with Priya on Friday, noah is coming too"
        #expect(NoteNames.found(in: dinner, friends: friends).friendIds == ["priya", "noah"])
        #expect(NoteNames.found(in: "sam k. brings it", friends: friends).friendIds == ["sam-kim"])
        let sam = NoteNames.found(in: "lunch with sam", friends: friends)
        #expect(sam == .init(friendIds: [], unsure: [.init(said: "Sam", friendIds: ["sam-kim", "sam-ortiz"])]))
    }

    // Break: "I will call" shows Will's face.
    @Test func aNameThatIsAlsoAWordNeedsItsCapital() {
        let named = [Self.friend("will", "Will"), Self.friend("may", "May L.", "May")]
        #expect(NoteNames.found(in: "Trip is in may, I will book it", friends: named) == .init())
        #expect(NoteNames.found(in: "Will and May are coming", friends: named).friendIds == ["will", "may"])
        let family = [priya, Self.friend("mom", "Mom")]
        #expect(NoteNames.found(in: "Priya's mom is in hospital", friends: family).friendIds == ["priya"])
    }

    // Break: "we don't" shows Don's face, or "noah's" no longer Noah's.
    @Test func aPieceOfAWordLikeDontIsNoName() {
        let named = friends + [Self.friend("don", "Don"), Self.friend("m", "M")]
        #expect(NoteNames.found(in: "we don't eat meat, I’m sure", friends: named) == .init())
        #expect(NoteNames.found(in: "noah's bringing don", friends: named).friendIds == ["noah", "don"])
    }

    // Break: one Sam picked for you, or "Sam K." still asked about.
    @Test func aFirstNameTwoFriendsShareIsAskedAbout() {
        let sam = NoteNames.found(in: "Sam said he'd bring the tent", friends: friends)
        #expect(sam == .init(friendIds: [], unsure: [.init(said: "Sam", friendIds: ["sam-kim", "sam-ortiz"])]))
        #expect(NoteNames.found(in: "Sam K. brings it", friends: friends) == .init(friendIds: ["sam-kim"], unsure: []))
    }

    // Break: a name in a script with no spaces or capitals is never found.
    @Test func aNameWithNoCapitalsIsFoundBetweenOtherLetters() {
        #expect(NoteNames.found(in: "我和李明吃饭", friends: [Self.friend("li", "李明")]).friendIds == ["li"])
    }
}

struct CalendarDayTests {
    // Break: a month's end lost ("in 1 month" from Jan 31), a leap day, or Sunday counted as the week's first day.
    @Test func daysMonthsAndWeeksAreCounted() throws {
        let endOfJanuary = try #require(CalendarDay("2028-01-31"))
        #expect(endOfJanuary.adding(months: 1).text == "2028-02-29")
        #expect((endOfJanuary + 1).text == "2028-02-01")
        #expect(CalendarDay("2026-12-20")?.monday.text == "2026-12-14")
        #expect(CalendarDay("2026-12-20")?.weekday == 0)
        #expect(CalendarDay("2027-02-30") == nil)
    }
}
