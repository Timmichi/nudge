import XCTest

/// Journeys through the real app, run by hand with the "Nudge Journeys" scheme, not in CI: they sign in to the
/// staging Supabase project with the test sign-in (spec section 9, "Test sign-in" and "Testing by stage").
final class SignInJourneyTests: XCTestCase {
    @MainActor
    func testTestSignInLandsOnTheEmptyPage() {
        let app = XCUIApplication()
        // Start signed out, whatever an earlier run left behind (SessionStore.resetSessionArgument).
        app.launchArguments = ["--reset-session"]
        app.launch()

        // SessionStore.testSignInButtonID.
        let testSignIn = app.buttons["test-sign-in-button"]
        XCTAssertTrue(testSignIn.waitForExistence(timeout: 10), "The Debug build should show the test sign-in")
        attachScreenshot(named: "1-sign-in")

        testSignIn.tap()
        let signedIn = app.staticTexts["Signed in"]
        XCTAssertTrue(signedIn.waitForExistence(timeout: 15), "Signing in should land on the empty page")
        attachScreenshot(named: "2-signed-in")
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
