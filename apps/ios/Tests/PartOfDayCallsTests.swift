import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// A promise for a part of the day instead of a time (specs/005-promises, "The API"): sent, read back, and its reminder
/// on the card of a repeating one (specs/012-reminders, point 7).
@MainActor struct PartOfDayCallsTests {
    private static let untimed = PromiseCalls.Fields(
        text: "Basketball", details: "", countsAs: .meetUp, day: "2036-12-12", time: nil, place: "", friendIds: ["sam"]
    )
    private static func at(_ time: String) -> PromiseCalls.Fields { with { $0.time = time } }
    private static func during(_ part: DayPart) -> PromiseCalls.Fields { with { $0.partOfDay = part } }
    private static func with(_ change: (inout PromiseCalls.Fields) -> Void) -> PromiseCalls.Fields {
        var fields = untimed
        change(&fields)
        return fields
    }

    /// What a change from `before` to `after` sends, for one promise and for a repeat.
    private func sent(_ before: PromiseCalls.Fields, _ after: PromiseCalls.Fields) async throws -> [[String:
        AnyHashable]]
    {
        var bodies: [[String: AnyHashable]] = []
        for repeats in [false, true] {
            let transport = StubTransport(json: "{}")
            let api = APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: transport,
                accessToken: { realToken })
            if repeats {
                _ = await RegularCalls.change(api, id: "r1", from: before, to: after, remind: nil)
            } else {
                _ = await PromiseCalls.change(api, id: "p1", actionId: "a1", from: before, to: after)
            }
            let data = try #require(transport.bodies.first?.data(using: .utf8))
            bodies.append(try #require(try JSONSerialization.jsonObject(with: data) as? [String: AnyHashable]))
        }
        return bodies
    }

