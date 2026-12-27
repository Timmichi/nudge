import HTTPTypes
import NudgeUI
import OpenAPIRuntime
import SwiftUI
import Testing

@testable import Nudge

/// Noah's page as the phone shows it: what repeats with Noah (specs/016-repeats, rule 9).
@MainActor struct FriendPageTests {
    // Break: the page waiting for Noah's own answer, so what repeats came in late and pushed the rows under it down;
    // Priya's showing on Noah's page; or Noah's own answer, once here, not taking over.
    @Test func opensOnWhatComingUpReadThenShowsTheFriendsOwn() async throws {
        let server = RepeatsLater()
        try await VoiceOver.onScreen(await page(server)) { view in
            let first = try await opensOn(view)
            #expect(first == ["Gym"])
            await server.answer(
                .ok, #"{"regulars":[\#(Self.regular("r3", "Basketball")),\#(Self.regular("r1", "Gym"))]}"#)
            #expect(await eventually { repeats(in: view) == ["Basketball", "Gym"] })
        }
    }

    // Break: a failed read emptying the list that shows.
    @Test func aFailedReadKeepsTheList() async throws {
        let server = RepeatsLater()
        try await VoiceOver.onScreen(await page(server)) { view in
            let first = try await opensOn(view)
            #expect(first == ["Gym"])
            await server.answer(.internalServerError, "")
            while await !server.answered { try await Task.sleep(for: .milliseconds(5)) }
            // Time for the page to have taken the failure in.
            try await Task.sleep(for: .milliseconds(300))
            #expect(repeats(in: view) == ["Gym"])
        }
    }

    // Break: "With Noah" coming in late and pushing "Nudges a day" down as you reach for it.
    @Test func whatIsUnderTheHistoryWaitsForIt() async throws {
        let server = RepeatsLater(holdsHistory: true)
        try await VoiceOver.onScreen(await page(server)) { view in
            _ = try await VoiceOver.find("More about Noah", in: view)
            #expect(!showsSettings(view))
            await server.answerHistory()
            #expect(await eventually { showsSettings(view) })
            #expect(VoiceOver.read(in: view).contains("Called, Wed, Dec 16, 20 stars"))
        }
    }

    // Break: a server that never answers the history leaving no way to take a break from Noah.
    @Test func whatIsUnderTheHistoryShowsWithoutItInTheEnd() async throws {
        try await VoiceOver.onScreen(await page(RepeatsLater(holdsHistory: true))) { view in
            _ = try await VoiceOver.find("More about Noah", in: view)
            #expect(await eventually { showsSettings(view) })
        }
    }

    // Break: "13 of 16" doing nothing, or stopping at what's loaded, with the late one still behind "Show more".
    @Test func onTimeGoesToEverythingYouDid() async throws {
        // Enough calls that the title can reach the top of the screen, and the late one on the next page.
        let calls = (3...16).map { Self.did("b\($0)", daysAgo: $0) }.joined(separator: ",")
        let late = #"[{"id":"due","kind":"late","day":"\#(Self.day(60))"}]"#
        try await VoiceOver.onScreen(await page(RepeatsLater(history: "[\(calls)]", older: late))) { view in
            let title = try await VoiceOver.find("WITH NOAH", in: view)
            let onTime = try await VoiceOver.find("On time, last 90 days: 13 of 16", in: view)
            #expect(await eventually { onTime.accessibilityTraits.contains(.button) })
            #expect(!showsLate(view))
            let below = title.accessibilityFrame.minY

            #expect(onTime.accessibilityActivate())
            #expect(await eventually { showsLate(view) })
            #expect(
                await eventually { (100...200).contains(title.accessibilityFrame.minY) },
                "The list should be at the top: it was at \(below), and is at \(title.accessibilityFrame.minY)")
        }
    }

    // Break: a button that goes nowhere, for a friend with nothing in the list.
    @Test func withNothingInTheListOnTimeIsNoButton() async throws {
        try await VoiceOver.onScreen(await page(RepeatsLater(history: "[]"))) { view in
            #expect(await eventually { showsSettings(view) })
            let onTime = try await VoiceOver.find("On time, last 90 days: 13 of 16", in: view)
            #expect(!onTime.accessibilityTraits.contains(.button))
        }
    }

    private static func did(_ id: String, daysAgo: Int) -> String {
        #"{"id":"\#(id)","kind":"did","day":"\#(day(daysAgo))","countsAs":"call","stars":20}"#
    }

    private static func day(_ ago: Int) -> String { LocalDay.adding(-ago, to: NudgeDay.of(.now)) }

    private func showsLate(_ view: UIView) -> Bool {
        VoiceOver.read(in: view).contains { $0.hasPrefix("Late catch-up") }
    }

