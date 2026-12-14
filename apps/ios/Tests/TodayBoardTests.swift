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
        friend: String? = "sam", alsoCancelled: String? = nil
    ) -> String {
        // Sam has a contact on this phone; Mom has none, so the server leaves contactId out.
        let contact = { (name: String) in name == "sam" ? #","contactId":"sam-contact""# : "" }
        let row = { (name: String, state: String) in
            #"{"id":"\#(name)","shortName":"\#(name.capitalized)"\#(contact(name)),"state":"\#(state)","doneOn":null}"#
        }
        let friends = [friend.map { row($0, state) }, alsoCancelled.map { row($0, "friend_cancelled") }]
            .compactMap(\.self).joined(separator: ",")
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
            \(bubble("y1", kind: "promise", label: "Promise", friend: nil)),
            \(bubble("d1", kind: "promise", label: "Promise", state: "done"))
          ],"friends":[{"id":"sam","name":"Sam","contactId":"sam-contact","count":4},{"id":"mom","name":"Mom","count":1}],
          "done":1,"total":6},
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
        #expect(today?.open.map(\.id) == ["n1", "p1", "b1", "j1", "y1"])
        #expect(today?.open.map(\.kind) == [.rhythm, .promise, .birthday, .justInTime, .promise])
        // Read from `friends` (the server sends `friend` as null here). A promise to yourself has no friend, so no chip
        // (decision B); Leo cancelled on p1, so he's off its chip. Break: reading F3's `friend`, or showing a friend
        // who cancelled.
        #expect(today?.open.map { $0.friends.map(\.shortName) } == [["Sam"], ["Sam"], ["Mom"], ["Sam"], []])
        // Break: the contact dropped on the way, so the chip and the strip show initials although Contacts has a photo.
        #expect(
            today?.open.map { $0.friends.map(\.contactId) } == [
                ["sam-contact"], ["sam-contact"], [nil], ["sam-contact"], [],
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

    /// Breaks if a friend's photo in the strip lights up (in colour, with a check) from the server's count of their
    /// bubbles rather than from what's still open for them (Tim, 2026-12-14: a photo stays grey until their thing is
    /// done). On this board Sam has 4 bubbles today, one done and 3 open; Mom one, open. Answering Sam's three leaves
    /// nothing open for him, so his photo lights; Mom's stays grey.
    @MainActor @Test func aFaceLightsUpOnceNothingIsOpenForThem() async {
        guard case .loaded(let board) = await load(StubTransport(json: answer)), let today = board.days.first else {
            Issue.record("expected a board")
            return
        }
        #expect(today.left(for: "sam") == 3)
        #expect(today.left(for: "mom") == 1)
        let answered = board.hiding(["n1", "p1", "j1"]).days[0]
        #expect(answered.left(for: "sam") == 0)
        #expect(answered.left(for: "mom") == 1)
        let faces = TodayView(
            board: board.hiding(["n1", "p1", "j1"]), photos: ContactPhotos(), stars: 0, onMenu: {},
            pill: nil, pips: { _ in nil }
        ).todayFaces
        #expect(faces.map(\.cleared) == [true, false])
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

    // Spec F3: the words change at 6 pm, so Today loads again then. Break: reloading at the wrong hour, or never after
    // 6 pm has passed today.
    @Test func reloadsAtTheNextSixPM() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        let at = { (day: Int, hour: Int) in
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
        }
        #expect(TodayScreen.nextSixPM(after: at(8, 10), calendar: calendar) == at(8, 18))
        #expect(TodayScreen.nextSixPM(after: at(8, 19), calendar: calendar) == at(9, 18))
    }

    // A promise to yourself stays on Today after your last friend goes (specs/004-today plan). Break: asking for a
    // friend on hasFriends alone.
    @Test func showsAPromiseToYourselfWithNoFriends() async {
        let lonely = """
            {"hasFriends":false,"rerollsPaused":false,"days":[{"date":"2026-12-08","name":"Tue","bubbles":[
              \(Self.bubble("y1", kind: "promise", label: "Promise", friend: nil))
            ],"friends":[],"done":0,"total":1}]}
            """
        let empty =
            #"{"hasFriends":false,"rerollsPaused":false,"days":[{"date":"2026-12-08","name":"Tue","bubbles":[],"friends":[],"done":0,"total":0}]}"#
        guard case .loaded(let withRun) = await load(StubTransport(json: lonely)),
            case .loaded(let nothing) = await load(StubTransport(json: empty))
        else {
            Issue.record("expected boards")
            return
        }
        #expect(!withRun.asksForAFriend)
        #expect(nothing.asksForAFriend)
    }
}
