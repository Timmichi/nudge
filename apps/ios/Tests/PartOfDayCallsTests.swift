import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// A promise for a part of the day instead of a time (specs/005-promises, "The API"): sent and read back.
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
