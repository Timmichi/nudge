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

/// An empty controller on the stack's first page that finds the navigation controller once it shows, and hands its back
/// swipe a gate, once per navigation controller.
private struct SwipeBack: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Finder { Finder() }
    func updateUIViewController(_ finder: Finder, context: Context) {}

    final class Finder: UIViewController {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let navigation = navigationController, let swipe = navigation.interactivePopGestureRecognizer,
                !(swipe.delegate is Gate)
            else { return }
            let gate = Gate(navigation: navigation)
            // The recognizer holds its delegate weakly, so the navigation controller keeps the gate for as long as it
            // lives, even if this page's controller is made again: a lost gate would let the swipe start on the first
            // page and freeze the screen.
            objc_setAssociatedObject(navigation, &Gate.key, gate, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            swipe.delegate = gate
        }
    }

    /// Decides when the back swipe may start, in place of UIKit's own delegate. That one isn't asked anything: while the
    /// bar is hidden it says no in more than one of its answers (passing it everything but this one still left the
    /// swipe dead), so the swipe keeps UIKit's defaults otherwise.
    final class Gate: NSObject, UIGestureRecognizerDelegate {
        nonisolated(unsafe) static var key = 0
        private weak var navigation: UINavigationController?

        init(navigation: UINavigationController) {
            self.navigation = navigation
        }

        /// Only with a page to go back to, and not while a page is still sliding in or out: a swipe on the first page,
        /// or during a push, leaves the stack stuck and the screen frozen.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let navigation else { return false }
            return navigation.viewControllers.count > 1 && navigation.transitionCoordinator == nil
        }
    }
}
