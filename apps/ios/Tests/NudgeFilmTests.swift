import AVFoundation
import SwiftUI
import Testing

@testable import NudgeUI

struct NudgeFilmTests {
    /// Break: a film renamed or left out, so Nudge is missing, or exported without its see-through background, so Nudge
    /// stands in a box.
    @Test(arguments: NudgeFilm.Move.allCases)
    func everyFilmIsThereAndSeeThrough(_ move: NudgeFilm.Move) async throws {
        let film = AVURLAsset(url: try #require(move.film))
        #expect(try await !film.loadTracks(withMediaCharacteristic: .containsAlphaChannel).isEmpty)
        #expect(try await film.loadTracks(withMediaType: .audio).isEmpty)
    }
}

extension NudgeUISnapshotTests {
    /// With Reduce Motion Nudge is a picture. Break: it goes missing, stretched, or off the line its feet stand on.
    @Test func nudgeStill() async throws {
        try await assertSnapshot(NudgeFilmStates(), named: "nudge-still", .light)
    }
}
