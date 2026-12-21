import NudgeUI
import SwiftUI
import Testing
import UIKit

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
