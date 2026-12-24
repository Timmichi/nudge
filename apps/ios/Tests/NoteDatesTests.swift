import Testing

@testable import Nudge

/// The day that shows by itself while you type (spec 015, "One running list"): the server's rule on the phone, with the
/// server's own cases (apps/api/test/line-dates.test.ts), so the two agree. Dec 20 2026 is a Sunday.
struct NoteDatesTests {
    /// Each date found as "2027-01-03", "2027-01-03 to 2027-01-10 days", with "?" on a guess.
    private func found(_ line: String, on day: String = "2026-12-20") -> [String] {
        NoteDates.found(in: line, writtenOn: day).map { date in
            [date.on, date.until.map { "to \($0) \(date.span)" }, date.sure ? nil : "?"].compactMap { $0 }
                .joined(separator: " ")
        }
    }

    // Break: a date missed inside a sentence, a span read as its first day, or one found in the pasta line.
    @Test(
        arguments: [
            ("Priya got the Figma job, starts Jan 4", ["2027-01-04"]),
            ("Her sister Lena visits at Christmas", ["2026-12-25"]),
            ("I'm away Jan 3 to 10", ["2027-01-03 to 2027-01-10 days"]),
            ("Noah has knee surgery Tuesday", ["2026-12-22"]),
            ("See you tomorrow night", ["2026-12-21"]),
            ("Back on the 3rd", ["2027-01-03"]),
            ("Here from 28 to 3 Jan", ["2026-12-28 to 2027-01-03 days"]),
            ("Dinner on sat", ["2026-12-26"]),
            ("away the 3rd of January 2027 to the 10th", ["2027-01-03 to 2027-01-10 days"]),
            ("Party is Friday Dec 25", ["2026-12-25"]),
            ("Saw her last Friday", ["2026-12-18"]),
        ] as [(String, [String])])
    func aDateInTheWordsIsFound(line: String, dates: [String]) { #expect(found(line) == dates) }

    // Break: vague words shown as a sure day, or a Sunday's next week read a week late.
    @Test(
        arguments: [
            ("moving next week", ["2026-12-21 to 2026-12-27 week ?"]),
            ("free this weekend", ["2026-12-19 to 2026-12-20 days ?"]),
            ("she's away in 3 weeks", ["2027-01-04 to 2027-01-10 week ?"]),
            ("wants to visit in March", ["2027-03-01 to 2027-03-31 month ?"]),
        ] as [(String, [String])])
    func vagueWordsAreAGuess(line: String, dates: [String]) { #expect(found(line) == dates) }

    // Break: "may", June the friend, "I sat down" or "the 3rd time" shown as a day.
    @Test(arguments: [
        "This may take a while", "June said hi", "I sat down with Sam", "I called for the 3rd time", "on the 2nd floor",
        "a weekend away", "this sun is brutal", "Lunch today", "Feb 30 is no day",
        "Also need to try that lemon pasta recipe", "She's been vegetarian since last year",
    ])
    func everydayWordsStayWords(line: String) { #expect(found(line).isEmpty) }

    // Break: only the first date shown, or a third.
    @Test func aLineShowsUpToTwoDatesInOrder() {
        #expect(found("Friday, Saturday and Sunday") == ["2026-12-25", "2026-12-26"])
    }

    // Break: "next week" read against today instead of the day the line was written.
    @Test func daysAreReadFromTheDayTheLineWasWritten() {
        #expect(found("interview next week", on: "2026-12-01") == ["2026-12-07 to 2026-12-13 week ?"])
    }
}
