import Foundation
import Testing

@testable import Nudge

/// The phone's copy of the server's crisis word list, on the sentences the server's own test reads.
struct CrisisWordsTests {
    private struct Said: Decodable {
        let crisis: [String]
        let hidden: [String]
        let everyday: [String]
    }

    // Break: the phone's list and the server's drift apart, so words the server would stop get a cheerful answer in the
    // setup, or "dying to see the new Dune movie" shows the crisis screen.
    @Test func answersAsTheServerDoes() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "CrisisWords.json")
        let said = try JSONDecoder().decode(Said.self, from: Data(contentsOf: url))
        #expect(!said.crisis.isEmpty && !said.hidden.isEmpty && !said.everyday.isEmpty)
        for text in said.crisis + said.hidden { #expect(CrisisWords.match(text), "\(text)") }
        for text in said.everyday { #expect(!CrisisWords.match(text), "\(text)") }
    }
}