    // A time and a part of the day replace each other, and the server refuses both at once. Break: a time sent with a
    // part, a `remove` of what the other already replaced, or Evening tapped again leaving Evening saved.
    @Test func aPartAndATimeReplaceEachOther() async throws {
        #expect(
            try await sent(Self.untimed, Self.during(.evening)) == [["partOfDay": "evening"], ["partOfDay": "evening"]])
        #expect(
            try await sent(Self.at("18:00"), Self.during(.evening)) == [
                ["partOfDay": "evening"], ["partOfDay": "evening"],
            ])
        #expect(try await sent(Self.during(.evening), Self.at("18:00")) == [["time": "18:00"], ["time": "18:00"]])
        #expect(
            try await sent(Self.during(.evening), Self.untimed) == [
                ["remove": ["partOfDay"]], ["remove": ["partOfDay"]],
            ])
        var fields = Self.during(.evening)
        fields.time = "18:00"
        #expect(fields.partOfDay == nil)
        fields.partOfDay = .morning
        #expect(fields.time == nil)
    }

    // Staging runs `main`, so an answer may not have the field yet. Break: a promise that doesn't open without it, or
    // one for the evening read back with no time of day.
    @Test func itReadsBackWithAndWithoutThePart() throws {
        func read(_ json: String) throws -> PromiseItem {
            try #require(PromiseItem(JSONDecoder().decode(Components.Schemas.Bubble.self, from: Data(json.utf8))))
        }
        let plain = StopRepeatingTests.gym("p1", "2036-12-12").replacingOccurrences(of: #""time":"18:00","#, with: "")
        #expect(try read(plain).when == nil)
        let evening = try read("{\"partOfDay\":\"evening\"," + plain.dropFirst())
        #expect(evening.when == "Evening")
        #expect(PromiseCalls.Fields(evening).partOfDay == .evening)
        #expect(try read(StopRepeatingTests.gym("p1", "2036-12-12")).when == "6 PM")
        // So may its reminder's `byHand`.
        func reminder(_ byHand: String) throws -> ReminderItem? {
            try read(
                #"{"reminder":{"id":"rem1","friendId":null,"what":"Gym","details":"","happensOn":null,"day":null,"#
                    + #""pings":[],"promiseId":"p1","on":true,"done":false\#(byHand)},"# + plain.dropFirst()
            ).reminder
        }
        #expect(try #require(try reminder("")).byHand == nil)
        #expect(
            try reminder(#","byHand":{"times":false,"switch":true}"#)?.byHand == .init(times: false, switched: true))
    }

    /// A repeating date's reminder as its card shows it once its time of day goes from `before` to `after`. The date
    /// isn't made yet, so it goes by the repeat's own id.
    private func shown(
        _ time: String, on: Bool, from before: PromiseCalls.Fields, to after: PromiseCalls.Fields,
        _ change: RemindChange = RemindChange()
    ) -> ReminderItem {
        change.shown(
            on: .init(
                id: "rem1", friendId: "sam", what: "Basketball", details: "", happensOn: before.day, day: before.day,
                pings: [.init(day: before.day, time: time)], on: on, regularId: "rem1"), from: before, to: after)
    }

    // The card waits to save, so it works out the reminder the server will make. Break: Evening picked with the line
    // still "No reminder" or "at 9 AM", a reminder you changed by hand moved, or one you switched off back on.
    @Test func aRepeatingDatesReminderFollowsItsPart() {
        let evening = shown("09:00", on: false, from: Self.untimed, to: Self.during(.evening))
        #expect(evening.on)
        #expect(evening.pings.map(\.time) == ["17:00"])
        let atEight = shown("17:00", on: true, from: Self.during(.evening), to: Self.at("20:00"))
        #expect(atEight.pings.map(\.time) == ["19:00"])
        #expect(!shown("17:00", on: true, from: Self.during(.evening), to: Self.untimed).on)

        let byHand = shown("15:30", on: true, from: Self.during(.evening), to: Self.during(.morning))
        #expect(byHand.on)
        #expect(byHand.pings.map(\.time) == ["15:30"])
        #expect(!shown("17:00", on: false, from: Self.during(.evening), to: Self.during(.morning)).on)
    }

    // What you pick on the card is kept for the time of day it had when it opened. Break: 3:30 PM picked after Evening
    // showing as another time, or saved as one.
    @Test func aPingPickedAfterAPartStaysAsPicked() {
        let (before, after) = (Self.untimed, Self.during(.evening))
        let opened = ReminderItem(
            id: "rem1", friendId: "sam", what: "Basketball", details: "", happensOn: before.day, day: before.day,
            pings: [.init(day: before.day, time: "09:00")], on: false)
        for times in [["15:30"], ["17:00"], ["15:30", "17:00"]] {
            let toCome = times.map { ReminderItem.Ping(day: before.day, time: $0) }
            let change = RemindChange(opened, on: true, toCome: toCome, from: before, to: after)
            let now = change.shown(on: opened, from: before, to: after)
            #expect(now.on)
            #expect(now.pings == toCome)
        }
    }

    // The day and the part changed together, then 8:15 that morning picked, for every date. Break: the repeat keeping
    // its old reminder (moved later), or every date reminding you days too early (moved earlier).
    @Test(arguments: ["2036-12-14", "2036-12-10"])
    func aPingPickedForANewDayAndPartGoesToEveryDate(day: String) {
        let before = Self.at("18:00")
        var after = Self.during(.evening)
        after.day = day
        let opened = ReminderItem(
            id: "rem1", friendId: "sam", what: "Basketball", details: "", happensOn: before.day, day: before.day,
            pings: [.init(day: before.day, time: "17:00")], on: true)
        let picked = [ReminderItem.Ping(day: day, time: "08:15")]
        after.remind = RemindChange(opened, on: true, toCome: picked, from: before, to: after)
        #expect(after.remind.shown(on: opened, from: before, to: after).pings == picked)
        let every = after.forEveryDate(from: before).pingsForEveryDate(from: before)
        #expect(every == [.init(daysBefore: 0, time: "08:15")])
    }

    // A new time of day on a date that repeats asks first. Break: "Change Basketball?" for a move to the evening, or
    // the repeat's own evening left out of the sentence.
    @Test func theRepeatQuestionNamesThePart() {
        let promise = PromiseItem(
            id: "p1", text: "Gym", details: "", countsAs: .meetUp, day: "2026-12-22", time: "18:00", place: nil,
            keptYourWord: true, state: "open", friends: [], sentence: "Gym with Priya")
        func ask(from before: PromiseCalls.Fields, _ change: (inout PromiseCalls.Fields) -> Void) -> RepeatQuestion {
            var after = before
            change(&after)
            return RepeatQuestion(
                promise, .init(words: "Every Tue", regularId: "r1"), from: before, to: after, rule: nil,
                today: "2026-12-22", todayHasOne: true)
        }
        let atSix = PromiseCalls.Fields(promise)
        var evening = atSix
        evening.partOfDay = .evening
        let toEvening = ask(from: atSix) { $0.partOfDay = .evening }
        #expect(toEvening.title == "Move Gym to the evening?")
        #expect(toEvening.message == "Gym with Priya is every Tuesday at 6 PM.")
        #expect(toEvening.everyDate.detail == "Today's moves to the evening too")
        let toSeven = ask(from: evening) { $0.time = "19:00" }
        #expect(toSeven.message == "Gym with Priya is every Tuesday in the evening.")
        #expect(toSeven.justThis.detail == "Later ones stay in the evening")
    }
}
