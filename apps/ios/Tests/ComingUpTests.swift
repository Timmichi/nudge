import Foundation
import Testing

@testable import Nudge
@testable import NudgeUI

/// Coming up (specs/005-promises, "Coming up": `{ days: [{ date, name, items }], months: [{ month, name, count, days }]
/// }`; the app filters and searches friends' names, what and details).
@MainActor struct ComingUpTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private static func promise(
        _ id: String, _ text: String, label: String = "Promise", friends: [String] = [], line: String? = nil
    ) -> String {
        let people = friends.map { #"{"id":"f-\#($0)","shortName":"\#($0)","state":"open","doneOn":null}"# }
        let lines = line.map { #""sentence":"\#($0)","shortSentence":"\#($0)","# } ?? ""
        return #"{"type":"promise","promise":{"id":"\#(id)","kind":"promise","nudgeType":null,"text":"\#(text)","#
            + lines
            + #""details":"Bring the big boxes","countsAs":"meet_up","stars":80,"day":"2026-12-12","time":null,"#
            + #""state":"open","label":"\#(label)","line":null,"place":null,"firstDay":"2026-12-12","#
            + #""keptYourWord":true,"bonusStars":40,"makesUpForBubbleId":null,"#
            + #""friends":[\#(people.joined(separator: ","))]}}"#
    }

    private static func item(text: String = "Dinner", label: String = "Promise", friends: [String] = []) -> ComingUpItem
    {
        ComingUpItem(
            id: "p", text: text, details: "Bring the big boxes", countsAs: .meetUp, label: label,
            friends: friends.map { .init(name: $0, contactId: nil) })
    }

    // Break: dropping the months' days, so a month line opens empty, or mixing the next 14 days into the months; a
    // row naming its friends apart from the server's line ("Text them with Jeun"; docs/copy.md, "Names in sentences").
    @Test func keepsTheDaysAndEachMonthsDays() async {
        let textJeun = Self.promise("a", "Text them", friends: ["Jeun"], line: "Text Jeun")
        let json =
            #"{"days":[{"date":"2026-12-12","name":"Sat","items":[\#(textJeun)]}],"#
            + #""months":[{"month":"2027-01","name":"January","count":1,"days":[{"date":"2027-01-09","name":"Sat","#
            + #""items":[\#(Self.promise("b", "Ski trip"))]}]}],"noDayYet":[]}"#
        let store = ComingUpStore(
            api: APIClient.make(config: config, transport: StubTransport(json: json), accessToken: { realToken }))
        await store.load()
        guard case .loaded(let days, let months) = store.state else {
            Issue.record("expected Coming up, got \(store.state)")
            return
        }
        #expect(days.map(\.date) == ["2026-12-12"])
        #expect(days.first?.items.first?.title == "Text Jeun")
        #expect(days.first?.items.first?.promise?.line == "Text Jeun")
        #expect(months.map(\.name) == ["January"])
        #expect(months.first?.days.first?.items.map(\.text) == ["Ski trip"])
        // Each row carries its promise, so tapping it opens the card. Break: a row with nothing to open.
        #expect(days.first?.items.first?.promise?.id == "a")
        #expect(months.first?.days.first?.items.first?.promise?.day == "2026-12-12")
    }

    // Spec 012, I5: a type this build doesn't know is skipped, so a later server never empties Coming up. Break: the
    // item's type read as a fixed list, which fails the whole read.
    @Test func skipsATypeItDoesntKnow() async {
        let json =
            #"{"days":[{"date":"2026-12-12","name":"Sat","items":[\#(Self.promise("a", "Dinner")),"#
            + #"{"type":"plan","plan":{"id":"x"}}]}],"months":[],"noDayYet":[]}"#
        let store = ComingUpStore(
            api: APIClient.make(config: config, transport: StubTransport(json: json), accessToken: { realToken }))
        await store.load()
        guard case .loaded(let days, _) = store.state else {
            Issue.record("expected Coming up, got \(store.state)")
            return
        }
        #expect(days.first?.items.map(\.text) == ["Dinner"])
    }

    // Spec 012, I5: a day holding only types this build doesn't know isn't listed, and a month counts what it shows.
    // Break: an empty day heading, or a month line saying 2 over one promise.
    @Test func leavesOutDaysWithNothingItKnowsAndCountsWhatItShows() async {
        let plan = #"{"type":"plan","plan":{"id":"x"}}"#
        let json =
            #"{"days":[{"date":"2026-12-13","name":"Sun","items":[\#(plan)]}],"#
            + #""months":[{"month":"2027-01","name":"January","count":2,"days":[{"date":"2027-01-09","name":"Sat","#
            + #""items":[\#(Self.promise("b", "Ski trip")),\#(plan)]}]},"#
            + #"{"month":"2027-02","name":"February","count":1,"days":[{"date":"2027-02-01","name":"Mon","#
            + #""items":[\#(plan)]}]}],"noDayYet":[]}"#
        let store = ComingUpStore(
            api: APIClient.make(config: config, transport: StubTransport(json: json), accessToken: { realToken }))
        await store.load()
        guard case .loaded(let days, let months) = store.state else {
            Issue.record("expected Coming up, got \(store.state)")
            return
        }
        #expect(days.isEmpty)
        #expect(months.map(\.name) == ["January"])
        #expect(months.first?.count == 1)
        #expect(store.countLine == "1 promise ahead")
    }

    // Break: a failed read showing an empty Coming up would look like every promise was gone.
    @Test func saysSoWhenItCantBeRead() async {
        let transport = StubTransport(status: .unauthorized, json: #"{"error":"unauthorized"}"#)
        let store = ComingUpStore(api: APIClient.make(config: config, transport: transport, accessToken: { realToken }))
        await store.load()
        #expect(store.state == .failed)
    }

    // Break: losing the time, or showing "Promise" where the frame shows the kind ("Meet up · 7 PM").
    @Test func theLineUnderItIsTheKindAndTime() {
        #expect(Self.item(label: "Promise · 7 PM").detail == "Meet up · 7 PM")
        #expect(Self.item(label: "Promise").detail == "Meet up")
    }

    // Break: search missing what the spec says it covers: friends' names, what and details.
    @Test func searchFindsNamesWhatAndDetails() {
        let dinner = Self.item(friends: ["Noah"])
        #expect(dinner.matches("noah"))
        #expect(dinner.matches("dinn"))
        #expect(dinner.matches("boxes"))
        #expect(!dinner.matches("Priya"))
        // The words the row shows (from /code-review). Break: "text j" hiding the row that reads "Text Jeun".
        var textJeun = Self.item(text: "Text them", friends: ["Jeun"])
        textJeun.shortSentence = "Text Jeun"
        #expect(textJeun.matches("text j"))
    }

    // Break: VoiceOver reads "1 reminders, collapsed" (docs/copy.md: digits, and the right singular).
    @Test(arguments: [(1, false, "1 reminder, collapsed"), (2, true, "2 reminders, expanded")])
    func noDayYetIsReadAloudInTheRightNumber(_ count: Int, _ open: Bool, _ words: String) {
        #expect(NoDayYetRow.spoken(count: count, isOpen: open) == words)
    }
}
