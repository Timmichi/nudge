import Contacts
import Foundation
import NudgeUI
import Testing

@testable import Nudge

/// Show up now's words (specs/007-hold-drop, "What you can do" 2, and the final frames `Show up · …`).
struct ShowUpTests {
    private static func showUp(
        _ kind: CountsAs, names: [String] = ["Noah"], time: String? = nil, place: String? = nil, promise: Bool = true
    ) -> ShowUp {
        let friends = names.enumerated().map {
            TodayBoard.Friend(id: "f\($0.offset)", shortName: $0.element, contactId: nil)
        }
        let card = PromiseItem(
            id: "b", text: "Bring soup", details: "", countsAs: kind, day: "2026-12-15", time: time, place: place,
            keptYourWord: true, state: "open",
            friends: friends.map { .init(id: $0.id, shortName: $0.shortName, contactId: nil, state: "open") })
        let item = TodayBoard.Item(
            id: "b", kind: promise ? .promise : .justInTime, label: "Promise", title: "Bring soup", line: nil,
            stars: 20, countsAs: kind, friends: friends, promise: promise ? card : nil)
        return ShowUp(item: item, answering: card)
    }

    /// Breaks if a sheet's heading stops naming what to do as its frame does ("Call Noah", "Take a moment for Noah").
    @Test func theHeadingSaysWhatToDo() {
        #expect(Self.showUp(.call).title == "Call Noah")
        #expect(Self.showUp(.thinkOfThem).title == "Take a moment for Noah")
        #expect(Self.showUp(.meetUp, names: ["Sam", "Priya"]).title == "Meet up with Sam & Priya")
        #expect(Self.showUp(.call).eyebrow == "Show up now · Noah")
    }

    /// Breaks if the finishing button guesses "he" or "she" (the app doesn't know), as the Give frame's "He has it" would.
    @Test func giveNamesTheFriend() {
        #expect(Self.showUp(.give).doneWords == "Noah has it")
        #expect(Self.showUp(.give, names: ["Sam", "Priya"]).doneWords == "They have it")
        for kind in CountsAs.allCases {
            let words = Self.showUp(kind).doneWords.split(separator: " ")
            #expect(!words.contains("He") && !words.contains("She"))
        }
    }

    /// Breaks if a promise's time and place drop off its line (frame `Show up · Meet up`: "Meet up · ★ 40 · Sat 12:30 ·
    /// Café Luna"), or a nudge's "Not yet" line talks about a promise it isn't.
    @Test func theLineAndNotYet() {
        #expect(Self.showUp(.meetUp, time: "12:30", place: "Café Luna").line == "Meet up · ★ 20 · 12:30 PM · Café Luna")
        #expect(Self.showUp(.call).line == "Call · ★ 20")
        #expect(Self.showUp(.help).notYet == "Not yet? Leave it and the promise stays")
        #expect(Self.showUp(.help, promise: false).notYet == "Not yet? Leave it and it stays on Today")
    }

    /// Breaks if a number as Contacts writes it ("(555) 123-4567", "+44 20 7946 0958") makes a broken `tel:` link, so
    /// Call opens nothing, or an extension is run on to the number, so it calls someone else.
    @Test func aCallLinkKeepsOnlyTheNumber() {
        #expect(ContactNumbers.callLink("(555) 123-4567")?.absoluteString == "tel:5551234567")
        #expect(ContactNumbers.callLink(" +44 20 7946 0958")?.absoluteString == "tel:+442079460958")
        #expect(ContactNumbers.callLink("call me") == nil)
        // From /code-review: an extension ran on to the number and rang someone else.
        #expect(ContactNumbers.callLink("+1 (555) 123-4567 x89")?.absoluteString == "tel:+15551234567")
        #expect(ContactNumbers.callLink("555 123 4567,89")?.absoluteString == "tel:5551234567")
        #expect(ContactNumbers.callLink("*86")?.absoluteString == "tel:*86")
        #expect(ContactNumbers.callLink("555 123 4567 ext. 22")?.absoluteString == "tel:5551234567")
        // From CodeRabbit: a vanity number rang 1800, cut at its first letter. Keypad: F3 L5 O6 W9 E3 R7 S7.
        #expect(ContactNumbers.callLink("1-800-FLOWERS")?.absoluteString == "tel:18003569377")
    }

