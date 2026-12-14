import NudgeUI
import SwiftUI
import Testing
import UIKit

/// The day strip on a day with nobody on it (spec F3, Q25).
@MainActor
struct DayStripTests {
    /// Tim, 2026-12-13: every day's name sits at the top of its pill, at the same height, whether or not anyone is on
    /// that day, picked or not. Break: the photo row collapsing for a day with nobody on it centres the name in the
    /// pill (a dip), and the pills' top halves (where the names are) differ.
    @Test(arguments: [true, false])
    func anEmptyDaysNameSitsWhereAFullDaysDoes(picked: Bool) throws {
        let empty = try #require(pixels(faces: [], picked: picked))
        let full = try #require(pixels(faces: [StripFace(name: "Sam")], picked: picked))
        #expect(empty.width == full.width && empty.height == full.height)
        // The bottom half differs (photos or none): the strip really drew.
        #expect(empty.rows(from: 0.55, to: 1) != full.rows(from: 0.55, to: 1))
        #expect(empty.rows(from: 0, to: 0.45) == full.rows(from: 0, to: 0.45))
    }

    /// The strip on its own, Sat picked or Today, drawn in a window as on a phone.
    private func pixels(faces: [StripFace], picked: Bool) -> Pixels? {
        let strip = DayStrip(
            todayFaces: [], done: 0, total: 0, days: [StripDay(id: "sat", name: "Sat", faces: faces)],
            selected: picked ? 1 : 0
        )
        .frame(width: 400, height: 90)
        let host = UIHostingController(rootView: strip)
        // The test host's own scene, as the app's screens have.
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return nil }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 400, height: 90)
        window.rootViewController = host
        window.isHidden = false
        host.view.frame = window.bounds
        host.view.layoutIfNeeded()
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            host.view.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        return image.cgImage.flatMap(Pixels.init)
    }
}

/// An image's RGBA bytes, row by row.
private struct Pixels {
    let width: Int
    let height: Int
    let bytes: [UInt8]

    init?(_ image: CGImage) {
        width = image.width
        height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard drawn else { return nil }
        self.bytes = bytes
    }

    /// The rows from one share of the height to another, top down.
    func rows(from top: Double, to bottom: Double) -> ArraySlice<UInt8> {
        let first = Int(Double(height) * top)
        let last = Int(Double(height) * bottom)
        return bytes[(first * width * 4)..<(last * width * 4)]
    }
}
