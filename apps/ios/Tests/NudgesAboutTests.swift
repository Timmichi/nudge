import Foundation
import Testing

@testable import Nudge

/// A friend's rhythm and nudge settings on their page (specs/003-friends, "A friend's page"): the board's sentences,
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

    // docs/copy.md, "Names in sentences" (Tim, 2026-12-20): a friend saved as "Ingrid ❤️" is "Ingrid" in the page's
    // sentences. Break: the heart left in, or the possessive written "Ingrid ❤️'s".
    @Test func theSentencesUseThePlainName() {
        let ingrid = FriendItem(
            id: "f2", name: "Ingrid ❤️", firstName: "Ingrid ❤️", middleName: nil, lastName: nil, contactId: nil,
            rhythmDays: 14, rhythmDueOn: "2026-12-22", nextRhythm: nil, birthday: .init(month: 3, day: 4, year: nil),
            pips: 3, onBreak: nil, status: "Rhythm due Dec 22")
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
