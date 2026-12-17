import Foundation
import HTTPTypes
import Testing

@testable import Nudge

/// Talking to Nudge (spec 010, "Speaking"; task I4), with a fake microphone and a fake server for tidying. Nothing
/// calls an AI.
@MainActor struct SpeakingTests {
    final class FakeListener: Listening {
        var words = ""
        var problem: ListeningProblem?
        private(set) var finished = false
        private(set) var cancelled = false

        func start(level: @escaping @MainActor (CGFloat) -> Void) async throws {
            if let problem { throw problem }
            level(0.5)
        }
        func finish() async -> String {
            finished = true
            return words
        }
        func cancel() async { cancelled = true }
    }

    /// The box the words go into, and the lines said beside it.
    final class FakeBox {
        var text = ""
        var said: [String] = []
        var box: Speaking.Box { .init(get: { self.text }, set: { self.text = $0 }, say: { self.said.append($0) }) }
    }

    private let config = appConfig(apiBaseURL: "https://api.example.com")
    private let listener = FakeListener()
    private let clock = ManualClock()
    private let place = FakeBox()

    private func speaking(_ answers: [FakeServer.Answer]) -> (Speaking, FakeServer) {
        let server = FakeServer(answers)
        let speaking = Speaking(
            api: APIClient.make(config: config, transport: server, accessToken: { realToken }), listener: listener,
            clock: clock)
        return (speaking, server)
    }

    nonisolated static func tidy(_ text: String, tidied: Bool = true) -> FakeServer.Answer {
        .json(.ok, #"{"text":"\#(text)","tidied":\#(tidied)}"#)
    }

    /// After ✓ your raw words show at once, and the tidied ones replace them when they come (spec 010, "Speaking").
    /// Break: the box staying empty until tidying answers, or the tidied words never replacing the raw ones.
    @Test func rawWordsShowAtOnceThenTheTidiedOnes() async {
        let held = FakeServer.Held(Self.tidy("Dinner with Noah on Wednesday."))
        let (speaking, _) = speaking([.held(held)])
        listener.words = "um dinner with noah tuesday no wednesday"
        await speaking.start(into: place.box)
        let finishing = Task { await speaking.finish() }
        await held.sent()

        #expect(place.text == "um dinner with noah tuesday no wednesday")
        held.release()
        await finishing.value
        #expect(place.text == "Dinner with Noah on Wednesday.")
    }

    /// Words you typed or changed while tidying win. Break: tidied words writing over your edit.
    @Test func anEditWhileTidyingIsKept() async {
        let held = FakeServer.Held(Self.tidy("Dinner with Noah."))
        let (speaking, _) = speaking([.held(held)])
        listener.words = "dinner with noah"
        await speaking.start(into: place.box)
        let finishing = Task { await speaking.finish() }
        await held.sent()
        place.text = "Dinner with Noah and Sam"
        held.release()
        await finishing.value

        #expect(place.text == "Dinner with Noah and Sam")
    }

    /// Spoken words go after what's already typed, and only the spoken part is sent to be tidied. Break: the typed
    /// words replaced, or sent to the AI.
    @Test func spokenWordsGoAfterWhatYouTyped() async throws {
        let (speaking, server) = speaking([Self.tidy("Friday at 7.")])
        place.text = "Dinner with Noah"
        listener.words = "friday at 7"
        await speaking.start(into: place.box)
        await speaking.finish()

        #expect(place.text == "Dinner with Noah Friday at 7.")
        let sent = try #require(server.bodies.first?.data(using: .utf8))
        #expect(try JSONSerialization.jsonObject(with: sent) as? [String: String] == ["text": "friday at 7"])
    }

    /// Not tidied (before Allow, over the limit, or offline): your words stay as heard, marked so (spec 010,
    /// "Speaking"). Break: the words lost, or nothing saying they weren't tidied.
    @Test(arguments: [SpeakingTests.tidy("hi noah", tidied: false), .offline])
    func notTidiedKeepsYourWordsAndSaysSo(_ answer: FakeServer.Answer) async {
        let (speaking, _) = speaking([answer])
        listener.words = "hi noah"
        await speaking.start(into: place.box)
        await speaking.finish()

        #expect(place.text == "hi noah")
        #expect(place.said == [SpeakingWords.notTidied])
    }

    /// It stops by itself at 2:00, never earlier (spec 010, decision 9), and your words go in as after ✓. Break:
    /// listening past 2:00, or stopping before it.
    @Test func itStopsByItselfAt2Minutes() async {
        let (speaking, _) = speaking([Self.tidy("All of it.")])
        listener.words = "all of it"
        await speaking.start(into: place.box)
        for _ in 0..<119 {
            await clock.waitForSleepers()
            clock.advance(by: .seconds(1))
        }
        await clock.waitForSleepers()
        #expect(speaking.listening)
        #expect(speaking.elapsed == .seconds(119))

        clock.advance(by: .seconds(1))
        for _ in 0..<5000 where place.text != "All of it." { try? await Task.sleep(for: .milliseconds(1)) }
        #expect(!speaking.listening)
        #expect(listener.finished)
        #expect(place.text == "All of it.")
    }

    /// ✕ throws it away: nothing in the box and nothing sent. Break: the words going in anyway, or sent to be tidied.
    @Test func throwingItAwayPutsNothingInTheBox() async {
        let (speaking, server) = speaking([])
        listener.words = "never mind"
        await speaking.start(into: place.box)
        await speaking.cancel()

        #expect(listener.cancelled)
        #expect(!speaking.listening)
        #expect(place.text.isEmpty)
        #expect(server.requests.isEmpty)
    }

    /// No microphone: the box says what to do, and the listening bar never shows. Break: a silent tap, or the bar
    /// showing with nothing to hear.
    @Test func noMicrophoneSaysWhatToDo() async {
        let (speaking, _) = speaking([])
        listener.problem = .noMicrophone
        await speaking.start(into: place.box)

        #expect(!speaking.listening)
        #expect(place.said == [ListeningProblem.noMicrophone.words])
    }

    /// ✓ with nothing heard: a line says so, and nothing is sent. Break: an empty tidy call, or a silent ✓.
    @Test func nothingHeardSaysSo() async {
        let (speaking, server) = speaking([])
        await speaking.start(into: place.box)
        await speaking.finish()

        #expect(place.said == [SpeakingWords.nothingHeard])
        #expect(server.requests.isEmpty)
    }
}
