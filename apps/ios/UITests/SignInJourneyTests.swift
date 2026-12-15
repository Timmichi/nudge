import XCTest

/// Journeys through the real app, run by hand with the "Nudge Journeys" scheme, not in CI: they sign in to the
/// staging Supabase project with the test sign-in (spec section 9, "Test sign-in" and "Testing by stage").
final class SignInJourneyTests: XCTestCase {
    // Run the API first: `pnpm dev` from the repo root. Don't build this with CODE_SIGNING_ALLOWED=NO: an unsigned
    // app can't use the Keychain (errSecMissingEntitlement), so its session isn't saved and the API call goes without
    // a token. Xcode's own simulator signing is enough (no team needed); a phone needs your team.
    @MainActor
    func testTestSignInLandsOnTheEmptyToday() {
        let app = XCUIApplication()
        // Start signed out, whatever an earlier run left behind (SessionStore.resetSessionArgument).
        app.launchArguments = ["--reset-session"]
        app.launch()

        // SessionStore.testSignInButtonID.
        let testSignIn = app.buttons["test-sign-in-button"]
        XCTAssertTrue(testSignIn.waitForExistence(timeout: 10), "The Debug build should show the test sign-in")
        attachScreenshot(named: "1-sign-in")

        testSignIn.tap()
        // The empty Today shows only after our API saved the account (PUT /v1/me, HomeView). Needs the API running
        // on the Mac (`pnpm dev`, which allows test users), since the Debug build calls it.
        let emptyToday = app.staticTexts["Who do you want to keep up with?"]
        XCTAssertTrue(emptyToday.waitForExistence(timeout: 20), "Signing in should land on the empty Today")
        attachScreenshot(named: "2-empty-today")
    }

    // plan.md, "UI test": test sign-in → empty Today → Settings → Delete account → the sign-in screen.
    @MainActor
    func testDeletingTheAccountGoesBackToSignIn() {
        let app = XCUIApplication()
        app.launchArguments = ["--reset-session"]
        app.launch()

        let testSignIn = app.buttons["test-sign-in-button"]
        XCTAssertTrue(testSignIn.waitForExistence(timeout: 10), "The Debug build should show the test sign-in")
        testSignIn.tap()
        XCTAssertTrue(
            app.staticTexts["Who do you want to keep up with?"].waitForExistence(timeout: 20),
            "Signing in should land on the empty Today")

        // Settings is in the drawer, behind the menu (spec 009).
        app.buttons["Menu"].firstMatch.tap()
        app.buttons["Settings"].tap()
        let deleteRow = app.buttons["Delete account"].firstMatch
        XCTAssertTrue(deleteRow.waitForExistence(timeout: 5), "Settings should show Delete account")
        deleteRow.tap()
        // DeleteAccountSheet.confirmButtonID and confirmFieldID. The button stays off until "delete" is typed (spec F1,
        // flow 4); a test user has no Apple ID, so no Apple sheet follows.
        let confirm = app.buttons["delete-account-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "The delete sheet should open")
        XCTAssertFalse(confirm.isEnabled, "Delete account should stay off until you type delete")
        let field = app.textFields["delete-account-type-delete"]
        field.tap()
        field.typeText("Delete")
        attachScreenshot(named: "3-delete-sheet")
        XCTAssertTrue(confirm.isEnabled, "Typing delete, in any letter case, should turn Delete account on")
        // The keyboard covers the sheet's buttons (spec: they stay put); its ✓ puts it away.
        field.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "✓ should put the keyboard away")
        confirm.tap()

        XCTAssertTrue(testSignIn.waitForExistence(timeout: 20), "Deleting the account should go back to sign-in")
        attachScreenshot(named: "4-signed-out")
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
