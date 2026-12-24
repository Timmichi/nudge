import SwiftUI
import Testing
import UIKit

@testable import Nudge

/// Temporary: pictures of the Notes screens, for the pull requests.
@MainActor @Suite(.serialized) struct TemporaryPictures {
    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func pictures(_ style: UIUserInterfaceStyle) async throws {
        let name = style == .dark ? "dark" : "light"
        try await picture("list-\(name)", style) { _ in }
        NoteListView.swiped = "note-1"
        try await picture("swiped-\(name)", style) { _ in }
        NoteListView.swiped = nil
        try await picture("undo-\(name)", style) { sample in
            if let note = await sample.notes.note("note-1") { await sample.notes.delete(note) }
        }
        try await picture("search-\(name)", style) { sample in
            sample.chrome.searchOpen = true
            sample.chrome.searchText = "noah"
        }
        SampleNotes.opens = "note-4"
        try await picture("note-\(name)", style) { _ in }
        SampleNotes.opens = nil
        Issue.record("Only so GitHub keeps the pictures")
    }

    private func picture(
        _ name: String, _ style: UIUserInterfaceStyle,
        _ act: ((chrome: ChromeState, notes: NoteListStore)) async -> Void
    ) async throws {
        let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.overrideUserInterfaceStyle = style
        window.rootViewController = UIHostingController(rootView: SampleNotes())
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(2.5))
        await act(try #require(SampleNotes.last))
        try await Task.sleep(for: .seconds(1.5))
        let image = UIGraphicsImageRenderer(bounds: window.bounds).pngData { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        Attachment.record(image, named: "screen-\(name).png")
    }
}
