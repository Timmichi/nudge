import NudgeUI
import SwiftUI

/// Screen 8: Sign in with Apple, then everything you've said is saved. Nothing has left the phone until here.
struct StorySignIn: View {
    let flow: StoryFlow
    /// Nil in the -story sample, which has no server.
    let session: SessionStore?
    /// On to Today without what couldn't be saved.
    let onLeave: () -> Void

    private var signedIn: Bool {
        if case .signedIn = session?.state { true } else { false }
    }

    var body: some View {
        Group {
            if !signedIn {
                signIn
            } else if case .failed(let parts) = flow.saving?.state {
                StoryNotSaved(what: flow.words(for: parts), retry: save, leave: onLeave)
            } else {
                StoryPage(title: "Saving \(flow.name)", line: "This takes a moment.") {
                    ProgressView()
                } foot: {
                }
            }
        }
        .onChange(of: signedIn, initial: true) { if signedIn { save() } else { flow.signedOut() } }
    }

    private var signIn: some View {
        StoryPage(
            title: flow.textedAt == nil
                ? "No rush. I'm for the weeks you forget."
                : "You could have done that without me. I'm for the weeks you forget.",
            line: session?.errorMessage ?? "Sign in so Nudge remembers \(flow.name), even if you change phones.",
            back: goBack
        ) {
        } foot: {
            if let session {
                AppleSignInButton(session: session)
                if let test = SetupChoice.testSignIn(session) { StoryQuietButton(test.title, action: test.action) }
            } else {
                StoryButton("Sign in with Apple") { flow.go(to: .goodbye) }
            }
        }
    }

    private func goBack() { flow.go(to: .care) }

    private func save() {
        guard let session else { return }
        Task { await flow.save(to: session.api) }
    }
}

/// Something didn't save. Try again sends only that, and nobody has to stay.
struct StoryNotSaved: View {
    let what: String
    let retry: () -> Void
    let leave: () -> Void

    var body: some View {
        StoryPage(title: "Couldn't save \(what)", line: "Check your connection, then try again.") {
        } foot: {
            StoryButton("Try again", action: retry)
            StoryQuietButton("Go to Today without it", action: leave)
        }
    }
}

/// Screen 9: the day Nudge is back, and whether it tells you then.
struct StoryGoodbye: View {
    let flow: StoryFlow
    /// Nil in the -story sample, which has no server.
    let session: SessionStore?
    /// True once a reminder that tells you is saved, which is when iOS asks about notifications.
    let onEnd: (_ tellsMe: Bool) -> Void
    @State private var isSaving = false
    /// What you picked, when it couldn't be saved.
    @State private var notSaved: Bool?

    var body: some View {
        let comeback = flow.comeback
        Group {
            if let tellsMe = notSaved {
                StoryNotSaved(what: "your reminder", retry: { end(tellsMe) }, leave: { onEnd(false) })
            } else {
                StoryPage(title: "Go live your day. I'll be back \(comeback.when) \(comeback.why).") {
                } foot: {
                    StoryButton(comeback.tellMe) { end(true) }
                    StoryQuietButton("I'll check the app myself") { end(false) }
                }
            }
        }
        .disabled(isSaving)
    }

    private func end(_ tellsMe: Bool) {
        guard let session else { return onEnd(tellsMe) }
        guard !isSaving else { return }
        isSaving = true
        Task {
            let saved = await flow.save(flow.comeback, tellsMe: tellsMe, to: session.api)
            isSaving = false
            if saved { onEnd(tellsMe) } else { notSaved = tellsMe }
        }
    }
}
