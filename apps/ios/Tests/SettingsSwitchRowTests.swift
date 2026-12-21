import NudgeUI
import SwiftUI
import Testing
import UIKit

/// The time beside a settings switch (board "Settings/notifications", Tim 2026-12-20) is iOS's own compact picker, which
/// a snapshot can't draw, so this lays the row out in a window and looks at the picker itself.
@MainActor struct SettingsSwitchRowTests {
    // Break: the picker sized to nothing in the row, so "8:00 PM" never shows and the time can't be changed (seen in
    // the simulator before this test).
    @Test func theTimeShowsBesideTheSwitch() throws {
        try Self.laidOut(isOn: true) { picker in
            #expect(picker.bounds.width >= 60)
            #expect(picker.bounds.height >= 28)
            #expect(picker.isUserInteractionEnabled && picker.alpha == 1)
        }
    }

    // The board's "one off": the time stays in place, greyed, and can't be tapped. Break: a switched-off time still
    // opening the wheel, or showing in full black with its grey box gone (iOS's own disabled look, seen in the
    // simulator).
    @Test func aSwitchedOffTimeIsGreyedAndStill() throws {
        try Self.laidOut(isOn: false) { picker in
            #expect(picker.bounds.width >= 60)
            #expect(!picker.isUserInteractionEnabled)
            #expect(picker.alpha < 1)
            #expect(picker.isEnabled)
        }
    }

    /// Lays out an Evening review row at 8 PM in a window and hands over its time picker.
    private static func laidOut(isOn: Bool, check: (UIDatePicker) -> Void) throws {
        let eight = try #require(Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: .now))
        let row = SettingsGroup {
            SettingsSwitchRow(
                "Evening review", subtitle: "Tomorrow's promises, while you can still move them",
                isOn: .constant(isOn), time: .constant(eight))
        }
        let host = UIHostingController(rootView: row.frame(width: 370))
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()
        let picker = try #require(Self.picker(in: host.view))
        check(picker)
    }

    private static func picker(in view: UIView) -> UIDatePicker? {
        if let picker = view as? UIDatePicker { return picker }
        return view.subviews.lazy.compactMap { picker(in: $0) }.first
    }
}
