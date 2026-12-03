import XCTest

/// Journeys through the real app, run by hand with the "Nudge Journeys" scheme, not in CI: they sign in to the
/// staging Supabase project with the test sign-in (spec section 9, "Test sign-in" and "Testing by stage").
final class SignInJourneyTests: XCTestCase {
    // Run the API first (apps/api): APP_ENV=local ALLOW_TEST_SIGN_IN=true SUPABASE_URL=<staging> DATABASE_URL=<local> pnpm dev
    // Run this signed (DEVELOPMENT_TEAM=<team> -allowProvisioningUpdates): an unsigned app can't use the Keychain
    // (errSecMissingEntitlement), so its session isn't saved and the API call goes without a token.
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

        // The id our API answers from GET /v1/me (HomeView). Needs the API running on the Mac with
        // ALLOW_TEST_SIGN_IN=true and APP_ENV=local, since the Debug build calls localhost:3000.
        let idFromAPI = app.staticTexts["me-id"]
        XCTAssertTrue(idFromAPI.waitForExistence(timeout: 15), "The page should show the id our API answers")
        XCTAssertEqual(idFromAPI.label.count, 36, "The id should be a user id (a UUID)")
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
