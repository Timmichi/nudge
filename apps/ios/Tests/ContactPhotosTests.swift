import Foundation
import SwiftUI
import Testing

@testable import Nudge

/// A friend's photo or their initials, chosen on their page (specs/003-friends, "A friend's page").
@MainActor struct ContactPhotosTests {
    // Break: the choice forgotten when Nudge opens again, or, with their initials showing, the menu losing "Show photo"
    // because there seems to be no photo.
    @Test func initialsStayChosenUntilYouPickThePhoto() throws {
        let suite = "contact-photos-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let faces = ["mia": Image(systemName: "person"), "leo": Image(systemName: "person")]

        ContactPhotos(defaults: defaults, photos: faces).show(initials: true, for: "mia")

        let reopened = ContactPhotos(defaults: defaults, photos: faces)
        #expect(reopened.photo(for: "mia") == nil)
        #expect(reopened.hasPhoto("mia"))
        #expect(reopened.photo(for: "leo") != nil, "Only the friend you chose it for")

        reopened.show(initials: false, for: "mia")
        #expect(ContactPhotos(defaults: defaults, photos: faces).photo(for: "mia") != nil)
    }
}
