import SwiftUI
import UIKit

extension View {
    /// Lets a swipe in from the left edge go back on every page pushed in this view's navigation stack. Those pages
    /// hide the system bar for their own round ‹ button, and a hidden bar turns iOS's back swipe off; this turns it on
    /// again. Put it on the stack's first page. On that page itself the swipe stays off, so it opens the drawer there.
    func swipeBack() -> some View {
        background(SwipeBack().frame(width: 0, height: 0).accessibilityHidden(true))
    }
}

/// An empty controller on the stack's first page that finds the navigation controller once it shows, and from then on
/// decides when its back swipe may start.
private struct SwipeBack: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Finder { Finder() }
    func updateUIViewController(_ finder: Finder, context: Context) {}

    final class Finder: UIViewController {
        /// The recognizer keeps its delegate weakly; this page stays in the stack for as long as the stack lives.
        private let gate = Gate()

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let navigation = navigationController, let swipe = navigation.interactivePopGestureRecognizer else {
                return
            }
            gate.navigation = navigation
            swipe.delegate = gate
        }
    }

    final class Gate: NSObject, UIGestureRecognizerDelegate {
        weak var navigation: UINavigationController?

        /// Only with a page to go back to, and not while a page is still sliding in or out: a swipe on the first page,
        /// or during a push, leaves the stack stuck and the screen frozen.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let navigation else { return false }
            return navigation.viewControllers.count > 1 && navigation.transitionCoordinator == nil
        }
    }
}
