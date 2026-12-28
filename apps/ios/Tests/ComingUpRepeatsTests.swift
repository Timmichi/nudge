import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// What repeats, in Coming up (specs/016-repeats, rule 9 and its approved picture; GET /v1/coming-up's `repeating` and
/// its items `{ type: "repeat", repeat }`).
@MainActor struct ComingUpRepeatsTests {
    private static func regular(
        _ text: String, friendIds: [String] = [], countsAs: String? = nil, time: String? = "09:00", words: String,
        next: String?, remind: String = #"{"on":true,"pings":null}"#,
        rule: String = #"{"every":"week","interval":1,"weekdays":[2],"startsOn":"2026-12-22"}"#
    ) -> String {
        let json = { (value: String?) in value.map { #""\#($0)""# } ?? "null" }
        return #"{"id":"\#(text)","friendIds":[\#(friendIds.map { json($0) }.joined(separator: ","))],"#
            + #""text":"\#(text)","details":"","countsAs":\#(json(countsAs)),"place":null,"time":\#(json(time)),"#
            + #""repeat":\#(rule),"words":"\#(words)","next":\#(json(next)),"remind":\#(remind),"endedAt":null,"recent":null}"#
    }

    private static let vitamins = regular(
        "Take vitamins", words: "Every day", next: "2026-12-24", rule: #"{"every":"day","startsOn":"2026-12-22"}"#)
    private static let gym = regular(
        "Gym", friendIds: ["priya"], countsAs: "meet_up", time: "18:00", words: "Every Tue", next: "2026-12-29")

    private func loaded(_ json: String) async -> ComingUpStore {
        let store = ComingUpStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: StubTransport(json: json),
                accessToken: { realToken }))
        await store.load()
        return store
    }

    private static func item(
        friendIds: [String] = [], countsAs: CountsAs? = nil, time: String? = nil, words: String = "Every Tue",
        next: String = "2026-12-29", pings: [ReminderItem.Ping] = []
    ) -> RepeatItem {
        RepeatItem(
            id: "r", friendIds: friendIds, text: "Gym", details: "Bring a towel", countsAs: countsAs, time: time,
            words: words, next: next, pings: pings)
    }

    private static func friend(_ name: String) -> FriendItem {
        FriendItem(
            id: name, name: name, firstName: name, middleName: nil, lastName: "Lee", contactId: nil, rhythmDays: nil,
            birthday: nil, pips: 3, onBreak: nil, status: "")
    }

    // Rule 9: what repeats has its own list, and a date not made yet is on its day, where the server put it. Break:
    // `repeating` not read, a `repeat` item skipped, or a month's count without it.
    @Test func readsWhatRepeatsAndDatesNotMadeYet() async throws {
        let json =
            #"{"days":[{"date":"2026-12-24","name":"Thu","items":[{"type":"repeat","repeat":\#(Self.gym)},"#
            + #"{"type":"repeat","repeat":\#(Self.vitamins)},{"type":"later"}]}],"months":[{"month":"2027-01","#
            + #""name":"January","count":0,"days":[{"date":"2027-01-10","name":"Sun","items":[{"type":"repeat","#
            + #""repeat":\#(Self.vitamins)}]}]}],"noDayYet":[],"repeating":[\#(Self.vitamins),\#(Self.gym)]}"#
        let store = await loaded(json)
        guard case .loaded(let days, let months) = store.state else {
            Issue.record("expected Coming up, got \(store.state)")
            return
        }
        #expect(store.repeating.map(\.text) == ["Take vitamins", "Gym"])
        #expect(days.first?.rows == [.notMade(store.repeating[1]), .notMade(store.repeating[0])])
        #expect(months.first?.count == 1)
    }

    // "One who already has a promise on a sooner day" (specs/008-stars-streak): a promise that repeats is one before its
    // date is made. Break (from /code-review): Priya's Gym on Jan 5 left out, or a reminder counted as a promise.
    @Test func aRepeatNotMadeYetIsAPromiseAhead() async {
        let store = await loaded(
            #"{"days":[{"date":"2027-01-05","name":"Tue","items":[{"type":"repeat","repeat":\#(Self.gym)},"#
                + #"{"type":"repeat","repeat":\#(Self.vitamins)}]}],"months":[],"noDayYet":[],"repeating":[]}"#)
        #expect(store.promisedAhead.map(\.day) == ["2027-01-05"])
        #expect(store.promisedAhead.map(\.friendIds) == [["priya"]])
    }

    // What a repeat's question names (rule 7): its time, and the days it names. Break: a promise moved by itself
    // counted on its new day, or a date not made yet left out, so "Dec 29 and later" names another day.
    @Test func readsTheDaysARepeatNames() async throws {
        let moved =
            #"{"id":"p2","kind":"promise","nudgeType":null,"text":"Gym","details":"","countsAs":"meet_up","#
            + #""sentence":"Gym with Priya","shortSentence":"Gym with Priya","stars":80,"day":"2026-12-30","#
            + #""time":"18:00","state":"open","label":"Promise · 6 PM","line":null,"place":null,"#
            + #""firstDay":"2026-12-29","keptYourWord":true,"bonusStars":40,"makesUpForBubbleId":null,"friend":null,"#
            + #""repeat":{"words":"Every Tue","regularId":"Gym"},"#
            + #""friends":[{"id":"priya","shortName":"Priya","state":"open","doneOn":null}]}"#
        let json =
            #"{"days":[{"date":"2026-12-30","name":"Wed","items":[{"type":"promise","promise":\#(moved)}]},"#
            + #"{"date":"2027-01-05","name":"Tue","items":[{"type":"repeat","repeat":\#(Self.gym)}]}],"#
            + #""months":[],"noDayYet":[],"repeating":[\#(Self.gym)]}"#
        let read = await PromiseCalls.comingUp(
            APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: StubTransport(json: json),
                accessToken: { realToken }))
        #expect(
            read.repeats["Gym"]
                == .init(
                    time: "18:00", pick: .init(every: .week, weekdays: [2]), startsOn: "2026-12-22",
                    days: ["2026-12-29", "2027-01-05"]))
        #expect(read.days["2026-12-30"]?.map(\.id) == ["p2"])
    }

