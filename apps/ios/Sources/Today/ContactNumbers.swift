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
        /// Contacts' own mobile or iPhone label, whatever the phone's language shows for it.
        var mobile = false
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
        /// Contacts couldn't be read for another reason: reading again may work, or picking the contact again.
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
        switch (error as? CNError)?.code {
        // An id saved on another phone or before a reinstall: never on this phone, whatever Settings allows, so it's
        // picked again (which also shares it with "only these contacts").
        case .recordIdentifierInvalid?: return .gone
        // Deleted. With limited access a contact not shared can't be told from one deleted: Settings covers both.
        case .recordDoesNotExist?: return fullAccess ? .gone : .notAllowed
        case .authorizationDenied?: return .notAllowed
        // Anything else: with full access reading again may work; with limited access Settings covers it, as above.
        default: return fullAccess ? .failed : .notAllowed
        }
    }

    /// A contact's numbers as read: none when they weren't fetched.
    nonisolated static func numbers(of contact: CNContact) -> [Number] {
        guard contact.isKeyAvailable(CNContactPhoneNumbersKey) else { return [] }
        return contact.phoneNumbers.map {
            Number(
                label: $0.label.map { CNLabeledValue<CNPhoneNumber>.localizedString(forLabel: $0) } ?? "phone",
                digits: $0.value.stringValue,
                mobile: [CNLabelPhoneNumberMobile, CNLabelPhoneNumberiPhone].contains($0.label))
        }
    }

    /// A contact just picked, as read: with "only these contacts" one picked but not shared can't be read back (as
    /// gone, not shared or otherwise), so the picker's own copy has its numbers for this call.
    nonisolated static func afterPicking(_ found: Lookup, pickerNumbers: [Number]) -> Lookup {
        if case .numbers = found { return found }
        return pickerNumbers.isEmpty ? found : .numbers(pickerNumbers)
    }

    /// Why Call or FaceTime didn't start, when there's no link for the number: one only Call can dial (*86), or one
    /// Nudge can't tell the number in ("555-1234 Home").
    static func noLink(_ number: String, _ way: Way) -> String {
        if way == .faceTime, callLink(number, .phone) != nil { return refused(number, way) }
        return "Nudge can't tell which number \"\(number)\" is. Dial it in the Phone app."
    }

    /// Why Call or FaceTime didn't start, when the phone refused the link (some won't open from an app, like *86).
    static func refused(_ number: String, _ way: Way) -> String {
        way == .phone
            ? "Your phone won't call \(number) from Nudge. Dial it in the Phone app."
            : "FaceTime can't call \(number). Use Call instead."
    }

    /// How Call reaches them: the Phone app, or FaceTime (Tim, 2026-12-15).
    enum Way {
        case phone, faceTime
    }

    /// The link that starts a call, `tel:` or `facetime:`: the number's digits, a leading +, and * and #, so spaces and
    /// brackets never break it. An extension or pause ("x89", "ext. 89", ",89") is left off rather than run on to the
    /// number. A word next to a number may be a label or a vanity number's letters, and dialling the wrong one rings a
    /// stranger, so: a word before the first digit is a label, in any script ("Mobile +44 20 7946 0958"), and is
    /// skipped. A word after a whole number (10 digits), a pause of p and w ("555-1234p89") or a word no keypad can type
    /// ("Café") ends the number. Any other word is dialled as its keypad digits only when it's joined on by a hyphen
    /// or a dot and finishes one whole number, 10 digits or 11 after a leading 1 (1-800-FLOWERS, 1-800-555-help).
    /// Anything else ("555-1234 Home", "611 SUPPORT", "1 800 FLOWERS", "555p1234") has no link: dialling it in the
    /// Phone app beats ringing a wrong number. The invisible direction marks Contacts can put around a number are
    /// dropped first, so they never hide its +. FaceTime can't dial a code with * or # (*86): none.
    static func callLink(_ number: String, _ way: Way = .phone) -> URL? {
        let visible = String(
            String.UnicodeScalarView(number.unicodeScalars.filter { $0.properties.generalCategory != .format }))
        let trimmed = visible.trimmingCharacters(in: .whitespaces)
        // Looked for after the first digit, so a label before the number ("Fax", "Text") isn't taken for one.
        let firstDigit = trimmed.firstIndex { $0.isASCII && $0.isNumber } ?? trimmed.endIndex
        let cut = trimmed.range(
            of: #"(?i)\s*(x|ext\.?|extension)\s*\d|[,;]"#, options: .regularExpression,
            range: firstDigit..<trimmed.endIndex)
        let main = cut.map { trimmed[..<$0.lowerBound] } ?? Substring(trimmed)
        guard main.contains(where: { $0.isASCII && $0.isNumber }) else { return nil }
        var kept = ""
        var digits = 0
        // Whether the next word is joined on: right after a digit, a hyphen or a dot.
        var joined = false
        var plus = false
        // How many digits each run has ("1-800-555": 1, 3, 3), to tell an area code from a local number.
        var groups: [Int] = []
        var afterDigit = false
        var afterSpace = true
        var rest = main[...]
        while let character = rest.first {
            if character.isLetter {
                let word = rest.prefix(while: \.isLetter)
                rest = rest.dropFirst(word.count)
                afterSpace = false
                if digits == 0 { continue }
                let typeable = word.allSatisfy { keypad[Character($0.lowercased())] != nil }
                let pause = word.lowercased().allSatisfy { $0 == "p" || $0 == "w" }
                if typeable, !pause, digits < 10 {
                    // A label or a vanity number's letters: letters only when they finish one whole number.
                    guard joined, let letters = vanityDigits(word + rest, after: kept, groups: groups) else {
                        return nil
                    }
                    kept += letters
                    break
                }
                // A label after a whole number, a pause, or a word no keypad can type: the number ends here.
                guard digits >= 7 else { return nil }
                break
            }
            // A + of its own before the number ("+44", "Mobile +44"); never one inside a label ("Home+").
            if character == "+", digits == 0 { plus = afterSpace }
            afterSpace = character.isWhitespace || character == "("
            if (character.isASCII && character.isNumber) || character == "*" || character == "#" {
                kept.append(character)
                if character.isNumber {
                    if afterDigit, let last = groups.indices.last {
                        groups[last] += 1
                    } else {
                        groups.append(1)
                    }
                    digits += 1
                }
            }
            joined = character.isNumber || character == "-" || character == "."
            afterDigit = character.isASCII && character.isNumber
            rest = rest.dropFirst()
        }
        if way == .faceTime, kept.contains(where: { $0 == "*" || $0 == "#" }) { return nil }
        var link = URLComponents()
        link.scheme = way == .phone ? "tel" : "facetime"
        link.path = (plus ? "+" : "") + kept
        return link.url
    }

    /// What the rest of a vanity number stands for, from its first word ("FLOWERS": "3569377"), when it's shaped like
    /// one: the digits before it are an area code (3 digits, 2 to 9 first, never an N11 code like 611), or that and a
    /// 3-digit exchange, after an optional 1 of its own ("1-800-555", never "123-4567"), or a local exchange alone
    /// ("555-HELP"); every word is joined on by a hyphen or a dot; and the whole number is 10 digits, or 11
    /// after a leading 1, or 7 for a local one. Nil otherwise, so a label ("555-1234-Mob", "611-SUPPORT") is never
    /// dialled.
    private static func vanityDigits(_ rest: Substring, after kept: String, groups: [Int]) -> String? {
        var tail = ""
        var previous: Character = "-"
        for character in rest {
            if character.isLetter {
                let joinedOn = previous.isLetter || previous.isNumber || previous == "-" || previous == "."
                guard joinedOn, let digit = keypad[Character(character.lowercased())] else { return nil }
                tail.append(digit)
            } else if character.isASCII && character.isNumber {
                tail.append(character)
            } else if !"-. ()".contains(character) {
                return nil
            }
            previous = character
        }
        let before = kept.filter(\.isNumber)
        let withOne = groups.first == 1 && before.hasPrefix("1")
        let local = withOne ? String(before.dropFirst()) : before
        let runs = Array(groups.dropFirst(withOne ? 1 : 0))
        guard runs == [3] || runs == [3, 3], let first = local.first, first != "0", first != "1",
            !local.dropFirst().hasPrefix("11")
        else { return nil }
        let whole = before + tail
        // 11 digits after a 1, 10 with an area code, or 7 for a local one ("555-HELP").
        let lengths = withOne ? [11] : runs == [3] ? [7, 10] : [10]
        return lengths.contains(whole.count) ? tail : nil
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
