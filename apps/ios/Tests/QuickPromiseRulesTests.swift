import Testing

@testable import Nudge

/// The rules of a quick new promise (`specs/014-quick-promise`), from the spec's examples. Tuesday Nov 24, 2026 is
/// the board's today.
struct QuickPromiseRulesTests {
    private let friends = [
        ("noah", "Noah"), ("sam", "Sam"), ("priya", "Priya"), ("leo", "Leo"), ("mom", "Mom"),
        ("june", "June"),
    ].map { (id: $0.0, name: $0.1) }

    // Spec 2: with nothing typed, Me is first and has the ring, so Return picks Me. Break: Me after the friends, or
    // no ring, so Return picks nothing.
    @Test func returnPicksMeWhenNothingIsTyped() {
        let who = WhoPick()
        let shown = who.shown(friends, typed: "")
        #expect(shown.first == WhoPick.me)
        #expect(who.ringed(shown) == WhoPick.me)
        #expect(who.prompt(names: []) == "Who's it for?")
    }

    // Spec 2: typing narrows the faces by name and the first match has the ring. Break: Me still ringed while "pri"
    // is typed, or a match on the middle of a name missed.
    @Test func typingNarrowsTheFaces() {
        let who = WhoPick()
        #expect(who.shown(friends, typed: "pri") == ["priya"])
        #expect(who.ringed(who.shown(friends, typed: "pri")) == "priya")
        #expect(who.shown(friends, typed: "o") == ["noah", "leo", "mom"])
        #expect(who.shown(friends, typed: "me") == [WhoPick.me])
    }

    // Spec 3: Me hides the friends, and tapping Me again brings them back. Break: friends left on screen with Me, or
    // a friend added to a promise to yourself.
    @Test func meHidesTheFriends() {
        var who = WhoPick()
        who.tap(WhoPick.me)
        #expect(who.shown(friends, typed: "") == [WhoPick.me])
        who.tap("noah")
        #expect(who.friendIds == [])
        #expect(who.prompt(names: []) == "What will you do?")
        #expect(who.eyebrow(names: []) == "New promise · Just me")
        who.tap(WhoPick.me)
        #expect(who.shown(friends, typed: "").count == 7)
    }

    // Spec 3 and 4: a friend hides Me, more friends join, a picked face comes off, and a sixth isn't added. Break: Me
    // shown beside a friend, or 6 friends sent (the server answers 400).
    @Test func friendsHideMeUpToFive() {
        var who = WhoPick()
        who.tap("noah")
        who.tap("priya")
        #expect(!who.shown(friends, typed: "").contains(WhoPick.me))
        #expect(who.prompt(names: ["Noah", "Priya"]) == "What will you do for Noah & Priya?")
        #expect(who.eyebrow(names: ["Noah", "Priya"]) == "New promise · Noah & Priya")
        #expect(who.ringed(who.shown(friends, typed: "")) == nil)
        who.tap(WhoPick.me)
        #expect(who.friendIds == ["noah", "priya"])
        for id in ["sam", "leo", "mom", "june"] { who.tap(id) }
        #expect(who.friendIds == ["noah", "priya", "sam", "leo", "mom"])
        who.tap("noah")
        #expect(who.friendIds == ["priya", "sam", "leo", "mom"])
    }

    // Spec 3: taking the last face off goes back to Who (Tim, 2026-12-16): "Who's it for?", every face back, typing
    // filters them and Return picks the first. Break: the title kept as What with nobody on it, or an empty row.
    @Test func takingTheLastFaceOffGoesBackToWho() {
        var who = WhoPick()
        who.tap("noah")
        who.tap("noah")
        #expect(who.choosing)
        #expect(who.prompt(names: []) == "Who's it for?")
        #expect(who.shown(friends, typed: "").count == 7)
        #expect(who.ringed(who.shown(friends, typed: "pri")) == "priya")
        var me = WhoPick()
        me.tap(WhoPick.me)
        me.tap(WhoPick.me)
        #expect(me.choosing)
        #expect(me.shown(friends, typed: "").count == 7)
    }

