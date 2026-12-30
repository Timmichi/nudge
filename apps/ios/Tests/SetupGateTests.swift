import Foundation
import Testing

@testable import Nudge

/// Who sees the first setup (specs/019-first-setup, "Who sees it").
@MainActor struct SetupGateTests {
    private let defaults = UserDefaults(suiteName: "setup-gate-\(UUID().uuidString)")!
    private let me = UUID()

    private func gate(_ arguments: [String] = []) -> SetupGate { SetupGate(defaults: defaults, arguments: arguments) }

    // Break: a new person gets the plain sign-in screen, or the setup closes the moment they sign in inside it.
    @Test func aNewPersonStaysInTheSetupUntilItEnds() {
        let gate = gate()
        #expect(gate.screen(for: .loading) == .loading)
        #expect(gate.screen(for: .signedOut) == .setup)
        gate.follow(.signedOut)
        gate.follow(.signedIn(userID: me))
        #expect(gate.screen(for: .signedIn(userID: me)) == .setup)
        gate.finish()
        #expect(gate.screen(for: .signedIn(userID: me)) == .home(me))
    }

    // Break: closing the app on "Couldn't save Leo" opens Today without Leo, and the setup never comes back; or closing it
    // on the last screens brings the whole setup back.
    @Test func closingTheAppStartsItAgainOnlyBeforeItsSaved() {
        let first = gate()
        first.follow(.signedOut)
        first.follow(.signedIn(userID: me))
        let second = gate()
        second.follow(.signedIn(userID: me))
        #expect(second.screen(for: .signedIn(userID: me)) == .setup)
        second.saved()
        #expect(second.screen(for: .signedIn(userID: me)) == .setup)
        #expect(gate().screen(for: .signedIn(userID: me)) == .home(me))
    }

    // Break: signed out on the last screen, you're left on one that can't save anything.
    @Test func signedOutOnTheLastScreensGoesToTheSignIn() {
        let gate = gate()
        gate.follow(.signedOut)
        gate.follow(.signedIn(userID: me))
        gate.saved()
        gate.follow(.signedOut)
        #expect(gate.screen(for: .signedOut) == .signIn)
    }

    // Break: updating the app puts someone who already uses Nudge through the setup, then or after signing out.
    @Test func someoneSignedInAlreadyNeverSeesIt() {
        let gate = gate()
        gate.follow(.loading)
        #expect(gate.screen(for: .signedIn(userID: me)) == .home(me))
        gate.follow(.signedIn(userID: me))
        gate.follow(.signedOut)
        #expect(gate.screen(for: .signedOut) == .signIn)
    }

    // Break: it comes back each time the app opens signed out.
    @Test func finishedIsKeptOnThePhone() {
        gate().finish()
        #expect(gate().screen(for: .signedOut) == .signIn)
    }

    // Break: iOS's question never comes after the setup, or comes on every opening of the app after it.
    @Test func theNotificationQuestionIsLeftForTodayOnce() {
        let gate = gate()
        gate.finish()
        #expect(!gate.asksToNotify)
        gate.finish(asksToNotify: true)
        #expect(gate.asksToNotify)
        gate.asksToNotify = false
        #expect(!self.gate().asksToNotify)
    }

    // Break: closing the app after "Tell me on Friday", before Today could ask, means iOS never asks.
    @Test func theQuestionIsKeptWhenTheAppCloses() {
        gate().finish(asksToNotify: true)
        #expect(gate().asksToNotify)
    }

    // Break: you sign out before Today could ask, and the next person to sign in on this phone is asked.
    @Test func theQuestionGoesWhenYouSignOut() {
        let gate = gate()
        gate.finish(asksToNotify: true)
        gate.follow(.signedOut)
        #expect(!gate.asksToNotify && !self.gate().asksToNotify)
    }

    // Break: the tour is never offered, comes back after you answered, or is offered to the next person to sign in.
    @Test func theTourIsOfferedOnceToWhoeverDidTheSetup() {
        let first = gate()
        #expect(!first.offersTour)
        first.saved()
        #expect(first.offersTour && gate().offersTour)
        gate().offersTour = false
        #expect(!gate().offersTour)
        first.follow(.signedOut)
        #expect(!first.offersTour)
    }

    // Break: a tab's tip comes back after it was answered, takes the others with it, or shows to the next person.
    @Test func eachTabsTipIsDueOnceToWhoeverDidTheSetup() {
        #expect(gate().tipsDue.isEmpty)
        gate().saved()
        #expect(gate().tipsDue == [.comingUp, .friends, .notes])
        gate().tipsDue.remove(.friends)
        #expect(gate().tipsDue == [.comingUp, .notes])
        gate().follow(.signedOut)
        #expect(gate().tipsDue.isEmpty)
    }

    // Break: a build without a server shows a setup that can't sign in, instead of saying what's missing.
    @Test func aBuildWithoutAServerSaysSo() {
        #expect(gate().screen(for: nil) == .signIn)
    }

    // Break: every other UI journey has to walk through the setup before its own steps.
    @Test func journeysStartAtTheSignInUnlessTheyAskForTheSetup() {
        #expect(gate(["--reset-session"]).screen(for: .signedOut) == .signIn)
        gate().finish()
        #expect(gate(["--reset-session", "--first-setup"]).screen(for: .signedOut) == .setup)
    }
}
