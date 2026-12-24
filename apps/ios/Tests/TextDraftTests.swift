import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import Nudge

/// Show up now · Text's draft and Change it (specs/007-hold-drop E; board "Exploring · Text draft, Change it"). The
/// network is faked; the answers are the API's, as `specs/007-hold-drop` "The API" gives them.
@MainActor struct TextDraftTests {
    private let config = appConfig(apiBaseURL: "https://api.example.com")

    /// A desk for Sam on bubble b1 whose server answers each request with the next of `answers`.
    private func desk(_ answers: [(HTTPResponse.Status, String)]) -> (TextDraftDesk, RecordingTransport) {
        let transport = RecordingTransport(answers)
        let api = APIClient.make(config: config, transport: transport, accessToken: { realToken })
        return (
            TextDraftDesk(api: api, bubble: "b1", friend: "f1", clock: ContinuousClock(), retryPause: .zero), transport
        )
    }

    private static func drafted(_ text: String, left: Int) -> (HTTPResponse.Status, String) {
        (.ok, #"{"text":"\#(text)","draftsLeft":\#(left)}"#)
    }

    private static let noConsent: (HTTPResponse.Status, String) = (.conflict, #"{"error":"no_consent"}"#)
    private static let consentSaved: (HTTPResponse.Status, String) = (.noContent, "")

    // Spec 010, decision 8 and "What Allow covers": before Allow, a draft asks with the consent sheet; Allow saves it
    // and writes the draft. Break: no_consent read as a failure, leaving an empty bubble and no way to Allow.
    @Test func aFirstDraftBeforeAllowAsksThenAllowWritesIt() async throws {
        let (desk, transport) = desk([Self.noConsent, Self.consentSaved, Self.drafted("Hey Sam!", left: 3)])
        await desk.start()
        try #require(desk.waitingOnConsent != nil)
        await desk.allow()
        #expect(desk.waitingOnConsent == nil)
        #expect(try transport.body(1)["allow"] as? Bool == true)
        #expect(desk.text == "Hey Sam!")
        #expect(desk.leftWords == "3 changes left")
    }

    // Break: a change stopped by no_consent lost after Allow, or shown as "Couldn't change it" for good.
    @Test func aChangeBeforeAllowIsMadeAfterAllow() async throws {
        let (desk, transport) = desk([
            Self.drafted("Hey Sam!", left: 3), Self.noConsent, Self.consentSaved,
            Self.drafted("Sam!! Miss you", left: 2),
        ])
        await desk.start()
        await desk.change(.warmer)
        #expect(desk.problem == nil)
        try #require(desk.waitingOnConsent != nil)
        await desk.allow()
        #expect(try transport.body(3)["change"] as? String == "warmer")
        #expect(desk.text == "Sam!! Miss you")
        guard case .changed("Made it warmer", _) = desk.status else {
            Issue.record("expected Made it warmer · Undo, got \(desk.status)")
            return
        }
    }

    // Spec 010, decision 8: Not now keeps Nudge's AI off and closes the sheet; the bubble is yours to type in, with no
    // error. Break: Not now not sent, the sheet staying, or an error line under the bubble.
    @Test func notNowLeavesTheBubbleToTypeIn() async throws {
        let (desk, transport) = desk([Self.noConsent, Self.consentSaved])
        await desk.start()
        try #require(desk.waitingOnConsent != nil)
        await desk.notNow()
        #expect(desk.waitingOnConsent == nil)
        #expect(try transport.body(1)["allow"] as? Bool == false)
        #expect(desk.problem == nil)
        #expect(desk.status == .idle)
    }

    // From /code-review: your own change, typed under the chips, is kept while the consent sheet takes Show up's place,
    // and after Not now. Break: the words kept only in the view, so they're gone when Show up comes back.
    @Test func aChangeYouTypedOutlivesTheConsentSheet() async throws {
        let (desk, _) = desk([Self.drafted("Hey Sam!", left: 3), Self.noConsent, Self.consentSaved])
        await desk.start()
        desk.ownChange = "mention the concert on Friday"
        await desk.change(.words(desk.ownChange))
        try #require(desk.waitingOnConsent != nil)
        await desk.notNow()
        #expect(desk.ownChange == "mention the concert on Friday")
    }

    // From /code-review: Allow that can't be saved says how to go on, and the bubble stays to type in. Break: the error
    // dropped, or the sheet left waiting with no way out.
    @Test func anAllowThatCantBeSavedSaysHowToGoOn() async throws {
        let down: (HTTPResponse.Status, String) = (.internalServerError, "{}")
        let (desk, _) = desk([Self.noConsent, down, down, down])
        await desk.start()
        try #require(desk.waitingOnConsent != nil)
        await desk.allow()
        #expect(desk.waitingOnConsent == nil)
        #expect(desk.problem == "Couldn't reach Nudge. Close this and open it again, or write your own.")
    }

    // Break: Undo still showing after you edit the words by hand, so a tap on it throws your typing away (E: "it goes
    // away once you edit the words by hand").
    @Test func undoGoesAwayOnceYouEditTheWords() async {
        let (desk, _) = desk([Self.drafted("Hey Sam!", left: 3), Self.drafted("Hey Sam, miss you!", left: 2)])
        await desk.start()
        await desk.change(.warmer)
        guard case .changed("Made it warmer", _) = desk.status else {
            Issue.record("expected Made it warmer · Undo, got \(desk.status)")
            return
        }
        desk.text = "Hey Sam, miss you! Lunch Friday?"
        desk.edited()
        #expect(desk.status == .idle)
    }

    // Break: Undo sending another request than the change's, or the words before it not shown with the change given
    // back (E: "brings the earlier words back and gives the change back").
    @Test func undoBringsTheWordsBeforeTheChangeBack() async throws {
        let (desk, transport) = desk([
            Self.drafted("Hey Sam!", left: 3), Self.drafted("Hey Sam, miss you!", left: 2),
            Self.drafted("Hey Sam!", left: 3),
        ])
        await desk.start()
        await desk.change(.warmer)
        await desk.undo()
        #expect(desk.text == "Hey Sam!")
        #expect(desk.leftWords == "3 changes left")
        #expect(desk.status == .idle)
        let change = try transport.body(1)
        let undo = try transport.body(2)
        #expect(undo["actionId"] as? String == change["actionId"] as? String)
    }

    // Break: a change sent with Nudge's last words instead of yours, so a number you typed into the draft is lost
    // (E: "a change rewrites the words in the bubble, your hand edits included").
    @Test func aChangeSendsTheWordsInTheBubbleWithYourEdits() async throws {
        let (desk, transport) = desk([
            Self.drafted("Hey Sam!", left: 3), Self.drafted("Sam! Call 415-555-0199", left: 2),
        ])
        await desk.start()
        desk.text = "Hey Sam! Call me at 415-555-0199"
        await desk.change(.shorter)
        let sent = try transport.body(1)
        #expect(sent["change"] as? String == "shorter")
        #expect(sent["current"] as? String == "Hey Sam! Call me at 415-555-0199")
        #expect(desk.text == "Sam! Call 415-555-0199")
    }

    // Break: a change that fails clearing your words or using a change (E: "a change that fails keeps your words").
    @Test func aChangeThatFailsKeepsYourWords() async {
        let (desk, _) = desk([Self.drafted("Hey Sam!", left: 3), (.conflict, #"{"error":"nudge_unavailable"}"#)])
        await desk.start()
        desk.text = "Hey Sam! See you Friday"
        await desk.change(.words("mention the game"))
        #expect(desk.text == "Hey Sam! See you Friday")
        #expect(desk.leftWords == "3 changes left")
        #expect(desk.problem == "Couldn't change it · Try again")
    }

    // Break: a change asked with none left (a fifth draft), or the words left showing changes (decision B: 4 in all).
    @Test func withNoChangesLeftNothingIsAsked() async {
        let (desk, transport) = desk([Self.drafted("Hey Sam!", left: 0)])
        await desk.start()
        await desk.change(.casual)
        #expect(desk.leftWords == "No changes left")
        #expect(transport.count == 1)
    }

    // Break: an & or + in the words ending the text early in Messages, or the number's brackets breaking the link.
    @Test func messagesGetsTheWholeTextAndTheNumber() {
        let link = TextDraftDesk.messagesLink(to: "(415) 555-0199", body: "Pizza & a movie? +1 if yes")
        #expect(link?.absoluteString == "sms:4155550199&body=Pizza%20%26%20a%20movie%3F%20%2B1%20if%20yes")
        #expect(TextDraftDesk.messagesLink(to: nil, body: "Hi")?.absoluteString == "sms:&body=Hi")
    }

    // Break: the mobile told by the label's words, which are in the phone's language ("Mobil"), so a text goes to a
    // landline listed first.
    @Test func aTextGoesToTheirMobile() {
        let numbers = [
            ContactNumbers.Number(label: "Privat", digits: "212 555 0100"),
            ContactNumbers.Number(label: "Mobil", digits: "415 555 0199", mobile: true),
        ]
        #expect(TextDraftButtons.textable(numbers)?.digits == "415 555 0199")
    }

    // Break: Show up now asking a new first draft over the saved one (using one of the 4 and losing the words), or
    // Undo lost after closing the app (spec E: "finds the saved draft ... no new first draft").
    @Test func theSavedDraftOpensWithItsChangesLeftAndUndo() async throws {
        let warmer = "6f1a2b3c-0000-4000-8000-000000000001"
        let (desk, transport) = desk([
            (.ok, #"{"text":"Hey Sam, miss you!","friendId":"f1","draftsLeft":2,"undo":"\#(warmer)"}"#),
            Self.drafted("Hey Sam!", left: 3),
        ])
        await desk.open()
        #expect(desk.text == "Hey Sam, miss you!")
        #expect(desk.leftWords == "2 changes left")
        #expect(desk.status == .changed("Changed it", actionId: warmer))
        await desk.undo()
        #expect(transport.count == 2)
        #expect(try transport.body(1)["actionId"] as? String == warmer)
    }

    // Break: another friend's saved draft shown for this one ("for another friend, or none, the app asks a first
    // draft").
    @Test func anotherFriendsSavedDraftAsksAFirstDraft() async throws {
        let (desk, transport) = desk([
            (.ok, #"{"text":"Hey Priya!","friendId":"f2","draftsLeft":3,"undo":null}"#),
            Self.drafted("Hey Sam!", left: 2),
        ])
        await desk.open()
        #expect(desk.text == "Hey Sam!")
        #expect(desk.leftWords == "2 changes left")
        #expect(try transport.body(1)["change"] == nil)
    }

    // Break: a saved draft that couldn't be read replaced by a new first draft, which uses one of the 4 and loses the
    // saved words and Undo ("no new first draft, so none is used up").
    @Test func aDraftThatCantBeReadAsksNoFirstDraft() async {
        let (desk, transport) = desk([])
        await desk.open()
        #expect(transport.posts == 0)
        #expect(desk.text.isEmpty)
        #expect(desk.problem == "Couldn't get your draft. Close this and open it again, or write your own.")
        #expect(!desk.isWriting)
    }

    // Break: Undo on its way leaving the chips live, so a change sent meanwhile is overwritten by Undo's answer.
    @Test func whileUndoIsOnItsWayNothingElseIsAsked() async {
        let (desk, transport) = desk([
            Self.drafted("Hey Sam!", left: 3), Self.drafted("Hey Sam, miss you!", left: 2),
            Self.drafted("Hey Sam!", left: 3),
        ])
        await desk.start()
        await desk.change(.warmer)
        transport.hold()
        let undo = Task { await desk.undo() }
        while !transport.isHeld { await Task.yield() }
        await desk.change(.shorter)
        #expect(transport.count == 3)
        transport.letGo()
        await undo.value
        #expect(desk.text == "Hey Sam!")
        #expect(desk.status == .idle)
    }

    // Break: a text over the API's 500 characters sent anyway, so every try answers "Couldn't change it · Try again".
    @Test func aTextTooLongToChangeSaysHowToFixIt() async {
        let (desk, transport) = desk([Self.drafted("Hey Sam!", left: 3)])
        await desk.start()
        desk.text = String(repeating: "a", count: 501)
        await desk.change(.warmer)
        #expect(transport.count == 1)
        #expect(
            desk.problem == "Nudge can change a text of up to 500 characters. Shorten it, or keep editing it yourself.")
        #expect(desk.text.count == 501)
    }
}

/// Answers each request with the next scripted answer and keeps the bodies sent. No network.
final class RecordingTransport: ClientTransport, @unchecked Sendable {
    /// Requests come in on other threads than the test's. Without it, `isHeld` read just as a reply began to wait could
    /// free that reply, and the test never ended.
    private let lock = NSLock()
    private var answers: [(HTTPResponse.Status, String)]
    private var sent: [String] = []
    private var holding = false
    private var held: CheckedContinuation<Void, Never>?

    init(_ answers: [(HTTPResponse.Status, String)]) { self.answers = answers }

    /// The next request waits until `letGo()`: a reply still on its way.
    func hold() { lock.withLock { holding = true } }

    var isHeld: Bool { lock.withLock { held != nil } }

    func letGo() {
        let waiting = lock.withLock {
            holding = false
            defer { held = nil }
            return held
        }
        waiting?.resume()
    }

    private var bodies: [String] { lock.withLock { sent } }
    var count: Int { bodies.count }
    /// Requests sent with a body (a draft, a change, an Undo), not reads.
    var posts: Int { bodies.filter { !$0.isEmpty }.count }

    /// The JSON body of the request at `index`.
    func body(_ index: Int) throws -> [String: Any] {
        let data = Data(bodies[index].utf8)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let text = if let body { try await String(collecting: body, upTo: 10_000) } else { "" }
        lock.withLock { sent.append(text) }
        await withCheckedContinuation { (wake: CheckedContinuation<Void, Never>) in
            // Only one reply waits; any request after it is answered at once, so a test can't hang.
            let waits = lock.withLock {
                guard holding, held == nil else { return false }
                held = wake
                return true
            }
            if !waits { wake.resume() }
        }
        let (status, json) = lock.withLock { answers.isEmpty ? (.internalServerError, "") : answers.removeFirst() }
        var response = HTTPResponse(status: status)
        response.headerFields[.contentType] = "application/json"
        return (response, HTTPBody(json))
    }
}
