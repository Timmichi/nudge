import Foundation
import Testing

@testable import Nudge

/// "Nudges about Noah" on a friend's page (specs/006-nudges "Screens" 2, decided 2026-12-12): the board's sentences,
/// with the server's due day, and the two settings sent as PATCH /v1/friends/:id.
@MainActor struct NudgesAboutTests {
    private func noah(
        rhythm: Int? = 14, dueOn: String? = "2026-12-21", next: Int? = nil, birthday: FriendItem.Birthday? = nil
    ) -> FriendItem {
        FriendItem(
            id: "f1", name: "Noah", firstName: "Noah", middleName: nil, lastName: nil, contactId: nil,
            rhythmDays: rhythm, rhythmDueOn: dueOn, nextRhythm: next, birthday: birthday, pips: 3, onBreak: nil,
            status: "Rhythm due Dec 21")
    }

    // Board "Leo's page" (Tim, 2026-12-26), which replaced "The longest you want to go without…". Break: the due day
    // missing or in the API's form, "is due" for a day that passed, or a waiting rhythm not said.
    @Test func theRhythmRowSaysWhenTheyreDue() {
        #expect(NudgesAbout.rhythmTitle(noah()) == "Rhythm · Every 2 weeks")
        let line = { NudgesAbout.rhythmLine($0, today: $1) }
        #expect(
            line(noah(), "2026-12-22") == "Noah was due Mon, Dec 21. Anything you do for Noah starts a new 2 weeks.")
        #expect(line(noah(), "2026-12-21").hasPrefix("Noah is due today."))
        #expect(line(noah(), "2026-12-20").hasPrefix("Noah is due Mon, Dec 21."))
        #expect(
            line(noah(rhythm: 7, next: 30), "2026-12-20")
                == "Noah is due Mon, Dec 21. Monthly after your next catch-up."
        )
        // On a break nothing is due: no date.
        #expect(!line(noah(dueOn: nil), "2026-12-20").contains("due"))
        #expect(NudgesAbout.rhythmTitle(noah(rhythm: nil, dueOn: nil)) == "Rhythm · None")
    }

    // Agreed 2026-12-26: a daily friend's next due day is always tomorrow, so the line says only that. Break: "starts a
    // new day", or "again tomorrow" for one who's due today or late.
    @Test func aDailyFriendIsDueAgainTomorrow() {
        let line = { NudgesAbout.rhythmLine(noah(rhythm: 1, next: $1), today: $0) }
        #expect(line("2026-12-20", nil) == "Noah is due again tomorrow.")
        #expect(line("2026-12-21", nil) == "Noah is due today.")
        #expect(line("2026-12-22", nil) == "Noah was due Mon, Dec 21.")
        #expect(line("2026-12-20", 7) == "Noah is due again tomorrow. Weekly after your next catch-up.")
        #expect(NudgesAbout.rhythmLine(noah(rhythm: nil, dueOn: nil), today: nil) == "No due days for Noah.")
    }

    // docs/copy.md, "Names in sentences" (Tim, 2026-12-20): a friend saved as "Ingrid ❤️" is "Ingrid" in the page's
    // sentences. Break: the heart left in ("Ingrid ❤️ is due"), or the possessive written "Ingrid ❤️'s".
    @Test func theSentencesUseThePlainName() {
        let ingrid = FriendItem(
            id: "f2", name: "Ingrid ❤️", firstName: "Ingrid ❤️", middleName: nil, lastName: nil, contactId: nil,
            rhythmDays: 14, rhythmDueOn: "2026-12-22", nextRhythm: nil, birthday: .init(month: 3, day: 4, year: nil),
            pips: 3, onBreak: nil, status: "Rhythm due Dec 22")
        #expect(
            NudgesAbout.rhythmLine(ingrid, today: "2026-12-20")
                == "Ingrid is due Tue, Dec 22. Anything you do for Ingrid starts a new 2 weeks.")
        #expect(NudgesAbout.birthdayLine(ingrid)?.hasPrefix("Ingrid's birthday is Mar 4.") == true)
    }

    // Break: the birthday shown as a number, Feb 29 dropped, or the switch offered for a friend with no birthday.
    @Test func theBirthdayRowNamesTheDay() {
        #expect(
            NudgesAbout.birthdayLine(noah(birthday: .init(month: 3, day: 4, year: nil)))
                == "Noah's birthday is Mar 4. Nudge suggests planning something a week before, and saying happy "
                + "birthday on the day.")
        #expect(
            NudgesAbout.birthdayLine(noah(birthday: .init(month: 2, day: 29, year: 1996)))?.contains("Feb 29") == true)
        #expect(NudgesAbout.birthdayLine(noah()) == nil)
    }

    // Break: the settings not sent, or sent under other names than the API's.
    @Test func sendsNudgesADayAndBirthdayNudges() async throws {
        let transport = StubTransport(json: "{}")
        let store = FriendsStore(
            api: APIClient.make(
                config: appConfig(apiBaseURL: "https://api.example.com"), transport: transport,
                accessToken: { realToken }))
        _ = await store.change("f1", .init(nudgesADay: 2, birthdayNudges: false))
        let body = try #require(transport.bodies.first?.data(using: .utf8))
        let sent = try #require(try JSONSerialization.jsonObject(with: body) as? [String: AnyHashable])
        #expect(sent == ["nudgesADay": 2, "birthdayNudges": false])
    }
}
