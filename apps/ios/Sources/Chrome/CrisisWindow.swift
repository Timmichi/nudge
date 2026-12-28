import NudgeUI
import SwiftUI

extension View {
    /// The crisis screen, over everything (spec 010, "Crisis screen"). What was open stays as you left it underneath,
    /// what you typed included. A recording is thrown away: its ✕ and ✓ are under there too.
    func crisisScreen(isPresented: Binding<Bool>, speaking: Speaking? = nil) -> some View {
        onChange(of: isPresented.wrappedValue, initial: true) { _, shown in
            guard shown else { return }
            if let speaking { Task { await speaking.cancel() } }
            CrisisWindow.show { isPresented.wrappedValue = false }
        }
    }
}

/// The crisis screen in a window of its own. iOS opens one thing at a time over a screen, so in the app's own window it
/// would wait behind an open sheet, question or Contacts screen.
@MainActor enum CrisisWindow {
    private static var window: UIWindow?
    /// Two can be due at once, from the chat and from a note: one screen, and its Close answers both.
    private static var closes: [() -> Void] = []

    /// Not once iOS has taken its scene away, as it can while the app is in the background.
    static var isShown: Bool { (window?.windowScene?.activationState ?? .unattached) != .unattached }

    static func show(_ close: @escaping () -> Void) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            return
        }
        if !isShown { closes = [] }
        closes.append(close)
        guard !isShown else { return }
        let under = scene.windows
        let key = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        // Settings › Appearance.
        window.overrideUserInterfaceStyle = key?.overrideUserInterfaceStyle ?? .unspecified
        let root = UIViewController()
        window.rootViewController = root
        let screen = UIHostingController(
            rootView: CrisisScreen {
                Self.window = nil
                for close in closes { close() }
                closes = []
                for other in under { other.accessibilityElementsHidden = false }
                key?.makeKey()
                root.dismiss(animated: true) { window.isHidden = true }
            })
        screen.modalPresentationStyle = .fullScreen
        Self.window = window
        window.makeKeyAndVisible()
        for other in under { other.accessibilityElementsHidden = true }
        root.present(screen, animated: true)
    }
}
