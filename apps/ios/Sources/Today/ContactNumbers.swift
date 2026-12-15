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

    /// The contact's numbers, in Contacts' order; empty when it has none. nil when the contact can't be read: Contacts
    /// isn't allowed, it wasn't shared with Nudge ("only these contacts"), or it's gone. Reads Contacts, so call it off
    /// the main actor.
    nonisolated static func numbers(of contactId: String) -> [Number]? {
        guard ContactAccess.canRead else { return nil }
        let keys = [CNContactPhoneNumbersKey as CNKeyDescriptor]
        do {
            let contact = try CNContactStore().unifiedContact(withIdentifier: contactId, keysToFetch: keys)
            return contact.phoneNumbers.map {
                Number(
                    label: $0.label.map { CNLabeledValue<CNPhoneNumber>.localizedString(forLabel: $0) } ?? "phone",
                    digits: $0.value.stringValue)
            }
        } catch {
            log.error("Reading a contact's numbers failed: \(String(describing: type(of: error)), privacy: .public)")
            return nil
        }
    }

    /// The `tel:` link that starts a call: the number's digits, a leading +, and * and #, so spaces and brackets
    /// never break it. An extension or pause ("x89", "ext. 89", ",89") is left off rather than run on to the number.
    static func callLink(_ number: String) -> URL? {
        let trimmed = number.trimmingCharacters(in: .whitespaces)
        let main = trimmed.prefix { !$0.isLetter && $0 != "," && $0 != ";" }
        let kept = main.filter { ($0.isASCII && $0.isNumber) || $0 == "*" || $0 == "#" }
        guard kept.contains(where: \.isNumber) else { return nil }
        var link = URLComponents()
        link.scheme = "tel"
        link.path = (trimmed.hasPrefix("+") ? "+" : "") + kept
        return link.url
    }

    /// Apple Maps' directions to a place, by its words as typed ("Café Luna").
    static func directionsLink(to place: String) -> URL? {
        var link = URLComponents(string: "https://maps.apple.com/")
        link?.queryItems = [URLQueryItem(name: "daddr", value: place)]
        return link?.url
    }
}
