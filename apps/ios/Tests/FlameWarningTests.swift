import SwiftUI
import Testing

@testable import Nudge

/// What a break, no rhythm or removing a friend costs, said before you confirm (specs/003-friends, "It can't save the
/// flame"; board "Leo's page").
@MainActor struct FlameWarningTests {
    private func words(_ standing: FriendStanding?, days: Int = 22, name: String = "Leo") -> String? {
        let friend = FriendItem(
            id: "f1", name: name, firstName: name, middleName: nil, lastName: nil, contactId: nil, rhythmDays: 14,
            birthday: nil, pips: 3, onBreak: nil, status: "", standing: standing)
        return FlameWarning.words(for: friend, flame: FlameNow(days: days, today: "2026-12-30"))
    }

    // Break: the flame going out with no warning for someone late or due today, or its days missing.
    @Test func saysWhatItCostsWhenTheyreDueOrLate() {
        #expect(
            words(.init(tag: .drifting, daysLate: 1)) == "Leo is late, so this puts out your 22-day flame.")
        #expect(words(.init(tag: .due)) == "Leo is due today, so this puts out your 22-day flame.")
        #expect(
            words(.init(tag: .drifting, dueOn: "2026-12-30")) == "Leo is due today, so this puts out your 22-day flame."
        )
        #expect(words(.init(tag: .due), name: "Leo 🎸")?.hasPrefix("Leo is due") == true)
    }

    // "From a friend who isn't due, a break costs nothing." Break: warning about a flame that stays lit (caught up, or
    // drifting only because a promise was let go), or about one that's already out.
    @Test func saysNothingWhenItCostsNothing() {
        #expect(words(.init(tag: .caughtUp)) == nil)
        #expect(words(.init(tag: .drifting, dueOn: "2027-01-05")) == nil)
        #expect(words(.init(tag: .farAway, daysLate: 4), days: 0) == nil)
        #expect(words(nil) == nil)
    }

    // Take a break from Leo's bubble on Today, where he's late: the same warning as on his page, before the break is
    // taken. Break: the sheet opened from Today without the flame, so it goes out with nothing said.
    @Test func aBreakFromTodaySaysItToo() async throws {
        let leo =
            #"{"id":"due","kind":"nudge","nudgeType":"rhythm","text":"Ask about the new job","details":"","#
            + #""countsAs":"text","stars":10,"day":"2026-12-29","time":null,"state":"open","#
            + #""label":"Rhythm · 1 day late","line":null,"place":null,"firstDay":null,"keptYourWord":false,"#
            + #""bonusStars":0,"makesUpForBubbleId":null,"daysLate":1,"writtenBy":"nudge","#
            + #""friends":[{"id":"leo","shortName":"Leo","state":"open","doneOn":null}]}"#
        let today =
            #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-30","name":"Wed","#
            + #""bubbles":[\#(leo)],"friends":[],"done":0,"total":1}],"stars":{"total":340,"week":240,"weekLimit":400},"#
            + #""streak":{"days":22,"flame":"paused","state":"at_risk","late":[{"friendId":"leo","daysLate":1}],"monthRing":false,"#
            + #""wentUp":null,"lost":null},"toSettle":null}"#
        let friend =
            #"{"id":"leo","firstName":"Leo","shortName":"Leo","rhythmDays":14,"birthday":null,"pips":3,"#
            + #""lastCaughtUpOn":null,"onBreak":null,"status":"1 day late","nudgesADay":1,"birthdayNudges":true,"#
            + #""standing":{"tag":"drifting","daysLate":1,"dueOn":"2026-12-29"}}"#
        let server = FakeServer([.json(.ok, #"{"groups":[{"group":"everyone_else","friends":[\#(friend)]}]}"#)])
        server.today = .json(.ok, today)
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: server, accessToken: { realToken })
        let friends = FriendsStore(api: api)
        await friends.load()
        let store = TodayStore(api: api)
        await store.load()
        #expect(store.board?.streak == 22)
        let sheet = TodaySheetView(sheet: .nudge("due"), store: store, photos: ContactPhotos(), friends: friends)
        try await VoiceOver.onScreen(sheet) { view in
            #expect(try await VoiceOver.find("Take a break from Leo", in: view).accessibilityActivate())
            _ = try await VoiceOver.find("Leo is late, so this puts out your 22-day flame.", in: view)
        }
    }
}