    /// Breaks if a word or pause after a number ("555 123 4567 work", "555-1234p89") is dialled as keypad digits, so
    /// Call rings a longer, wrong number; vanity numbers, whose letters stand for part of the number, still dial.
    @Test func wordsAfterANumberAreNotDialled() {
        #expect(ContactNumbers.callLink("555 123 4567 work")?.absoluteString == "tel:5551234567")
        #expect(ContactNumbers.callLink("+44 20 7946 0958 home")?.absoluteString == "tel:+442079460958")
        #expect(ContactNumbers.callLink("555-1234p89")?.absoluteString == "tel:5551234")
        #expect(ContactNumbers.callLink("555-1234 work")?.absoluteString == "tel:5551234")
        #expect(ContactNumbers.callLink("555 123 4567 Work")?.absoluteString == "tel:5551234567")
        // From /code-review: letters after 7 digits are still part of the number. Keypad: H4 E3 L5 P7.
        #expect(ContactNumbers.callLink("1-800-555-HELP")?.absoluteString == "tel:18005554357")
        #expect(ContactNumbers.callLink("1-800-Flowers")?.absoluteString == "tel:18003569377")
        // From /code-review: a word after a space is a label once there's a number before it, and part of the number
        // before that. Keypad: G4 O6 T8, J5 U8 N6 K5.
        #expect(ContactNumbers.callLink("555-1234 Home")?.absoluteString == "tel:5551234")
        #expect(ContactNumbers.callLink("1 800 FLOWERS")?.absoluteString == "tel:18003569377")
        // A lowercase word after a space can't be told from a label ("611 support"): no link, never a wrong number.
        #expect(ContactNumbers.callLink("1 800 flowers") == nil)
        #expect(ContactNumbers.callLink("(800) GOT-JUNK")?.absoluteString == "tel:8004685865")
        // From /code-review: a doubled pause ends the number too.
        #expect(ContactNumbers.callLink("555-1234pp89")?.absoluteString == "tel:5551234")
        #expect(ContactNumbers.callLink("555-1234wp89")?.absoluteString == "tel:5551234")
        // From /code-review: a word with a letter no key has adds none of its letters, and leaves no cut-off number.
        #expect(ContactNumbers.callLink("555-1234-Café")?.absoluteString == "tel:5551234")
        #expect(ContactNumbers.callLink("1 800 Café") == nil)
        // From /code-review: a word before the number is a label, in any script, and a pause before 7 digits leaves
        // no link rather than a short code.
        #expect(ContactNumbers.callLink("携帯 090-1234-5678")?.absoluteString == "tel:09012345678")
        #expect(ContactNumbers.callLink("моб. 916 123-45-67")?.absoluteString == "tel:9161234567")
        #expect(ContactNumbers.callLink("W 555-1234")?.absoluteString == "tel:5551234")
        #expect(ContactNumbers.callLink("555p1234") == nil)
        // From /code-review: a label after a short code, or joined to a whole number, is never dialled; a + after a
        // label still counts.
        #expect(ContactNumbers.callLink("611 Support") == nil)
        #expect(ContactNumbers.callLink("*86 voicemail") == nil)
        #expect(ContactNumbers.callLink("555-1234-Home")?.absoluteString == "tel:5551234")
        #expect(ContactNumbers.callLink("555.1234.cell")?.absoluteString == "tel:5551234")
        #expect(ContactNumbers.callLink("555-1234 HOME")?.absoluteString == "tel:5551234")
        #expect(ContactNumbers.callLink("Mobile +44 20 7946 0958")?.absoluteString == "tel:+442079460958")
        // GO, then FEDEX: each word stands for digits (keypad: G4 O6, F3 E3 D3 E3 X9).
        #expect(ContactNumbers.callLink("1-800-GO-FEDEX")?.absoluteString == "tel:18004633339")
    }

