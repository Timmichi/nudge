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
        // The pill's names sit in the strip's top half, its photos in the bottom half. The bottom half differs (photos
        // or none): the strip really drew. The top half matches, but for faint glass shading (under 0.02% of it); a
        // name that dips changes over 1% of it.
        let photos = empty.differing(full, from: 0.5, to: 1)
        let names = empty.differing(full, from: 0, to: 0.5)
        #expect(photos > 0.001, "\(photos) of the photos' half differs")
        #expect(names < 0.002, "\(names) of the names' half differs")
    }

    /// The strip on its own, Sat picked or Today, drawn in a window as on a phone.
    private func pixels(faces: [StripFace], picked: Bool) -> Pixels? {
        let strip = DayStrip(
            todayFaces: [], done: 0, total: 0, days: [StripDay(id: "sat", name: "Sat", faces: faces)],
            selected: picked ? 1 : 0
        )
        .frame(width: 400)
        let host = UIHostingController(rootView: strip)
        // No safe area: the window's would push the strip down and cut its bottom off.
        host.safeAreaRegions = []
        // As tall as the strip itself, so its halves are where the names and the photos are.
        let size = host.sizeThatFits(in: CGSize(width: 400, height: 400))
        // The test host's own scene, as the app's screens have.
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return nil }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = host
        window.isHidden = false
        host.view.frame = window.bounds
        host.view.layoutIfNeeded()
        // Drawn from the layers themselves, not from the screen: it never waits on the simulator's render server, which
        // can stall on a busy CI runner.
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { context in
            window.layer.render(in: context.cgContext)
        }
        window.isHidden = true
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

    /// The share of pixels, between two shares of the height (top down), that clearly differ from another image's:
    /// a channel apart by more than an eighth of its range.
    func differing(_ other: Pixels, from top: Double, to bottom: Double) -> Double {
        let first = Int(Double(height) * top) * width * 4
        let last = Int(Double(height) * bottom) * width * 4
        var count = 0
        for pixel in stride(from: first, to: last, by: 4) {
            let apart = (0..<4).contains { abs(Int(bytes[pixel + $0]) - Int(other.bytes[pixel + $0])) > 32 }
            if apart { count += 1 }
        }
        return Double(count) / Double(max((last - first) / 4, 1))
    }
}