    // Spec 5, Day: "fri" is Fri 27, "tom" Wed 25, "27" the 27th, "tue" today, "3" Dec 3, "31" skips November.
    // Break: "tue" lighting next Tuesday, "31" landing on Dec 1, or one letter guessing a day.
    @Test(arguments: [
        ("fri", "2026-11-27"), ("Friday", "2026-11-27"), ("tom", "2026-11-25"), ("tmr", "2026-11-25"),
        ("tod", "2026-11-24"), ("tue", "2026-11-24"), ("th", "2026-11-26"), ("27", "2026-11-27"),
        ("24", "2026-11-24"), ("3", "2026-12-03"), ("31", "2026-12-31"),
    ])
    func typedDays(_ typed: String, _ day: String) {
        #expect(DayWords.day(typed, today: "2026-11-24") == day)
    }

    @Test(arguments: ["t", "", "xyz", "0", "32"])
    func wordsThatAreNoDay(_ typed: String) {
        #expect(DayWords.day(typed, today: "2026-11-24") == nil)
    }

    // Spec 5, Time: "7" is 7 AM and 7 PM; "7p" only 7 PM; "7:30" both half past; "12" noon; "no" no time.
    // Break: "7" read as 7 AM only, minutes dropped, or "13" taken as a time.
    @Test func typedTimes() {
        #expect(TimeWords.times("7") == [.at("07:00"), .at("19:00")])
        #expect(TimeWords.times("7p") == [.at("19:00")])
        #expect(TimeWords.times("7 pm") == [.at("19:00")])
        #expect(TimeWords.times("7a") == [.at("07:00")])
        #expect(TimeWords.times("7:30") == [.at("07:30"), .at("19:30")])
        #expect(TimeWords.times("730") == [.at("07:30"), .at("19:30")])
        #expect(TimeWords.times("12") == [.at("12:00")])
        #expect(TimeWords.times("no") == [.noTime])
        #expect(TimeWords.times("13") == [])
        #expect(TimeWords.times("7x") == [])
        // Half typed (from /code-review on #505): "12:3" is on its way to 12:30, never 1:23.
        #expect(TimeWords.times("12:3") == [.at("12:30")])
        #expect(TimeWords.times("10:4") == [.at("10:40"), .at("22:40")])
        #expect(TimeWords.times("7:") == [.at("07:00"), .at("19:00")])
        #expect(TimeWords.times("7:3") == [.at("07:30"), .at("19:30")])
        #expect(TimeWords.times("7:75") == [])
        #expect(TimeWords.times("") == TimeWords.usual)
    }

    // Spec 5: the first time not already past lights up; on a later day, the first. Break: 7 AM lit at 10:30 AM today.
    @Test func theLitTimeIsNotPast() {
        let both = TimeWords.times("7")
        #expect(TimeWords.lit(both, day: "2026-11-24", today: "2026-11-24", now: "10:30") == .at("19:00"))
        #expect(TimeWords.lit(both, day: "2026-11-27", today: "2026-11-24", now: "10:30") == .at("07:00"))
        #expect(TimeWords.lit(TimeWords.usual, day: "2026-11-24", today: "2026-11-24", now: "10:30") == .noTime)
        // From /code-review on #505: when every time it can mean has passed today, nothing lights, so Return never
        // makes a promise for a time that's over; the current minute isn't past yet.
        #expect(TimeWords.lit(TimeWords.times("7a"), day: "2026-11-24", today: "2026-11-24", now: "10:30") == nil)
        #expect(TimeWords.lit(both, day: "2026-11-24", today: "2026-11-24", now: "20:00") == nil)
        #expect(
            TimeWords.lit(TimeWords.times("7p"), day: "2026-11-24", today: "2026-11-24", now: "19:00") == .at("19:00"))
    }
}
