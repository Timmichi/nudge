import Foundation
import NudgeUI
import Observation

/// Who sees the first setup (specs/019-first-setup, "Who sees it"): anyone signed out on a phone that hasn't finished it.
@MainActor @Observable final class SetupGate {
    enum Screen: Equatable {
        case loading, setup, signIn
        case home(UUID)
    }

    /// Finished, or not needed: an account was signed in already. Kept on this phone.
    private(set) var isFinished: Bool
    /// The setup has come up, so signing in inside it doesn't end it. Kept on this phone: closing the app before your
    /// friend is saved starts it again.
    private var isUnderWay: Bool {
        didSet { defaults.set(isUnderWay, forKey: Self.underWayKey) }
    }
    /// Your friend is saved; the last screens still show.
    private var isSaved = false
    /// You tapped "Tell me on Friday", so Today asks iOS's question once nothing covers it. Kept on this phone until then:
    /// the app may close first.
    var asksToNotify: Bool {
        didSet { defaults.set(asksToNotify, forKey: Self.asksToNotifyKey) }
    }
    /// Today offers its tour, until you answer. Kept on this phone.
    var offersTour: Bool {
        didSet { defaults.set(offersTour, forKey: Self.offersTourKey) }
    }
    /// The tabs that still have their tip to show. Kept on this phone.
    var tipsDue: Set<TabBar.Tab> {
        didSet { defaults.set(tipsDue.map(\.rawValue), forKey: Self.tipsDueKey) }
    }
    private let defaults: UserDefaults

    static let finishedKey = "so.trynudge.app.setupFinished"
    static let underWayKey = "so.trynudge.app.setupUnderWay"
    static let asksToNotifyKey = "so.trynudge.app.setupAsksToNotify"
    static let offersTourKey = "so.trynudge.app.setupOffersTour"
    static let tipsDueKey = "so.trynudge.app.setupTipsDue"

    init(defaults: UserDefaults = .standard, arguments: [String] = CommandLine.arguments) {
        self.defaults = defaults
        isFinished = defaults.bool(forKey: Self.finishedKey)
        isUnderWay = defaults.bool(forKey: Self.underWayKey)
        asksToNotify = defaults.bool(forKey: Self.asksToNotifyKey)
        offersTour = defaults.bool(forKey: Self.offersTourKey)
        tipsDue = Set((defaults.stringArray(forKey: Self.tipsDueKey) ?? []).compactMap(TabBar.Tab.init))
        #if DEBUG
            // UI tests start signed out, at the plain sign-in unless they ask for the setup.
            if arguments.contains(SessionStore.resetSessionArgument) {
                isFinished = !arguments.contains(Self.setupArgument)
                asksToNotify = false
                offersTour = false
                tipsDue = []
            }
        #endif
    }

    /// Nil state: this build has no server, which the sign-in screen says.
    func screen(for state: SessionStore.State?) -> Screen {
        switch state {
        case nil: .signIn
        case .loading: .loading
        case .signedOut: isFinished ? .signIn : .setup
        case .signedIn(let userID): isUnderWay && !isFinished ? .setup : .home(userID)
        }
    }

    /// Follows the sign-in state as it changes.
    func follow(_ state: SessionStore.State?) {
        if state == .signedOut {
            // All were for that account; the next one to sign in may have saved nothing, or know its way around.
            asksToNotify = false
            offersTour = false
            tipsDue = []
            // Signed out on the last screens: nothing on them works without an account.
            if isSaved { isFinished = true }
        }
        guard !isFinished else { return }
        switch state {
        case .signedOut: isUnderWay = true
        case .signedIn where !isUnderWay: finish()
        case .signedIn, .loading, nil: break
        }
    }

    /// Your friend is saved. The last screens still show, but closing the app now doesn't bring the setup back.
    func saved() {
        isSaved = true
        offersTour = true
        tipsDue = TabBar.Tab.withTips
        defaults.set(true, forKey: Self.finishedKey)
    }

    func finish(asksToNotify: Bool = false) {
        self.asksToNotify = asksToNotify
        isFinished = true
        defaults.set(true, forKey: Self.finishedKey)
    }
}

#if DEBUG
    extension SetupGate {
        /// With `--reset-session`: start in the setup.
        static let setupArgument = "--first-setup"
    }
#endif