    // Break: "Caught up" on the page keeping its pill to itself, so it's gone, and Undo with it, once the page is left.
    @Test func caughtUpShowsItsPillHereAfterLeavingTooAndUndoTakesItBack() async throws {
        let server = RepeatsLater()
        let friends = await store(server)
        let first = page(friends)
        try await VoiceOver.onScreen(first) { view in
            _ = try await VoiceOver.find("More about Noah", in: view)
            first.caughtUp(.init(bubbleId: "b1", changeId: "c1", kind: .call, stars: 20), with: "Noah")
            _ = try await VoiceOver.find("Undo", in: view)
        }
        try await VoiceOver.onScreen(page(friends)) { view in
            let undo = try await VoiceOver.find("Undo", in: view)
            #expect(undo.accessibilityActivate())
            #expect(await eventually { friends.pill == nil })
        }
        for _ in 0..<200 where await server.undone.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await server.undone == ["/v1/bubbles/b1/undo"])
    }

    private func showsSettings(_ view: UIView) -> Bool {
        VoiceOver.read(in: view).contains { $0.hasPrefix("Take a break from Noah") }
    }

    /// Noah's page, opened after Coming up read a repeat with Noah and one with Priya.
    private func page(_ server: RepeatsLater) async -> some View {
        page(await store(server)).environment(\.scenePhase, .active)
    }

    private func store(_ server: RepeatsLater) async -> FriendsStore {
        let friends = FriendsStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: server,
                accessToken: { realToken }))
        await friends.load()
        return friends
    }

    private func page(_ friends: FriendsStore) -> FriendPage {
        FriendPage(
            id: "f1", store: friends, photos: ContactPhotos(),
            repeating: [Self.item("r1", "Gym", with: "f1"), Self.item("r2", "Yoga", with: "f2")],
            flame: FlameNow(),
            today: TodayStore(
                api: APIClient.make(
                    config: appConfig(apiBaseURL: "https://api.example.com"), transport: FailingTransport(),
                    accessToken: { realToken }))
        )
    }

    /// What repeats once the page is up, while Noah's own answer is still on its way.
    private func opensOn(_ view: UIView) async throws -> [String] {
        let isUp = await eventually { VoiceOver.read(in: view).contains("More about Noah") }
        try #require(isUp, "Noah's page should be up; VoiceOver reads \(VoiceOver.read(in: view))")
        _ = await eventually { !repeats(in: view).isEmpty }
        return repeats(in: view)
    }

    /// What repeats, as VoiceOver reads each row: "Gym, With Noah · Every Tue, …".
    private func repeats(in view: UIView) -> [String] {
        VoiceOver.read(in: view).filter { $0.contains("Every Tue") }.map { String($0.prefix { $0 != "," }) }
    }

    private static func item(_ id: String, _ text: String, with friend: String) -> RepeatItem {
        RepeatItem(
            id: id, friendIds: [friend], text: text, details: "", countsAs: .meetUp, time: "18:00", words: "Every Tue",
            next: "2030-01-01", pings: [])
    }

    private static func regular(_ id: String, _ text: String) -> String {
        #"{"id":"\#(id)","friendIds":["f1"],"text":"\#(text)","details":"","countsAs":"meet_up","place":null,"#
            + #""time":"18:00","repeat":{"every":"week","interval":1,"weekdays":[2],"startsOn":"2026-12-22"},"#
            + #""words":"Every Tue","next":"2030-01-01","remind":{"on":true,"pings":null},"endedAt":null,"recent":null}"#
    }
}

/// Answers the list of friends (Noah alone) at once, and what repeats with Noah, or a held history, only when told to.
/// No network.
private actor RepeatsLater: ClientTransport {
    private var repeats: (HTTPResponse.Status, String)?
    private(set) var answered = false
    private(set) var undone: [String] = []
    private var holdsHistory: Bool

    private let history: String
    /// The page after it, when there is one.
    private let older: String?

    init(
        holdsHistory: Bool = false,
        history: String = #"[{"id":"b1","kind":"did","day":"2026-12-16","countsAs":"call","stars":20}]"#,
        older: String? = nil
    ) {
        self.holdsHistory = holdsHistory
        self.history = history
        self.older = older
    }

    func answerHistory() { holdsHistory = false }

    func answer(_ status: HTTPResponse.Status, _ json: String) { repeats = (status, json) }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var (status, json) = (
            HTTPResponse.Status.ok,
            #"{"groups":[{"group":"needs_you","friends":[]},{"group":"this_week","friends":[]},"#
                + #"{"group":"everyone_else","friends":[{"id":"f1","firstName":"Noah","shortName":"Noah","#
                + #""rhythmDays":14,"birthday":null,"pips":3,"lastCaughtUpOn":null,"onBreak":null,"#
                + #""status":"Rhythm due Dec 20","onTime":{"good":13,"of":16},"nudgesADay":1,"birthdayNudges":true}]},"#
                + #"{"group":"taking_a_break","friends":[]}]}"#
        )
        if let path = request.path, path.hasSuffix("/undo") {
            undone.append(path)
            json = #"{"ok":true}"#
        }
        if operationID == "getFriendHistory" {
            while holdsHistory { try await Task.sleep(for: .milliseconds(5)) }
            json =
                if let older, request.path?.contains("after=") == true {
                    #"{"items":\#(older),"next":null}"#
                } else {
                    #"{"items":\#(history),"next":\#(older == nil ? "null" : #""p2""#)}"#
                }
        }
        if operationID == "listRegulars" {
            while repeats == nil { try await Task.sleep(for: .milliseconds(5)) }
            (status, json) = repeats ?? (status, json)
            answered = true
        }
        var response = HTTPResponse(status: status)
        response.headerFields[.contentType] = "application/json"
        return (response, HTTPBody(json))
    }
}
