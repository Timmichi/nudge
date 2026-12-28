import Foundation
import NudgeUI
import SwiftUI
import Testing

@testable import Nudge

/// "Catch up with Mom" can't be promised, and a new promise for a later day says what it leaves late
/// (specs/008-stars-streak, "Bubbles and what leaving one does"). Today is Wed, Dec 30.
@MainActor struct DueFriendPromiseTests {
    private typealias Promised = WasThatItTests.Promised

    /// Your friends, each with how they stand today: their tag, how late, and when they're due.
    private static func friends(_ standing: [(id: String, tag: String, late: Int, due: String)]) async -> FriendsStore {
        let friends = standing.map { id, tag, late, due in
            #"{"id":"\#(id)","firstName":"\#(id.capitalized)","shortName":"\#(id.capitalized)","rhythmDays":14,"#
                + #""birthday":null,"pips":3,"lastCaughtUpOn":null,"onBreak":null,"status":"","nudgesADay":1,"#
                + #""birthdayNudges":true,"standing":{"tag":"\#(tag)","daysLate":\#(late),"dueOn":"\#(due)"}}"#
        }
        let server = FakeServer([
            .json(.ok, #"{"groups":[{"group":"everyone_else","friends":[\#(friends.joined(separator: ","))]}]}"#)
        ])
        let store = FriendsStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }))
        await store.load()
        return store
    }

    private static func line(
        _ standing: [(id: String, tag: String, late: Int, due: String)], pastMidnight: Bool = false
    ) async -> String? {
        MoveWarning.new(with: await friends(standing).all, today: "2026-12-30", pastMidnight: pastMidnight)?.title
    }

    /// A new promise's card for `day`, with these friends on it.
    private func card(
        _ on: [String], day: String, promised: [Promised] = [], comingUp: Promised? = nil,
        ahead: [(day: String, friendIds: [String])] = [],
        _ check: (UIView) async throws -> Void
    ) async throws {
        let (store, server) = await WasThatItTests().store(promised)
        store.promisedAhead = { ahead }
        if let comingUp {
            let read = FakeServer.Answer.json(
                .ok,
                #"{"days":[{"date":"\#(comingUp.day)","name":"Fri","items":[{"type":"promise","promise":\#(comingUp.json)}]}],"#
                    + #""months":[],"noDayYet":[],"repeating":[]}"#)
            // The card reads other things as well, in no set order: whichever read is Coming up's gets it.
            server.answers = Array(repeating: read, count: 10)
        }
        let friends = await Self.friends([("mom", "drifting", 2, "2026-12-28"), ("leo", "caught_up", 0, "2027-01-04")])
        let mode = PromiseSheet.Mode.new(
            on.map { PromiseItem.Friend(id: $0, shortName: $0.capitalized, contactId: nil, state: "open") },
            text: "Dinner", day: day)
        try await VoiceOver.onScreen(
            TodaySheetView(sheet: .card(mode), store: store, photos: ContactPhotos(), friends: friends)
        ) { view in
            _ = try await VoiceOver.find("Promise it", in: view)
            try await check(view)
        }
    }

    // "The due bubble itself can't be promised: what's due today can't be put off" (Tim, 2026-12-27). Break: days to
    // promise back on its sheet.
    @Test func theDueSheetOffersNoDayToPromise() async throws {
        let (store, _) = await WasThatItTests().store([], nudge: WasThatItTests.nudge("rhythm"))
        store.sheet = .nudge("nudge")
        try await VoiceOver.onScreen(WasThatItTests.Sheets(store: store)) { view in
            _ = try await VoiceOver.find("What did you do?", in: view)
            let read = VoiceOver.read(in: view)
            #expect(!read.contains { $0.localizedCaseInsensitiveContains("promise") || $0 == "Another day" })
        }
    }

    // The spec's words, "tonight" from midnight to 3 AM. Drifting after you let go of a promise, and due today: that's
    // still due today. Break: today said at 1 AM, a late friend said to be due today, or a line about someone who isn't.
    @Test func itSaysWhoWouldBeLate() async {
        for tag in ["due", "drifting"] {
            #expect(
                await Self.line([("leo", tag, 0, "2026-12-30")]) == "Leo is due today and would be late until then.")
        }
        #expect(
            await Self.line([("leo", "due", 0, "2026-12-30")], pastMidnight: true)
                == "Leo is due tonight and would be late until then.")
        #expect(await Self.line([("leo", "drifting", 2, "2026-12-28")]) == "Leo stays late until then.")
        #expect(await Self.line([("leo", "drifting", 0, "2027-01-04")]) == nil)
        #expect(await Self.line([("leo", "caught_up", 0, "2027-01-04")]) == nil)
        #expect(await Self.line([]) == nil)
    }

    // "With several friends it's about the one due first." Break: whoever comes first on the card.
    @Test func withSeveralItsTheOneDueFirst() async {
        #expect(
            await Self.line([
                ("leo", "due", 0, "2026-12-30"), ("sam", "drifting", 1, "2026-12-29"),
                ("mom", "drifting", 4, "2026-12-26"),
            ])
                == "Mom stays late until then.")
        #expect(
            await Self.line([("sam", "caught_up", 0, "2027-01-04"), ("leo", "due", 0, "2026-12-30")])
                == "Leo is due today and would be late until then.")
    }

    // The card says it for a later day, about who is on it. Break: nothing said, or said on a promise for today, which
    // makes nobody late, or about a friend who isn't on it.
    @Test func theCardSaysItForALaterDay() async throws {
        try await card(["mom"], day: "2027-01-01") { view in
            _ = try await VoiceOver.find("Mom stays late until then.", in: view)
        }
        try await card(["mom"], day: "2026-12-30") { view in
            #expect(!VoiceOver.read(in: view).contains("Mom stays late until then."))
        }
        try await card(["leo"], day: "2027-01-01") { view in
            #expect(!VoiceOver.read(in: view).contains { $0.contains("until then") })
        }
    }

    // It's said under the faces, and room is made for it only when there's something to say (Tim, 2026-12-27, of a gap on
    // this page). Break: the line behind Promise it, where you'd scroll to read it, or a gap on a promise for today.
    @Test func theLineIsUnderTheFacesAndLeavesNoGapWithoutIt() async throws {
        var gaps: [CGFloat] = []
        for (day, last) in [
            ("2026-12-30", "Only you see this. Nobody on it is told."), ("2027-01-01", "Mom stays late until then."),
        ] {
            try await card(["mom"], day: day) { view in
                let line = try await VoiceOver.find(last, in: view).accessibilityFrame
                let row = try await VoiceOver.find("Counts as Meet up", in: view).accessibilityFrame
                gaps.append(row.minY - line.maxY)
            }
        }
        #expect(gaps[0] > 0)
        #expect(abs(gaps[0] - gaps[1]) < 1, "The same space under the last line, with and without the late one")
    }

    // "Never about one who already has a promise on a sooner day": you'll have caught up before this one. Break: Mom said
    // to stay late until Friday with a call promised tomorrow; or silence because of a promise after Friday or a late one.
    @Test(arguments: [("2026-12-30", false), ("2026-12-31", false), ("2027-01-02", true), ("2026-12-28", true)])
    func aSoonerPromiseTakesItsPlace(_ promisedFor: String, says: Bool) async throws {
        let promised = Promised(day: promisedFor, late: promisedFor < "2026-12-30" ? 2 : nil)
        try await card(["mom"], day: "2027-01-01", promised: [promised]) { view in
            #expect(VoiceOver.read(in: view).contains("Mom stays late until then.") == says)
        }
    }

    // The same for one past the 7 days Today holds, which only Coming up knows. Break (from /code-review): Mom said to
    // stay late until Jan 15 with dinner promised on Jan 8.
    @Test func aSoonerPromiseInComingUpTakesItsPlace() async throws {
        try await card(["mom"], day: "2027-01-15", comingUp: Promised(day: "2027-01-08")) { view in
            #expect(await eventually { !VoiceOver.read(in: view).contains("Mom stays late until then.") })
        }
    }

    // The same before the card's own read answers, or when it fails, as here: Coming up's list was read before the card
    // opened. Break (from /code-review): the late line shown until the read lands, or for good without one; or silence
    // because that list is from yesterday and still has yesterday's missed promise.
    @Test(arguments: [("2027-01-08", false), ("2027-01-15", true), ("2027-01-20", true), ("2026-12-29", true)])
    func comingUpsListIsEnough(_ promisedFor: String, says: Bool) async throws {
        try await card(["mom"], day: "2027-01-15", ahead: [(promisedFor, ["mom"])]) { view in
            #expect(VoiceOver.read(in: view).contains("Mom stays late until then.") == says)
        }
    }
}