    /// Breaks if the invisible direction marks Contacts can put around a number (U+202A … U+202C, U+200E) hide its
    /// leading +, so an international number is dialled as a local one.
    @Test func directionMarksKeepTheLeadingPlus() {
        #expect(ContactNumbers.callLink("\u{202A}+44 20 7946 0958\u{202C}")?.absoluteString == "tel:+442079460958")
        #expect(ContactNumbers.callLink("\u{200E}+1 (555) 123-4567")?.absoluteString == "tel:+15551234567")
    }

    /// Breaks if any failure reading a contact is taken for a deleted contact, so Show up now asks to pick the contact
    /// again when reading it once more would do.
    @Test func aReadErrorIsNotADeletedContact() {
        let deleted = NSError(domain: CNErrorDomain, code: CNError.Code.recordDoesNotExist.rawValue)
        let failed = NSError(domain: CNErrorDomain, code: CNError.Code.communicationError.rawValue)
        // From /code-review: an id saved on another phone or before a reinstall isn't on this one either.
        let otherPhone = NSError(domain: CNErrorDomain, code: CNError.Code.recordIdentifierInvalid.rawValue)
        let denied = NSError(domain: CNErrorDomain, code: CNError.Code.authorizationDenied.rawValue)
        #expect(ContactNumbers.lookup(after: otherPhone, fullAccess: true) == .gone)
        #expect(ContactNumbers.lookup(after: denied, fullAccess: true) == .notAllowed)
        #expect(ContactNumbers.lookup(after: deleted, fullAccess: true) == .gone)
        #expect(ContactNumbers.lookup(after: deleted, fullAccess: false) == .notAllowed)
        #expect(ContactNumbers.lookup(after: failed, fullAccess: true) == .failed)
        // From /code-review: with limited access an unknown error still sends you to Settings, as before.
        #expect(ContactNumbers.lookup(after: failed, fullAccess: false) == .notAllowed)
    }

    /// Breaks if FaceTime (Tim, 2026-12-15) cleans a number differently from Call, so it rings someone else, or offers a
    /// FaceTime to a code like *86, which only the Phone app can dial.
    @Test func aFaceTimeLinkKeepsTheSameNumberAsCall() {
        #expect(ContactNumbers.callLink("(555) 123-4567", .faceTime)?.absoluteString == "facetime:5551234567")
        #expect(ContactNumbers.callLink(" +44 20 7946 0958", .faceTime)?.absoluteString == "facetime:+442079460958")
        #expect(ContactNumbers.callLink("+1 (555) 123-4567 x89", .faceTime)?.absoluteString == "facetime:+15551234567")
        #expect(ContactNumbers.callLink("1-800-FLOWERS", .faceTime)?.absoluteString == "facetime:18003569377")
        #expect(ContactNumbers.callLink("*86", .faceTime) == nil)
        #expect(ContactNumbers.callLink("555 123 4567#", .faceTime) == nil)
        #expect(ContactNumbers.callLink("call me", .faceTime) == nil)
    }

    /// Breaks if Directions shows on a kind with no place to go (spec F6: only Help and Meet up, only with a place), or
    /// a place with spaces and accents breaks the Maps link.
    @Test func directionsOnlyWithAPlace() {
        #expect(Self.showUp(.meetUp, place: "Café Luna").place == "Café Luna")
        #expect(Self.showUp(.help, place: "").place == nil)
        #expect(Self.showUp(.give, place: "Café Luna").place == nil)
        let link = ContactNumbers.directionsLink(to: "Café Luna")
        #expect(link?.host == "maps.apple.com")
        #expect(link?.query == "daddr=Caf%C3%A9%20Luna")
    }

    /// Breaks if calling Sam on a promise with Sam and Priya finishes Priya's part too (from CodeRabbit): the server
    /// keeps every open friend when no ids are sent, so Priya would get a catch-up that never happened.
    @Test func aCallFinishesOnlyWhoWasCalled() {
        let both = Self.showUp(.call, names: ["Sam", "Priya"])
        #expect(both.doneFor(both.item.friends[0]) == ["f0"])
        let one = Self.showUp(.call)
        #expect(one.doneFor(one.item.friends[0]) == nil)
    }
}
