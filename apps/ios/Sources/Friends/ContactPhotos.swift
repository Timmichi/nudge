import Contacts
import ContactsUI
import Observation
import SwiftUI
import UIKit
import os

/// Friends' contact photos, read from Contacts on this phone every time they show and never uploaded, so a new photo
/// in Contacts shows up by itself (specs/003-friends, "Names and contact photo"). A friend whose contact is gone, not
/// shared with Nudge, or has no photo shows the ghost with initials.
@MainActor @Observable final class ContactPhotos {
    private(set) var photos: [String: Image] = [:]
    nonisolated private static let log = Logger(subsystem: "so.trynudge.app", category: "contacts")

    /// Friends who show their initials instead of their contact photo, by contact id: chosen on a friend's page and kept
    /// on this phone.
    private(set) var showsInitials: Set<String>
    private let defaults: UserDefaults
    private static let initialsKey = "friends-showing-initials"

    init(defaults: UserDefaults = .standard, photos: [String: Image] = [:]) {
        self.defaults = defaults
        self.photos = photos
        showsInitials = Set(defaults.stringArray(forKey: Self.initialsKey) ?? [])
    }

    func photo(for contactId: String?) -> Image? {
        contactId.flatMap { showsInitials.contains($0) ? nil : photos[$0] }
    }

    /// Whether there's a photo to show, also while their initials show instead.
    func hasPhoto(_ contactId: String?) -> Bool { contactId.flatMap { photos[$0] } != nil }

    func show(initials: Bool, for contactId: String) {
        if initials { showsInitials.insert(contactId) } else { showsInitials.remove(contactId) }
        defaults.set(showsInitials.sorted(), forKey: Self.initialsKey)
    }

    /// Reads the photos of these contacts again, replacing what was there. Without access to Contacts (turned off in
    /// Settings) no photo shows: every friend is the ghost again.
    func load(_ ids: [String]) async {
        guard ContactAccess.canRead else {
            photos = [:]
            return
        }
        guard !ids.isEmpty else { return }
        let found = await Task.detached { Self.thumbnails(ids) }.value
        for id in ids { photos[id] = found[id].flatMap(UIImage.init(data:)).map(Image.init(uiImage:)) }
    }

    nonisolated private static func thumbnails(_ ids: [String]) -> [String: Data] {
        let keys = [CNContactThumbnailImageDataKey as CNKeyDescriptor]
        do {
            let contacts = try CNContactStore().unifiedContacts(
                matching: CNContact.predicateForContacts(withIdentifiers: ids), keysToFetch: keys)
            var found: [String: Data] = [:]
            for contact in contacts { found[contact.identifier] = contact.thumbnailImageData }
            return found
        } catch {
            log.error("Reading contact photos failed: \(String(describing: type(of: error)), privacy: .public)")
            return [:]
        }
    }
}

/// Whether Nudge may read Contacts, and asking once.
enum ContactAccess {
    /// Full access, or "only these contacts" (iOS 18's limited access).
    static var canRead: Bool {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .authorized, .limited: true
        default: false
        }
    }

    /// Shows iOS's Contacts question the first time; afterwards the answer stands until it's changed in Settings.
    static func askIfNeeded() async {
        guard CNContactStore.authorizationStatus(for: .contacts) == .notDetermined else { return }
        _ = try? await CNContactStore().requestAccess(for: .contacts)
    }

    /// Whether this one contact can be read: with "only these contacts", a contact that wasn't shared can't be. Reads
    /// Contacts, so call it off the main actor.
    nonisolated static func canRead(_ id: String) -> Bool {
        guard canRead else { return false }
        let keys = [CNContactIdentifierKey as CNKeyDescriptor]
        return (try? CNContactStore().unifiedContact(withIdentifier: id, keysToFetch: keys)) != nil
    }

    @MainActor static func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}

/// What adding from Contacts fills in. The photo is only for showing now; it's read from Contacts again later.
struct PickedContact: Equatable {
    let id: String
    let firstName: String
    let middleName: String
    let lastName: String
    let birthday: FriendItem.Birthday?
    let photo: Image?
    /// Its phone numbers, for Show up now's first call: kept on the phone, never sent.
    let numbers: [ContactNumbers.Number]

