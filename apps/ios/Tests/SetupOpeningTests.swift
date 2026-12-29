import Testing

@testable import Nudge

/// The setup's opening (specs/019-first-setup, steps 1 and 2).
struct SetupOpeningTests {
    /// Break: a screen left out, or one with no way on (no button, and no bubble to tap).
    @Test func everyScreenLeadsToTheNext() {
        var seen: [SetupOpening.Beat] = [.hello]
        while let next = seen.last?.next { seen.append(next) }
        #expect(seen == [.hello, .remembers, .yourself])
        #expect(seen.filter { $0.button == nil } == [.remembers])
        #expect(seen.last?.button == "Pick a friend")
    }
}
