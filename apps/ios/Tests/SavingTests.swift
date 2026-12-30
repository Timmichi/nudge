import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import Nudge

/// The one save helper (spec F3, "An action that can't be saved"; specs/005-promises step 13): a save that gets no
/// answer is tried twice more, quietly; an answer is never tried again.
struct SavingTests {
    /// Answers each try with the next of `answers`, from a single task.
    private final class Tries: @unchecked Sendable {
        private let lock = NSLock()
        private var answers: [Saving.Answer<Int>]
        init(_ answers: [Saving.Answer<Int>]) { self.answers = answers }
        func next() -> Saving.Answer<Int> {
            lock.withLock { answers.isEmpty ? .failed(neverLeft: false) : answers.removeFirst() }
        }
    }

    private func send(_ answers: [Saving.Answer<Int>]) async -> Saving.Answer<Int> {
        let tries = Tries(answers)
        return await Saving.send("Test", pause: .zero, clock: ContinuousClock()) { tries.next() }
    }

    // Two misses then an answer: saved. Break: giving up after the first miss.
    @Test func aSaveIsTriedTwiceMore() async {
        guard case .saved(let value) = await send([.failed(neverLeft: true), .failed(neverLeft: true), .saved(7)])
        else {
            Issue.record("expected it saved on the third try")
            return
        }
        #expect(value == 7)
    }

    // Only when no try found a way out can the server not have it. Break: the last try's word taken for all of them, so
    // an Undo skips a server that has the change.
    @Test(arguments: [([true, true, true], true), ([false, true, true], false), ([true, true, false], false)])
    func neverLeftOnlyWhenNoTryDid(tries: [Bool], neverLeft: Bool) async {
        guard case .failed(let answer) = await send(tries.map { .failed(neverLeft: $0) }) else {
            Issue.record("expected it to give up")
            return
        }
        #expect(answer == neverLeft)
    }

    // Three misses: it can't be saved. Break: retrying forever, so the screen is never put back.
    @Test func threeMissesCantBeSaved() async {
        guard
            case .failed = await send([
                .failed(neverLeft: true), .failed(neverLeft: true), .failed(neverLeft: true), .saved(7),
            ])
        else {
            Issue.record("expected it to give up after three tries")
            return
        }
    }

    // The server's no is its answer. Break: retrying a refusal, which would only be refused again.
    @Test func aRefusalIsNotTriedAgain() async {
        guard case .refused(let reason) = await send([.refused("not_open"), .saved(7)]) else {
            Issue.record("expected the refusal")
            return
        }
        #expect(reason == "not_open")
    }

    // Which answers are worth another try: no answer, a server error, a timeout or "too many"; not a 404, and not an
    // answer that came but couldn't be read (it may well have saved). Break: rolling back a save the server kept.
    @Test func whatIsWorthAnotherTry() {
        func failed(_ answer: Saving.Answer<Int>) -> Bool {
            if case .failed = answer { true } else { false }
        }
        #expect(failed(Saving.undocumented(503)))
        #expect(failed(Saving.undocumented(408)))
        #expect(failed(Saving.undocumented(429)))
        #expect(!failed(Saving.undocumented(404)))
        #expect(
            failed(
                Saving.thrown(
                    ClientError(
                        operationID: "x", operationInput: "", causeDescription: "", underlyingError: URLError(.timedOut)
                    ))))
        #expect(
            !failed(
                Saving.thrown(
                    ClientError(
                        operationID: "x", operationInput: "", causeDescription: "",
                        underlyingError: DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: ""))))))
        // An answer in a type the client doesn't read (not JSON): it came, so it's final too.
        #expect(
            !failed(
                Saving.thrown(
                    ClientError(
                        operationID: "x", operationInput: "", response: HTTPResponse(status: .ok), causeDescription: "",
                        underlyingError: CocoaError(.coderReadCorrupt)))))
    }
}
