import Foundation
import Testing

@testable import Nudge
@testable import NudgeUI

/// Coming up (specs/005-promises, "Coming up": `{ days: [{ date, name, items }], months: [{ month, name, count, days }]
/// }`; the app filters and searches friends' names, what and details).
@MainActor struct ComingUpTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private static func promise(_ id: String, _ text: String, label: String = "Promise", friends: [String] = [])
        -> String
    {
        let people = friends.map { #"{"id":"f-\#($0)","shortName":"\#($0)","state":"open","doneOn":null}"# }
        return #"{"type":"promise","promise":{"id":"\#(id)","kind":"promise","nudgeType":null,"text":"\#(text)","#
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

    // Break: dropping the months' days, so a month line opens empty, or mixing the next 14 days into the months.
    @Test func keepsTheDaysAndEachMonthsDays() async {
        let json =
            #"{"days":[{"date":"2026-12-12","name":"Sat","items":[\#(Self.promise("a", "Dinner", friends: ["Noah"]))]}],"#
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
        #expect(days.first?.items.first?.title == "Dinner with Noah")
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

    // Until this build shows reminders (spec 012, I5), a day with only reminders isn't listed, and a month counts only
    // its promises. Break: an empty day heading, or a month line saying 2 over one promise.
    @Test func leavesOutDaysWithOnlyRemindersAndCountsThePromises() async {
        let reminder =
            #"{"type":"reminder","reminder":{"id":"r","friendId":null,"what":"Call Mom","details":"","#
            + #""happensOn":null,"day":"2027-01-09","pings":[],"promiseId":null,"on":true,"done":false}}"#
        let json =
            #"{"days":[{"date":"2026-12-13","name":"Sun","items":[\#(reminder)]}],"#
            + #""months":[{"month":"2027-01","name":"January","count":2,"days":[{"date":"2027-01-09","name":"Sat","#
            + #""items":[\#(Self.promise("b", "Ski trip")),\#(reminder)]}]},"#
            + #"{"month":"2027-02","name":"February","count":1,"days":[{"date":"2027-02-01","name":"Mon","#
            + #""items":[\#(reminder)]}]}],"noDayYet":[]}"#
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

    // Break: a row with no names (the faces alone don't say who a ghost is), or a different rule for several friends
    // from the person chip's ("Sam & Priya", "Sam +2"; the chip rule of 2026-12-06).
    @Test func aRowSaysWhoItsWith() {
        #expect(Self.item(friends: ["Noah"]).title == "Dinner with Noah")
        #expect(Self.item(friends: ["Sam", "Priya"]).title == "Dinner with Sam & Priya")
        #expect(Self.item(friends: ["Sam", "Priya", "Leo"]).title == "Dinner with Sam +2")
        #expect(Self.item(text: "Go for a run").title == "Go for a run")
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
    }

    // Break: VoiceOver reads "1 reminders, collapsed" (docs/copy.md: digits, and the right singular).
    @Test(arguments: [(1, false, "1 reminder, collapsed"), (2, true, "2 reminders, expanded")])
    func noDayYetIsReadAloudInTheRightNumber(_ count: Int, _ open: Bool, _ words: String) {
        #expect(NoDayYetRow.spoken(count: count, isOpen: open) == words)
    }
}
