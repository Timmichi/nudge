import Foundation
import Testing

@testable import Nudge
@testable import NudgeUI

/// Spec 019, screen 2: Nudge talks, and you can play with it.
@MainActor struct StoryTalkTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    /// Break: a tap repeats the same move, or a second quick tap cuts the first one short.
    @Test func eachTapBringsTheNextMove() {
        let play = StoryPlay()
        play.hasMet = true
        play.tapNudge(isAboard: false, at: start)
        #expect(play.trick == .joy)
        #expect(play.saying == .init(words: "That tickles!", isAlien: false))
        play.tapNudge(isAboard: false, at: start.addingTimeInterval(1))
        #expect(play.trick == .joy)
        play.tapNudge(isAboard: false, at: start.addingTimeInterval(2))
        #expect(play.trick == .spark)
    }

    /// Break: Nudge hops through the UFO's glass.
    @Test func aboardItOnlyDances() {
        let play = StoryPlay()
        for tap in 0..<3 {
            play.tapNudge(isAboard: true, at: start.addingTimeInterval(Double(tap) * 5))
            #expect(play.trick == .dance)
        }
    }

    /// Break: Nudge has hopped out and says "That tickles!" while its card still shows its own letters.
    @Test func itSpeaksEnglishOnlyOnceYouHaveSaidHi() {
        let play = StoryPlay()
        play.tapNudge(isAboard: false, at: start)
        #expect(play.saying?.isAlien == true)
        play.hasMet = true
        play.tapNudge(isAboard: false, at: start.addingTimeInterval(2))
        #expect(play.saying?.isAlien == false)
    }

    /// Break: tapping a dozing Nudge does nothing.
    @Test func aTapWakesIt() {
        let play = StoryPlay()
        play.start(.doze, at: start)
        play.tapNudge(isAboard: false, at: start.addingTimeInterval(0.5))
        #expect(play.trick == .joy)
        #expect(play.saying?.words == "I was listening!")
    }
}
