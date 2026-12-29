import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Signing in, saving and the flame (specs/019-first-setup, steps 7 and 8).
@MainActor struct SetupEndTests {
    private static let leo =
        #"{"id":"leo","firstName":"Leo","lastName":"Park","shortName":"Leo","contactId":null,"rhythmDays":14,"#
        + #""rhythmDueOn":"2027-01-10","birthday":null,"pips":3,"lastCaughtUpOn":null,"onBreak":null,"#
        + #""status":"Rhythm due Jan 10","nudgesADay":1,"birthdayNudges":true}"#
    private static let list = FakeServer.Answer.json(
        .ok,
        #"{"groups":[{"group":"needs_you","friends":[]},{"group":"this_week","friends":[]},"#
            + #"{"group":"everyone_else","friends":[\#(leo)]},{"group":"taking_a_break","friends":[]}]}"#)
    private static let account = FakeServer.Answer.json(.ok, meJSON(id: "me", timeZone: "America/New_York"))

    private func api(_ server: FakeServer) -> Client {
        APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"), transport: server, accessToken: { realToken })
    }

    /// Everything answered, waiting on sign-in.
    private func flow() -> SetupFlow {
        let flow = SetupFlow(at: .news)
        flow.type(first: "Leo", last: "Park")
        flow.answer(rhythmDays: 14)
        while flow.step != .signIn { flow.next() }
        return flow
    }

    private func saved(rhythmDays: Int? = 14, dueOn: String? = "2027-01-10") -> FriendItem {
        FriendItem(
            id: "leo", name: "Leo", firstName: "Leo", middleName: nil, lastName: "Park", contactId: nil,
            rhythmDays: rhythmDays, rhythmDueOn: dueOn, birthday: nil, pips: 3, onBreak: nil, status: "")
    }

    private func board(streak: Int, state: FlameState, stars: Int) -> TodayBoard {
        TodayBoard(
            hasFriends: true, days: [], stars: .init(total: stars, week: 10, weekLimit: 400), streak: streak,
            flame: Flame(state: state))
    }

    // Break: someone who is saved left on the sign-in page because Today couldn't be read.
    @Test func savedGoesOnEvenWithoutToday() async {
        let flow = flow()
        await flow.save(to: api(FakeServer([Self.account, Self.list, .offline, .offline, .offline])))
        #expect(flow.step == .flame)
        #expect(flow.saved?.id == "leo")
        #expect(flow.flameDays == nil)
        #expect(flow.earned == [])
    }

    // Break: closing the app while Today loads bringing the whole setup back, so Leo's text is saved twice.
    @Test func savedCountsBeforeTodayHasLoaded() async {
        let flow = flow()
        let today = FakeServer.Held(.offline)
        let server = FakeServer([Self.account, Self.list, .held(today), .offline, .offline])
        let saving = Task { await flow.save(to: api(server)) }
        await today.sent()
        #expect(flow.isSaved && flow.saved == nil)
        today.release()
        await saving.value
        #expect(flow.saved?.id == "leo")
    }

    // Break: moving on as if Leo was saved, or Try again starting from an empty friend.
    @Test func notSavedStaysAndTriesAgain() async {
        let flow = flow()
        let refused = FakeServer.Answer.json(.badRequest, #"{"error":"bad_request"}"#)
        await flow.save(to: api(FakeServer([refused])))
        #expect(flow.step == .signIn)
        #expect(flow.saving?.state == .failed([.friend]))
    }

    // Break: signed out after a failed save, you pick Sam instead, and the next sign-in still saves Leo.
    @Test func aNewSignInSavesWhatsPickedNow() async {
        let flow = flow()
        await flow.save(to: api(FakeServer([.json(.badRequest, #"{"error":"bad_request"}"#)])))
        #expect(flow.saving?.state == .failed([.friend]))
        flow.signedOut()
        while flow.step != .friend { flow.back() }
        flow.type(first: "Sam", last: "")
        while flow.step != .signIn { flow.next() }
        // Only Leo is on this account's list, so finding Leo there would mean the old pick was used.
        await flow.save(to: api(FakeServer([Self.account, Self.list, .offline, .offline, .offline])))
        #expect(flow.saved == nil)
        #expect(flow.saving?.state == .failed([.friend]))
    }

    // Spec: the server counts the flame. Break: "Day 1" shown while it's paused or hasn't started.
    @Test func theFlameShowsOnlyWhileItBurns() {
        let flow = flow()
        flow.show(saved(), board: board(streak: 1, state: .going, stars: 110))
        #expect(flow.flameDays == 1)
        flow.show(saved(), board: board(streak: 0, state: .going, stars: 100))
        #expect(flow.flameDays == nil)
        flow.show(saved(), board: board(streak: 5, state: .paused, stars: 100))
        #expect(flow.flameDays == nil)
    }

    // Break: 100 and 10 shown to someone who already had 2,340, so the two don't add up to what Today says.
    @Test func starsAddUpToYourTotal() {
        let flow = flow()
        flow.finish(.text, asked: false)
        flow.show(saved(), board: board(streak: 1, state: .going, stars: 110))
        #expect(flow.earned == [.init(words: "First friend", stars: 100), .init(words: "Texted Leo", stars: 10)])
        flow.show(saved(), board: board(streak: 9, state: .going, stars: 2340))
        #expect(flow.earned == [.init(words: "Your stars", stars: 2340)])
    }

    // Spec, step 9: "opens the app's own new-promise sheet". Break: no account to make it with, so the step is blank.
    @Test func planningHasTheirIdAndYourAccount() async {
        let flow = flow()
        await flow.save(to: api(FakeServer([Self.account, Self.list, .offline, .offline, .offline])))
        flow.next()
        #expect(flow.step == .plan)
        #expect(flow.saved?.id == "leo" && flow.api != nil)
        flow.next()
        #expect(flow.step == .tell)
    }

    // Spec, "iOS's notification question". Break: asked with nothing saved, or never asked because the text beside Leo
    // couldn't be saved.
    @Test func whatGotSavedLeadsToTheNotificationQuestion() async {
        let unsaved = flow()
        await unsaved.save(to: api(FakeServer([.offline, .offline, .offline])))
        #expect(!unsaved.leadsToNotifications)
        let partly = flow()
        partly.finish(.text, asked: false)
        await partly.save(to: api(FakeServer([Self.account, Self.list, .offline, .offline, .offline])))
        #expect(partly.saving?.state == .failed([.did]))
        #expect(partly.leadsToNotifications)
    }

    // Break: a day promised for someone with no rhythm, or the old due day after you texted them.
    @Test func theNextBubblesDay() throws {
        let flow = flow()
        flow.show(saved(dueOn: "2026-12-28"), board: nil)
        #expect(flow.dueOn == "2026-12-28")
        flow.show(saved(rhythmDays: nil, dueOn: nil), board: nil)
        #expect(flow.dueOn == nil)
        let sunday = try #require(
            Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 21)))
        flow.finish(.text, asked: false, now: sunday)
        flow.show(saved(dueOn: "2026-12-28"), board: nil)
        #expect(flow.dueOn == "2027-01-10")
        // A monthly rhythm was waiting for the next catch-up, and this is it.
        var waiting = saved(dueOn: "2026-12-28")
        waiting.nextRhythm = 30
        flow.show(waiting, board: nil)
        #expect(flow.dueOn == "2027-01-26")
    }

    // Spec: practice "saves nothing, asks for no sign-in and changes nothing you have". Break: a sign-in page in the
    // middle, a friend to plan with, or stars that say "First friend" to someone with five.
    @Test func practiceSavesNothing() {
        let flow = SetupFlow(at: .news, practice: true)
        flow.type(first: "Leo", last: "Park")
        flow.answer(rhythmDays: 14)
        flow.practise(with: board(streak: 12, state: .going, stars: 110))
        flow.next()
        flow.finish(.text, asked: false)
        // Nobody is saved, so there's no day Nudge would bring them up.
        #expect(flow.nextDay == nil)
        flow.next()
        #expect(flow.step == .flame)
        #expect(flow.flameDays == 12)
        #expect(flow.earned == [.init(words: "Your stars", stars: 110)])
        #expect(flow.saving == nil && flow.saved == nil && flow.api == nil)
        // Break: "Your flame shows here" to someone whose 12-day flame is paused.
        flow.practise(with: board(streak: 12, state: .paused, stars: 110))
        #expect(flow.flameDays == 12 && flow.flamePaused)
    }
}
