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

    func photo(for contactId: String?) -> Image? { contactId.flatMap { photos[$0] } }

    /// Reads the photos of these contacts again, replacing what was there.
    func load(_ ids: [String]) async {
        guard ContactAccess.canRead, !ids.isEmpty else { return }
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

    /// Whether this one contact can be read: with "only these contacts", a contact that wasn't shared can't be.
    static func canRead(_ id: String) -> Bool {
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

    init(_ contact: CNContact) {
        id = contact.identifier
        firstName = contact.isKeyAvailable(CNContactGivenNameKey) ? contact.givenName : ""
        middleName = contact.isKeyAvailable(CNContactMiddleNameKey) ? contact.middleName : ""
        lastName = contact.isKeyAvailable(CNContactFamilyNameKey) ? contact.familyName : ""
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
        let picked = await withCheckedContinuation { continuation in
            picker.continuation = continuation
            let controller = CNContactPickerViewController()
            controller.delegate = picker
            top.present(controller, animated: true)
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
/// once it's closed. Without access to that contact it opens Nudge's page in Settings instead.
@MainActor final class ContactCard: NSObject, UIAdaptivePresentationControllerDelegate {
    private var continuation: CheckedContinuation<Void, Never>?
    private static var shown: ContactCard?

    static func open(_ id: String) async {
        let keys = [CNContactViewController.descriptorForRequiredKeys()]
        guard shown == nil, let top = UIApplication.topViewController,
            let contact = try? CNContactStore().unifiedContact(withIdentifier: id, keysToFetch: keys)
        else {
            ContactAccess.openSettings()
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
            controller.navigationItem.rightBarButtonItem = UIBarButtonItem(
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
    /// The screen on top, to show iOS's Contacts screens over it.
    @MainActor static var topViewController: UIViewController? {
        let scene = shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}
