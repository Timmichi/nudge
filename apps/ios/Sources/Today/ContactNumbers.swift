import Contacts
import Foundation
import os

/// A friend's phone numbers, read from Contacts on this phone when Show up now calls them, and never sent to the server
/// (specs/007-hold-drop plan, "Call"). Like the photos, they're read fresh each time, so a number added in Contacts
/// shows up by itself.
enum ContactNumbers {
    /// One number as Contacts labels it: "mobile", "home".
    struct Number: Equatable, Identifiable, Sendable {
        let label: String
        let digits: String
        var id: String { "\(label) \(digits)" }
    }

    nonisolated private static let log = Logger(subsystem: "so.trynudge.app", category: "contacts")

    /// What Contacts says about a friend's contact.
    enum Lookup: Equatable, Sendable {
        /// Its numbers, in Contacts' order; empty when it has none.
        case numbers([Number])
        /// Contacts isn't allowed, or (with "only these contacts") this one wasn't shared: Settings changes that.
        case notAllowed
        /// Full access, and it isn't there: deleted from Contacts, so it's picked again.
        case gone
        /// Contacts couldn't be read just now: reading again may work.
        case failed
    }

    /// Reads the contact's numbers. Reads Contacts, so call it off the main actor.
    nonisolated static func lookUp(_ contactId: String) -> Lookup {
        guard ContactAccess.canRead else { return .notAllowed }
        let keys = [CNContactPhoneNumbersKey as CNKeyDescriptor]
        do {
            return .numbers(
                numbers(of: try CNContactStore().unifiedContact(withIdentifier: contactId, keysToFetch: keys)))
        } catch {
            log.error("Reading a contact's numbers failed: \(String(describing: type(of: error)), privacy: .public)")
            return lookup(after: error, fullAccess: CNContactStore.authorizationStatus(for: .contacts) == .authorized)
        }
    }

    /// What a failed read means.
    nonisolated static func lookup(after error: Error, fullAccess: Bool) -> Lookup {
        guard (error as? CNError)?.code == .recordDoesNotExist else { return .failed }
        // With limited access a contact not shared can't be told from one deleted: Settings covers both.
        return fullAccess ? .gone : .notAllowed
    }

    /// A contact's numbers as read: none when they weren't fetched.
    nonisolated static func numbers(of contact: CNContact) -> [Number] {
        guard contact.isKeyAvailable(CNContactPhoneNumbersKey) else { return [] }
        return contact.phoneNumbers.map {
            Number(
                label: $0.label.map { CNLabeledValue<CNPhoneNumber>.localizedString(forLabel: $0) } ?? "phone",
                digits: $0.value.stringValue)
        }
    }

    /// How Call reaches them: the Phone app, or FaceTime (Tim, 2026-12-15).
    enum Way {
        case phone, faceTime
    }

    /// The link that starts a call, `tel:` or `facetime:`: the number's digits, a leading +, and * and #, so spaces and
    /// brackets never break it. An extension or pause ("x89", "ext. 89", ",89") is left off rather than run on to the
    /// number. A word that starts before the number has 7 digits stands for part of it (1-800-FLOWERS), dialled as
    /// its keypad digits; a word after that ("555 123 4567 work", a pause "p89") ends the number. The invisible
    /// direction marks Contacts can put around a number are dropped first, so they never hide its +. FaceTime can't
    /// dial a code with * or # (*86): none.
    static func callLink(_ number: String, _ way: Way = .phone) -> URL? {
        let visible = String(
            String.UnicodeScalarView(number.unicodeScalars.filter { $0.properties.generalCategory != .format }))
        let trimmed = visible.trimmingCharacters(in: .whitespaces)
        let cut = trimmed.range(of: #"(?i)\s*(x|ext\.?|extension)\s*\d|[,;]"#, options: .regularExpression)
        let main = cut.map { trimmed[..<$0.lowerBound] } ?? Substring(trimmed)
        guard main.contains(where: { $0.isASCII && $0.isNumber }) else { return nil }
        var kept = ""
        var digits = 0
        // Whether the word being read stands for digits: decided at its first letter.
        var wordIsDigits: Bool?
        for character in main {
            if (character.isASCII && character.isNumber) || character == "*" || character == "#" {
                kept.append(character)
                if character.isNumber { digits += 1 }
                wordIsDigits = nil
            } else if character.isLetter {
                if wordIsDigits == nil { wordIsDigits = digits < 7 }
                guard wordIsDigits == true, let digit = keypad[Character(character.lowercased())] else { break }
                kept.append(digit)
                digits += 1
            } else {
                wordIsDigits = nil
            }
        }
        if way == .faceTime, kept.contains(where: { $0 == "*" || $0 == "#" }) { return nil }
        var link = URLComponents()
        link.scheme = way == .phone ? "tel" : "facetime"
        link.path = (trimmed.hasPrefix("+") ? "+" : "") + kept
        return link.url
    }

    /// A phone keypad's letters and their digits.
    private static let keypad: [Character: Character] = {
        let keys: [(String, Character)] = [
            ("abc", "2"), ("def", "3"), ("ghi", "4"), ("jkl", "5"), ("mno", "6"), ("pqrs", "7"), ("tuv", "8"),
            ("wxyz", "9"),
        ]
        return Dictionary(uniqueKeysWithValues: keys.flatMap { letters, digit in letters.map { ($0, digit) } })
    }()

    /// Apple Maps' directions to a place, by its words as typed ("Café Luna").
    static func directionsLink(to place: String) -> URL? {
        var link = URLComponents(string: "https://maps.apple.com/")
        link?.queryItems = [URLQueryItem(name: "daddr", value: place)]
        return link?.url
    }
}
