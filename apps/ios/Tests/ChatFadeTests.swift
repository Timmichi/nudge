import SwiftUI
import Testing

@testable import Nudge

/// The chat's soft edges (spec 010, "Soft glass at the edges"; Tim, 2026-12-23: "bottom has a hard cutoff that looks
/// outdated when it should be fading away the chat").
struct ChatFadeTests {
    /// Over one line of text (17 points tall) at most two thirds of the fade: more, and the line is whole at its top and
    /// gone at its foot, which looks cut. Break: the fade as short as it was, 24 points.
    @Test(arguments: [ChatFade.top, ChatFade.bottom]) func aLineDimsAsAWhole(_ fade: ChatFade) {
        let line: CGFloat = 17
        for foot in stride(from: -line, through: fade.height, by: 1) {
            #expect(fade.shows(foot + line) - fade.shows(foot) < 2.0 / 3)
        }
    }
}
