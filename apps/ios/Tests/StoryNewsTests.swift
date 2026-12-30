import Foundation
import Testing

@testable import Nudge

/// Spec 019, screens 5 and 6: the texts made from what a friend has coming up, and when Nudge reminds you.
struct StoryNewsTests {
    private let zone = TimeZone(identifier: "America/Los_Angeles")!
    private func at(_ time: String) throws -> Date { try Date("\(time)-08:00", strategy: .iso8601) }

    /// Break: the text says "Good luck nil!" or names a day you never gave.
    @Test func aTextNamesTheDayOnlyWhenYouGaveOne() {
        #expect(
            StoryNews.interview.texts(to: "Leo", when: "Thursday")[0]
                == "Good luck Thursday! What time's the interview?")
        #expect(StoryNews.interview.texts(to: "Leo", when: nil)[0] == "Good luck with the interview! When is it?")
        #expect(
            StoryNews.other.texts(to: "Leo", when: "Friday")[0]
                == "Hey Leo, big day on Friday! How are you feeling?")
    }

    /// Break: the night button shows at the wrong hour, so it offers "Text Leo" at 3 AM or hides it at 8.
    @Test(arguments: [(21, false), (22, true), (0, true), (7, true), (8, false)])
    func nightIsFromTenToEight(hour: Int, isNight: Bool) {
        #expect(StoryTime.isNight(hour: hour) == isNight)
    }

    /// Break: after midnight "tomorrow at 10" would skip a whole day.
    @Test func theNextMorningIsTodaysAfterMidnight() throws {
        let late = try at("2026-12-29T23:30:00")
        let early = try at("2026-12-30T00:30:00")
        for (now, words) in [(late, "tomorrow at 10"), (early, "this morning at 10")] {
            let today = StoryTime.today(now, in: zone)
            let morning = StoryReminder.morning(today: today, hour: StoryTime.hour(now, in: zone))
            #expect(morning == .init(day: "2026-12-30", hour: 10))
            #expect(morning.words(today: today) == words)
        }
    }
}
