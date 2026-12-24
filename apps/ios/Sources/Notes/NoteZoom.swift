import SwiftUI
import UIKit

extension EnvironmentValues {
    /// Ties the New note button and the rows to a note's page. Nil where there's nothing to open (previews).
    @Entry var noteZoom: Namespace.ID?
}

extension View {
    /// A note's page grows out of this and shrinks back into it: its row, by the note's id, or the New note button.
    /// It grows from a shape behind it that you can't see: grown from the row or the button itself, iOS draws their words
    /// or glass blown up over the page. The shape isn't quite clear: from one that draws nothing, iOS grows the page out
    /// of the middle of the screen.
    /// - Parameters:
    ///   - edge: how far that shape reaches past this at each side: a row's card is wider than its words.
    ///   - corner: the shape's corners.
    func growsNote(_ id: String = NoteZoom.newNote, edge: CGFloat = 0, corner: CGFloat) -> some View {
        background {
            Color.white.opacity(0.001).modifier(NoteZoom(id: id, corner: corner)).padding(.horizontal, -edge)
                .allowsHitTesting(false)
        }
    }

    /// The page that grows out of the row or the button with this id.
    /// - Parameters:
    ///   - grown: runs once, when the page has stopped growing. The keyboard waits for it: called up sooner, iOS shows it
    ///     in one jump, over a page still half its size.
    ///   - going: runs each time the page starts to go: closed, or swiped back, which can still turn round.
    func grownNote(from id: String, grown: @escaping () -> Void, going: @escaping () -> Void) -> some View {
        modifier(NoteZoom(id: id, corner: nil))
            .background(Grown(action: grown, going: going).frame(width: 0, height: 0).accessibilityHidden(true))
    }
}

/// An empty controller on the page: UIKit tells it when the page has finished coming in, and when it starts to go.
private struct Grown: UIViewControllerRepresentable {
    let action: () -> Void
    let going: () -> Void

    func makeUIViewController(context: Context) -> Teller { Teller() }
    func updateUIViewController(_ teller: Teller, context: Context) {
        teller.action = action
        teller.going = going
    }

    final class Teller: UIViewController {
        var action: (() -> Void)?
        var going: (() -> Void)?
        /// It appears again when a screen over the page closes.
        private var told = false

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard !told else { return }
            told = true
            action?()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            going?()
        }
    }
}

struct NoteZoom: ViewModifier {
    static let newNote = "new note"
    let id: String
    /// What it grows from has corners; the page has none.
    let corner: CGFloat?
    @Environment(\.noteZoom) private var zoom

    func body(content: Content) -> some View {
        if let zoom, let corner {
            content.matchedTransitionSource(id: id, in: zoom) { $0.clipShape(.rect(cornerRadius: corner)) }
        } else if let zoom {
            content.navigationTransition(.zoom(sourceID: id, in: zoom))
        } else {
            content
        }
    }
}
