import NudgeUI
import SwiftUI
import Testing
import UIKit

@testable import Nudge

/// A sheet as tall as what's on it (spec "Every sheet uses one frame"): it follows its content up and back down.
@MainActor
struct SheetFitTests {
    @Observable final class Opened {
        var extra = false
    }

    /// A fitted sheet with a block that opens in it, as the time wheel opens in a promise's card.
    private struct Sample: View {
        let opened: Opened

        var body: some View {
            NudgeSheet(title: "Basketball with Sam") {
                NudgeField("Time") { Text("6 PM") }
                if opened.extra { Color.clear.frame(height: 200) }
            } footer: {
                NudgeButton("Already showed up", systemImage: "checkmark") {}
            }
        }
    }

    // Break: a fitted sheet that only grows. The time wheel closed, the promise's sheet stayed as tall as it was with the
    // wheel open, and a swipe up no longer showed Details (the promise sheet journey on #763).
    @Test func aFittedSheetShrinksBackWhenWhatOpenedInItCloses() async throws {
        let opened = Opened()
        let host = UIHostingController(
            rootView: Color.clear.nudgeSheet(isPresented: .constant(true)) { Sample(opened: opened) })
        // The test host's own scene, as the app's screens have.
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            host.dismiss(animated: false)
            window.isHidden = true
        }

        let start = try await sheetTop(host)
        opened.extra = true
        let grown = try await sheetTop(host)
        #expect(grown < start - 150, "The sheet should grow by what opened in it")
        opened.extra = false
        let closed = try await sheetTop(host)
        #expect(abs(closed - start) < 2, "The sheet should shrink back to where it opened, not stay at \(closed)")
    }

    // Break: "Did you text Leo?" at full height and mostly empty after a look at Messages, whose keyboard iOS also tells
    // Nudge about.
    @Test func aKeyboardInAnotherAppLeavesTheSheetAsTallAsItWas() async throws {
        let host = UIHostingController(
            rootView: Color.clear.nudgeSheet(isPresented: .constant(true)) { Sample(opened: Opened()) })
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            host.dismiss(animated: false)
            window.isHidden = true
        }

        let start = try await sheetTop(host)
        let screen = window.bounds
        NotificationCenter.default.post(
            name: UIResponder.keyboardWillShowNotification, object: nil,
            userInfo: [
                UIResponder.keyboardIsLocalUserInfoKey: false,
                UIResponder.keyboardFrameEndUserInfoKey: CGRect(
                    x: 0, y: screen.height - 300, width: screen.width, height: 300),
            ])
        let after = try await sheetTop(host)
        #expect(abs(after - start) < 2, "The sheet should stay where it was, not move to \(after)")
    }

    // Break: a sheet with more on it than the screen has room for offers its own height and full height, which end up in
    // the same place. A swipe down moved it from one to the other, so it sprang back and never closed. And one that
    // offers full height alone: iOS draws it edge to edge, where every sheet opens floating.
    @Test(arguments: [200, 2000] as [CGFloat])
    func aSheetOffersItsOwnHeightAndFullHeight(content: CGFloat) async throws {
        let heights = try await heightsOffered {
            NudgeSheet(title: "Your streak") {
                Color.clear.frame(height: content)
            } footer: {
                EmptyView()
            }
        }
        #expect(heights.count == 2, "Offered: \(heights)")
        #expect(Set(heights).count == heights.count, "Two of these are the same place: \(heights)")
    }

    // Break: the same place twice, on a real page. The streak and stars page is taller than an iPhone 13 mini at the
    // usual text size, and than an iPhone 18 Pro with large text.
    @Test(arguments: [DynamicTypeSize.large, .xxxLarge])
    func theStreakAndStarsPageNeverOffersTheSamePlaceTwice(_ size: DynamicTypeSize) async throws {
        let api = APIClient.make(
            config: appConfig(apiBaseURL: "https://api.example.com"),
            transport: StubTransport(json: StreakAndStarsTests.streakAndStars), accessToken: { realToken })
        // Without this the sheet would show its short "couldn't load" and pass.
        try #require(await StreakRead.load(from: api, today: "2026-12-23") != nil)
        try #require(await StarsRead.load(from: api) != nil)
        let heights = try await heightsOffered {
            StreakAndStarsSheet(api: api, today: "2026-12-23").environment(\.dynamicTypeSize, size)
        }
        #expect(Set(heights).count == heights.count, "Two of these are the same place: \(heights)")
    }

    /// The heights a sheet offers once it has settled, none taller than this screen has room for.
    private func heightsOffered(@ViewBuilder by sheet: @escaping () -> some View) async throws -> [CGFloat] {
        let host = UIHostingController(rootView: Color.clear.nudgeSheet(isPresented: .constant(true)) { sheet() })
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            host.dismiss(animated: false)
            window.isHidden = true
        }
        _ = try await sheetTop(host)
        let presented = try #require(host.presentedViewController?.sheetPresentationController)
        let room = Room(window: window)
        return presented.detents.compactMap { $0.resolvedValue(in: room) }.map { min($0, room.maximumDetentValue) }
    }

    /// The screen between its safe areas: the most a sheet can take.
    private final class Room: NSObject, UISheetPresentationControllerDetentResolutionContext {
        let containerTraitCollection: UITraitCollection
        let maximumDetentValue: CGFloat

        init(window: UIWindow) {
            containerTraitCollection = window.traitCollection
            maximumDetentValue = window.bounds.height - window.safeAreaInsets.top - window.safeAreaInsets.bottom
        }
    }

    /// Where the presented sheet's top edge is on screen, once it has stopped moving.
    private func sheetTop(_ host: UIViewController) async throws -> CGFloat {
        var last = CGFloat.nan
        var still = 0
        for _ in 0..<50 {
            try await Task.sleep(for: .milliseconds(100))
            guard let sheet = host.presentedViewController?.view else { continue }
            let top = sheet.convert(sheet.bounds, to: nil).minY
            still = abs(top - last) < 0.5 ? still + 1 : 0
            last = top
            if still == 5 { return top }
        }
        throw SheetDidntSettle()
    }

    private struct SheetDidntSettle: Error {}
}
