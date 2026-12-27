import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Today reads its 7 days from GET /v1/today (specs/004-today, "The API"; apps/api/openapi.json): the server's order
/// as given, its words, what was done, and the strip's faces.
struct TodayBoardTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    private func load(_ transport: StubTransport) async -> TodayBoard.Result {
        await TodayBoard.load(from: APIClient.make(config: config, transport: transport, accessToken: { realToken }))
    }

    private static func bubble(
        _ id: String, kind: String, nudgeType: String? = nil, label: String, line: String? = nil,
        state: String = "open",
        friend: String = "sam", alsoCancelled: String? = nil
    ) -> String {
        // Sam has a contact on this phone; Mom has none, so the server leaves contactId out.
        let contact = { (name: String) in name == "sam" ? #","contactId":"sam-contact""# : "" }
        let row = { (name: String, state: String) in
            #"{"id":"\#(name)","shortName":"\#(name.capitalized)"\#(contact(name)),"state":"\#(state)","doneOn":null}"#
        }
        let friends = ([row(friend, state)] + [alsoCancelled].compactMap(\.self).map { row($0, "friend_cancelled") })
            .joined(separator: ",")
        let type = nudgeType.map { #""\#($0)""# } ?? "null"
        let under = line.map { #""\#($0)""# } ?? "null"
        // `friend` is F3's single friend, which the server still sends for older builds; the app reads `friends`.
        return #"""
            {"id":"\#(id)","kind":"\#(kind)","nudgeType":\#(type),"text":"Title \#(id)","details":"","countsAs":"text",
             "stars":5,"day":"2026-12-08","time":null,"state":"\#(state)","label":"\#(label)","line":\#(under),
             "place":null,"firstDay":null,"keptYourWord":false,"bonusStars":0,"makesUpForBubbleId":null,
             "friends":[\#(friends)],"friend":null}
            """#
    }

    // A board whose order isn't any order the phone could work out (a nudge before a promise), so a phone that sorted
    // would change it; and a later day.
    private let answer = """
        {"hasFriends":true,"rerollsPaused":false,"days":[
          {"date":"2026-12-08","name":"Tue","bubbles":[
            \(bubble("n1", kind: "nudge", nudgeType: "rhythm", label: "Rhythm · due today", line: "This, or any catch-up today")),
            \(bubble("p1", kind: "promise", label: "Promise · 6 PM", alsoCancelled: "leo")),
            \(bubble("b1", kind: "nudge", nudgeType: "birthday", label: "Birthday · today", friend: "mom")),
            \(bubble("j1", kind: "nudge", nudgeType: "just_in_time", label: "Nudge · today only")),
            \(bubble("d1", kind: "promise", label: "Promise", state: "done"))
          ],"friends":[{"id":"sam","name":"Sam","contactId":"sam-contact","count":4},{"id":"mom","name":"Mom","count":1}],
          "done":1,"total":5},
          {"date":"2026-12-09","name":"Wed","bubbles":[
            \(bubble("w1", kind: "promise", label: "Promise"))
          ],"friends":[{"id":"sam","name":"Sam","contactId":"sam-contact","count":1}],"done":0,"total":1}
        ]}
        """

    // Break: sorting on the phone, dropping the server's words, counting done bubbles as open, or losing the later days.
    @Test func keepsTheServersDaysOrderAndWords() async {
        guard case .loaded(let board) = await load(StubTransport(json: answer)) else {
            Issue.record("expected a board")
            return
        }
        let today = board.days.first
        #expect(today?.open.map(\.id) == ["n1", "p1", "b1", "j1"])
        #expect(today?.open.map(\.kind) == [.rhythm, .promise, .birthday, .justInTime])
        // Read from `friends` (the server sends `friend` as null here). Leo cancelled on p1, so he's off its chip.
        // Break: reading F3's `friend`, or showing a friend who cancelled.
        #expect(today?.open.map { $0.friends.map(\.shortName) } == [["Sam"], ["Sam"], ["Mom"], ["Sam"]])
        // Break: the contact dropped on the way, so the chip and the strip show initials although Contacts has a photo.
        #expect(
            today?.open.map { $0.friends.map(\.contactId) } == [
                ["sam-contact"], ["sam-contact"], [nil], ["sam-contact"],
            ])
        #expect(today?.open.first?.label == "Rhythm · due today")
        #expect(today?.open.first?.line == "This, or any catch-up today")
        #expect(today?.done == 1)
        #expect(
            today?.faces == [
                .init(friendID: "sam", name: "Sam", contactId: "sam-contact", count: 4),
                .init(friendID: "mom", name: "Mom", contactId: nil, count: 1),
            ])
        #expect(board.days.map(\.name) == ["Tue", "Wed"])
        #expect(board.days.last?.open.map(\.id) == ["w1"])
        #expect(board.contactIds == ["sam-contact"])
    }

    // What Friends says to do next comes from here (specs/003-friends, "The list"). On this board only p1 is a promise
    // that's open today, for Sam; Leo cancelled on it, and Wednesday's isn't for today. Break: a nudge read as a promise,
    // one named for Leo, or a later day's.
    @Test func todaysOpenPromisesByFriend() async {
        guard case .loaded(let board) = await load(StubTransport(json: answer)) else {
            Issue.record("expected a board")
            return
        }
        #expect(board.openPromises == ["sam": .init(countsAs: .text, daysLate: 0)])
        #expect(board.hiding(["p1"]).openPromises.isEmpty)
    }

    /// Breaks if a friend's photo in the strip lights up (in colour, with a check) from the server's count of their
    /// bubbles rather than from what's still open for them (Tim, 2026-12-14: a photo stays grey until their thing is
    /// done). On this board Sam has 4 bubbles today, one done and 3 open, one of them Nudge's optional one, which his
    /// photo doesn't wait for (spec 004, step 4); Mom one, open. With Sam's answered his photo lights; Mom's stays grey.
    @MainActor @Test func aFaceLightsUpOnceNothingIsOpenForThem() async {
        guard case .loaded(let board) = await load(StubTransport(json: answer)), let today = board.days.first else {
            Issue.record("expected a board")
            return
        }
        #expect(today.left(for: "sam") == 2)
        #expect(board.hiding(["n1", "p1"]).days[0].left(for: "sam") == 0)
        #expect(today.left(for: "mom") == 1)
        let answered = board.hiding(["n1", "p1", "j1"]).days[0]
        #expect(answered.left(for: "sam") == 0)
        #expect(answered.left(for: "mom") == 1)
        let faces = TodayView(
            board: board.hiding(["n1", "p1", "j1"]), photos: ContactPhotos(), stars: 0, onMenu: {},
            pill: nil
        ).todayFaces
        #expect(faces.map(\.cleared) == [true, false])
        // Today's card and the bubble both hear that it's past midnight.
        let night = TodayView(
            board: board, photos: ContactPhotos(), stars: 0, onMenu: {}, pill: nil, pastMidnight: true)
        #expect(night.date == "Tonight")
        #expect(night.bubbles.first?.label == "Due tonight")
    }

    // Spec 004, step 4: Nudge's optional bubble isn't part of the day's count, so today's card shows only who the day
    // is for. Break: Sam waiting on the card for a bubble nobody has to do, or nobody on it when that's all there is.
    @Test func todaysCardLeavesOutAFriendWithOnlyAnOptionalBubble() async {
        func faces(_ bubbles: [String], _ friends: [String], total: Int, hiding: Set<String> = []) async -> [String] {
            let counts = friends.map { #"{"id":"\#($0)","name":"\#($0.capitalized)","count":1}"# }
            let answer =
                #"{"hasFriends":true,"rerollsPaused":false,"days":[{"date":"2026-12-08","name":"Tue","#
                + #""bubbles":[\#(bubbles.joined(separator: ","))],"friends":[\#(counts.joined(separator: ","))],"#
                + #""done":0,"total":\#(total)}]}"#
            guard case .loaded(let board) = await load(StubTransport(json: answer)) else { return [] }
            return board.hiding(hiding).days[0].countedFaces.map(\.name)
        }
        let song = Self.bubble("j1", kind: "nudge", nudgeType: "just_in_time", label: "Nudge · today only")
        let call = Self.bubble("p1", kind: "promise", label: "Promise", friend: "mom")
        let called = Self.bubble("p1", kind: "promise", label: "Promise", state: "done", friend: "mom")
        #expect(await faces([call, song], ["mom", "sam"], total: 1) == ["Mom"])
        #expect(await faces([called, song], ["mom", "sam"], total: 1) == ["Mom"])
        #expect(await faces([song], ["sam"], total: 0) == ["Sam"])
        // Sam's skipped, and the skip is on its way: he doesn't show as done meanwhile.
        #expect(await faces([call, song], ["mom", "sam"], total: 1, hiding: ["j1"]) == ["Mom"])
    }

    // Spec F3: the all-clear moment is for a day just finished. Break: it plays over a bubble whose answer didn't save.
    @MainActor @Test func aBubbleThatComesBackEndsTheAllClear() {
        #expect(TodayView.cameBack([], ["j1"]))
        #expect(TodayView.cameBack(["j1"], ["j1", "p1"]))
        #expect(!TodayView.cameBack(["j1", "p1"], ["j1"]))
    }

    // Break: the wrong path or method.
    @Test func asksForToday() async {
        let transport = StubTransport(json: answer)
        _ = await load(transport)
        #expect(transport.requests.first?.method == .get)
        #expect(transport.requests.first?.path == "/v1/today")
    }

    // Break: showing an empty Today when the server couldn't be reached hides that nothing loaded.
    @Test func failsOnAnyOtherAnswer() async {
        #expect(await load(StubTransport(status: .notFound, json: #"{"error":"not_found"}"#)) == .failed)
        #expect(await load(StubTransport(status: .internalServerError, json: #"{"error":"x"}"#)) == .failed)
        let offline = APIClient.make(config: config, transport: FailingTransport(), accessToken: { realToken })
        #expect(await TodayBoard.load(from: offline) == .failed)
    }

    // Break: a time zone moving the date line to the day before or after.
    @Test func writesTheHeaderDateAsTheDayItIs() {
        #expect(TodayView.headerDate("2026-12-08") == "Tue, Dec 8")
    }

    // The day ends at 3 AM (specs/004-today). Break: the new day coming in at midnight, or "Tonight" said all morning.
    @Test func theDayEndsAtThreeAM() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        let at = { (day: Int, hour: Int) in
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
        }
        #expect(NudgeDay.end(after: at(8, 23), calendar: calendar) == at(9, 3))
        #expect(NudgeDay.end(after: at(9, 1), calendar: calendar) == at(9, 3))
        #expect(NudgeDay.end(after: at(9, 3), calendar: calendar) == at(10, 3))
        #expect(
            [23, 0, 2, 3].map { NudgeDay.isPastMidnight(at(9, $0), calendar: calendar) } == [false, true, true, false])
        #expect(calendar.component(.day, from: NudgeDay.date(at: at(9, 1), calendar: calendar)) == 8)
    }

    // Clocks go forward in New York on Sun, Mar 14, 2027: 3 AM comes two hours after midnight. Break: the empty Today
    // still saying Saturday at 3 AM that day.
    @Test func theNewDayStartsAtThreeWhenClocksGoForward() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let day = { (hour: Int) throws in
            let now = try #require(
                calendar.date(from: DateComponents(year: 2027, month: 3, day: 14, hour: hour)))
            return calendar.component(.day, from: NudgeDay.date(at: now, calendar: calendar))
        }
        #expect(try day(1) == 13)
        #expect(try day(3) == 14)
    }

    // With your last friend gone, Today asks who you want to keep up with (specs/004-today). Break: it asking while you
    // still have friends and only a quiet day.
    @Test func asksForAFriendOnlyWithNone() async {
        func quiet(hasFriends: Bool) async -> TodayBoard? {
            let days = #"[{"date":"2026-12-08","name":"Tue","bubbles":[],"friends":[],"done":0,"total":0}]"#
            let json = #"{"hasFriends":\#(hasFriends),"rerollsPaused":false,"days":\#(days)}"#
            guard case .loaded(let board) = await load(StubTransport(json: json)) else { return nil }
            return board
        }
        #expect(await quiet(hasFriends: false)?.asksForAFriend == true)
        #expect(await quiet(hasFriends: true)?.asksForAFriend == false)
    }
}