    // A friend's page lists what's ahead with them; what repeats has its own part there (specs/003-friends, "A friend's
    // page"). Break: another friend's promise on it, a repeat listed twice on the page, or an empty day left standing.
    @Test func aFriendsPageHasOnlyWhatIsAheadWithThem() async throws {
        func promise(_ id: String, with friend: String, repeats: Bool = false) -> String {
            #"{"type":"promise","promise":{"id":"\#(id)","kind":"promise","nudgeType":null,"text":"Dinner","details":"","#
                + #""countsAs":"meet_up","sentence":"Dinner","shortSentence":"Dinner","stars":40,"day":"2026-12-30","#
                + #""time":null,"state":"open","label":"Promise","line":null,"place":null,"firstDay":"2026-12-30","#
                + #""keptYourWord":true,"bonusStars":10,"makesUpForBubbleId":null,"friend":null,"#
                + #""repeat":\#(repeats ? #"{"words":"Every Tue","regularId":"Gym"}"# : "null"),"#
                + #""friends":[{"id":"\#(friend)","shortName":"Someone","state":"open","doneOn":null}]}}"#
        }
        let days = [
            ("2026-12-30", "Wed", [promise("a", with: "priya"), promise("b", with: "leo")]),
            ("2026-12-31", "Thu", [promise("c", with: "leo")]),
            ("2027-01-05", "Tue", [promise("d", with: "priya", repeats: true)]),
        ].map { #"{"date":"\#($0.0)","name":"\#($0.1)","items":[\#($0.2.joined(separator: ","))]}"# }
        let store = await loaded(
            #"{"days":[\#(days.joined(separator: ","))],"months":[],"noDayYet":[],"repeating":[]}"#)
        #expect(store.promises.count == 4)
        let ahead = store.with("priya")
        #expect(ahead.map(\.date) == ["2026-12-30"])
        #expect(ahead.flatMap(\.rows).count == 1)
    }

    // An older server doesn't send `repeating`. Break: the whole list failing to load without it.
    @Test func loadsWithoutRepeating() async {
        let store = await loaded(#"{"days":[],"months":[],"noDayYet":[]}"#)
        #expect(store.state == .loaded(days: [], months: []))
        #expect(store.repeating == [])
    }

    // All has every repeat, Promises those that count as something, Reminders the rest; the card's number is this
    // list's. Break: a chip leaving the other kind in.
    @Test func eachChipShowsItsRepeats() {
        let promise = Self.item(countsAs: .meetUp)
        let reminder = Self.item()
        #expect(ComingUpView.Filter.all.shown([promise, reminder]) == [promise, reminder])
        #expect(ComingUpView.Filter.promises.shown([promise, reminder]) == [promise])
        #expect(ComingUpView.Filter.reminders.shown([promise, reminder]) == [reminder])
    }

    // The picture's "Just me · Every day", "For Mom · Every Sun", "With Priya · Every Tue", and more friends. Break: a
    // promise saying "For", a friend left out, or a friend's repeat called "Just me" while friends load.
    @Test func theLineUnderSaysWhoAndHowOften() {
        let (mom, priya, sam, noah) = (
            Self.friend("Mom"), Self.friend("Priya"), Self.friend("Sam"), Self.friend("Noah")
        )
        let promise = { (friends: [FriendItem]) in
            Self.item(friendIds: friends.map(\.id), countsAs: .meetUp).detail(friends: friends)
        }
        #expect(Self.item(words: "Every day").detail(friends: []) == "Just me · Every day")
        #expect(Self.item(friendIds: ["Mom"], words: "Every Sun").detail(friends: [mom]) == "For Mom · Every Sun")
        #expect(promise([priya]) == "With Priya · Every Tue")
        #expect(promise([sam, noah]) == "With Sam & Noah · Every Tue")
        #expect(promise([priya, sam, noah]) == "With Priya +2 · Every Tue")
        #expect(Self.item(friendIds: ["Mom"]).detail(friends: []) == "Every Tue")
    }

    // The picture's "Next: tomorrow" and "Next: Sun, Dec 27". Break: a day counted wrong, or the date for today.
    @Test func nextIsTodayTomorrowOrItsDate() {
        let next = Self.item(next: "2026-12-27")
        #expect(next.nextWords(today: "2026-12-27") == "Next: today")
        #expect(next.nextWords(today: "2026-12-26") == "Next: tomorrow")
        #expect(next.nextWords(today: "2026-12-22") == "Next: Sun, Dec 27")
    }

    // Spec 012, item 4: a ping before 3 AM is named by the day on the clock, never "tomorrow". Sunday's 1 AM ping comes
    // on Monday, Dec 28. Break: "Next: Sun, Dec 27" beside "1 AM", a day early.
    @Test func beforeThreeInTheMorningNextIsTheDayOnTheClock() {
        let late = Self.item(next: "2026-12-27", pings: [.init(day: "2026-12-28", time: "01:00")])
        #expect(late.clock == "1 AM")
        #expect(late.nextWords(today: "2026-12-22") == "Next: Mon, Dec 28")
        #expect(late.nextWords(today: "2026-12-27") == "Next: Mon, Dec 28")
    }

    // A promise shows its time; a reminder its first ping on the day, else its time. Break: the ping from the day
    // before, or a promise's ping instead of its time.
    @Test func theTimeIsAPromisesOwnAndARemindersFirstPingThatDay() {
        let pings = [
            ReminderItem.Ping(day: "2026-12-28", time: "20:00"), ReminderItem.Ping(day: "2026-12-29", time: "09:00"),
        ]
        #expect(Self.item(countsAs: .meetUp, time: "18:00", pings: pings).clock == "6 PM")
        #expect(Self.item(time: "18:00", pings: pings).clock == "9 AM")
        #expect(Self.item(time: "18:00").clock == "6 PM")
        #expect(Self.item().clock == nil)
    }

    // A date's pings are the ones the server will make (rules/repeats.ts): the day before at 8 PM, and 1 AM late that
    // night. Break: a ping on the wrong day, one shown with Remind me off, or none for a plain time.
    @Test func aDateNotMadeYetHasItsPings() async {
        let times = #"{"on":true,"pings":[{"daysBefore":0,"time":"01:00"},{"daysBefore":1,"time":"20:00"}]}"#
        let off = #"{"on":false,"pings":null}"#
        let repeats = [
            Self.regular("Plain", words: "Every Tue", next: "2026-12-29"),
            Self.regular("Two", words: "Every Tue", next: "2026-12-29", remind: times),
            Self.regular("Off", words: "Every Tue", next: "2026-12-29", remind: off),
        ]
        let store = await loaded(
            #"{"days":[],"months":[],"noDayYet":[],"repeating":[\#(repeats.joined(separator: ","))]}"#)
        #expect(
            store.repeating.map(\.pings) == [
                [.init(day: "2026-12-29", time: "09:00")],
                [.init(day: "2026-12-28", time: "20:00"), .init(day: "2026-12-30", time: "01:00")], [],
            ])
    }

    // Search finds a day's repeat by what, details or a friend. Break: one of the three not read.
    @Test func searchFindsARepeat() {
        let gym = Self.item(friendIds: ["Priya"])
        #expect(gym.matches("gym", friends: [Self.friend("Priya")]))
        #expect(gym.matches("towel", friends: [Self.friend("Priya")]))
        #expect(gym.matches("priya", friends: [Self.friend("Priya")]))
        #expect(!gym.matches("Noah", friends: [Self.friend("Priya")]))
    }
}
