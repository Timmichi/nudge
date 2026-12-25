import SwiftUI
import Testing
import UIKit

/// Reads and presses a screen as VoiceOver does. A UI test can't stand in for it: it also finds what's hidden from
/// VoiceOver.
@MainActor enum VoiceOver {
    /// How many tests are reading now: they run side by side, and one that's done mustn't stop another's reading.
    private static var readers = 0

    /// Shows `screen` in the test host's own scene, read by VoiceOver, while `check` runs.
    static func onScreen(_ screen: some View, _ check: (UIView) async throws -> Void) async throws {
        try readScreens(true)
        readers += 1
        defer {
            readers -= 1
            if readers == 0 { try? readScreens(false) }
        }
        let host = UIHostingController(rootView: screen)
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await check(host.view)
    }

    /// Waits for what VoiceOver reads as `label`.
    static func find(_ label: String, in view: UIView) async throws -> NSObject {
        var found: NSObject?
        for _ in 0..<50 where found == nil {
            found = elements(in: view).first { $0.accessibilityLabel == label }
            if found == nil { try await Task.sleep(for: .milliseconds(100)) }
        }
        return try #require(found, "VoiceOver should read \(label)")
    }

    /// Everything VoiceOver reads in `view`, in order.
    static func read(in view: UIView) -> [String] { elements(in: view).compactMap(\.accessibilityLabel) }

    /// SwiftUI describes a screen to VoiceOver only while something reads it. This is the switch UI tests turn on; iOS
    /// has no public one.
    private static func readScreens(_ on: Bool) throws {
        let library = try #require(dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW))
        let turn = try #require(dlsym(library, "_AXSSetAutomationEnabled"))
        unsafeBitCast(turn, to: (@convention(c) (Int32) -> Void).self)(on ? 1 : 0)
    }

    /// Everything VoiceOver can stop on inside `object`.
    private static func elements(in object: NSObject) -> [NSObject] {
        if object.isAccessibilityElement { return [object] }
        let inside = (object.accessibilityElements as? [NSObject]) ?? []
        return (inside.isEmpty ? (object as? UIView)?.subviews ?? [] : inside).flatMap(elements)
    }
}