    init(_ contact: CNContact) {
        id = contact.identifier
        numbers = ContactNumbers.numbers(of: contact)
        let given = contact.isKeyAvailable(CNContactGivenNameKey) ? contact.givenName : ""
        let family = contact.isKeyAvailable(CNContactFamilyNameKey) ? contact.familyName : ""
        let company = contact.isKeyAvailable(CNContactOrganizationNameKey) ? contact.organizationName : ""
        middleName = contact.isKeyAvailable(CNContactMiddleNameKey) ? contact.middleName : ""
        // A first name is needed: a contact saved with only a last name or a company name starts with that instead.
        if !given.isEmpty {
            firstName = given
            lastName = family
        } else {
            firstName = family.isEmpty ? company : family
            lastName = ""
        }
        let date = contact.isKeyAvailable(CNContactBirthdayKey) ? contact.birthday : nil
        if let month = date?.month, let day = date?.day, month != NSDateComponentUndefined,
            day != NSDateComponentUndefined
        {
            let year = date?.year.flatMap { $0 == NSDateComponentUndefined ? nil : $0 }
            birthday = .init(month: month, day: day, year: year)
        } else {
            birthday = nil
        }
        let data = contact.isKeyAvailable(CNContactThumbnailImageDataKey) ? contact.thumbnailImageData : nil
        photo = data.flatMap(UIImage.init(data:)).map(Image.init(uiImage:))
    }

    static func == (a: PickedContact, b: PickedContact) -> Bool { a.id == b.id }
}

/// iOS's own contact picker, shown over whatever is on screen. It needs no permission and hands over only the contact
/// picked.
@MainActor final class ContactPicker: NSObject, @MainActor CNContactPickerDelegate {
    private var continuation: CheckedContinuation<PickedContact?, Never>?
    /// Kept alive while the picker is up: it is the picker's delegate, which the picker doesn't hold on to.
    private static var shown: ContactPicker?

    static func pick() async -> PickedContact? {
        guard shown == nil, let top = UIApplication.topViewController else { return nil }
        let picker = ContactPicker()
        shown = picker
        let controller = CNContactPickerViewController()
        let picked = await withCheckedContinuation { continuation in
            picker.continuation = continuation
            controller.delegate = picker
            top.present(controller, animated: true)
        }
        // iOS closes the picker only after handing the contact over. Wait for that (a second at most), so a screen
        // opened next, such as the contact card, isn't dropped for showing over a closing one.
        var waited = 0
        while controller.presentingViewController != nil && waited < 40 {
            try? await Task.sleep(for: .milliseconds(25))
            waited += 1
        }
        shown = nil
        return picked
    }

    func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) { finish(contact) }
    func contactPickerDidCancel(_ picker: CNContactPickerViewController) { finish(nil) }

    private func finish(_ contact: CNContact?) {
        continuation?.resume(returning: contact.map(PickedContact.init))
        continuation = nil
    }
}

/// A friend's own card from Contacts, opened inside Nudge so a photo can be added there (Edit, then the photo). Answers
/// once it's closed. Without access to that contact it opens Nudge's page in Settings instead, where access can be
/// given; a contact that's gone (deleted from Contacts) opens nothing.
@MainActor final class ContactCard: NSObject, UIAdaptivePresentationControllerDelegate {
    private var continuation: CheckedContinuation<Void, Never>?
    private static var shown: ContactCard?

    static func open(_ id: String) async {
        let keys = [CNContactViewController.descriptorForRequiredKeys()]
        guard shown == nil, let top = UIApplication.topViewController else { return }
        guard let contact = try? CNContactStore().unifiedContact(withIdentifier: id, keysToFetch: keys) else {
            if CNContactStore.authorizationStatus(for: .contacts) != .authorized { ContactAccess.openSettings() }
            return
        }
        let card = ContactCard()
        shown = card
        await withCheckedContinuation { continuation in
            card.continuation = continuation
            let controller = CNContactViewController(for: contact)
            controller.allowsEditing = true
            controller.allowsActions = false
            controller.contactStore = CNContactStore()
            // On the left: the right is the card's own Edit, then Done.
            controller.navigationItem.leftBarButtonItem = UIBarButtonItem(
                systemItem: .close, primaryAction: UIAction { _ in top.dismiss(animated: true) { card.finish() } })
            let navigation = UINavigationController(rootViewController: controller)
            navigation.presentationController?.delegate = card
            top.present(navigation, animated: true)
        }
        shown = nil
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { finish() }

    private func finish() {
        continuation?.resume()
        continuation = nil
    }
}

extension UIApplication {
    /// The screen on top, to show iOS's Contacts screens over it. The scene may still be inactive just after iOS's
    /// Contacts question closes, so an inactive one in front counts too. None while the crisis screen is up: nothing
    /// opens over it.
    @MainActor static var topViewController: UIViewController? {
        guard !CrisisWindow.isShown else { return nil }
        let scenes = shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene =
            scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}
