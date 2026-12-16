import NudgeUI
import SwiftUI
import Testing
import UIKit

/// Snapshot tests lock each approved component's look (CLAUDE.md, "UI components"): a picture of its states, rendered
/// off screen at a fixed width and scale, compared with the approved one in `Tests/Snapshots`. A failing snapshot is a
/// design change: it needs Tim's OK, never a re-record to get green. To record one, delete its picture and run the
/// test once; it writes the picture and fails, so a recording never passes unseen.
///
/// What a snapshot can't see: SwiftUI draws only its own views off screen, so text fields, the time wheel, menus and
/// the sheet's Liquid Glass aren't in it. Those are in the PR's simulator screenshots.
@MainActor
struct NudgeUISnapshotTests {
    /// The promise card's grouped rows and fields (board "Exploring · one-tap promise and the promise sheet").
    /// Break: a row drawing its own box inside the group again, the lines between rows going, the open row losing its
    /// wash or "Done ⌃", or the locked day turning back to ink.
    @Test(arguments: [ColorScheme.light, .dark])
    func fieldGroup(_ scheme: ColorScheme) throws {
        try assertSnapshot(FieldGroupStates(), named: "field-group-\(scheme == .dark ? "dark" : "light")", scheme)
    }

    /// Renders `view` 354 points wide (the sheet's content on a 402-point iPhone) at 2x, on the sheet's background, at
    /// the default text size whatever the simulator's is set to.
    private func assertSnapshot(
        _ view: some View, named name: String, _ scheme: ColorScheme, filePath: String = #filePath
    ) throws {
        let renderer = ImageRenderer(
            content: view.frame(width: 354).padding(NudgeSheetSpace.side).background(NudgeColor.background)
                .environment(\.colorScheme, scheme).environment(\.dynamicTypeSize, .large))
        renderer.scale = 2
        let image = try #require(renderer.uiImage?.pngData(), "\(name) didn't render")
        let url = URL(fileURLWithPath: filePath).deletingLastPathComponent()
            .appendingPathComponent("Snapshots/\(name).png")
        guard let approved = try? Data(contentsOf: url) else {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try image.write(to: url)
            Issue.record("Recorded \(name).png: look at it, then run again")
            return
        }
        let difference = try #require(Self.difference(image, approved), "\(name) changed size")
        if difference > 0.001 {
            let failed = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).png")
            try? image.write(to: failed)
            Issue.record(
                "\(name) looks different (\(difference * 100)% of its pixels); the new picture: \(failed.path)")
        }
    }

    /// The share of pixels that differ by more than a hair (edge smoothing), or nil when the sizes differ.
    private static func difference(_ one: Data, _ other: Data) -> Double? {
        guard let a = pixels(one), let b = pixels(other), a.width == b.width, a.height == b.height else { return nil }
        var differing = 0
        for start in stride(from: 0, to: a.bytes.count, by: 4)
        where (0..<4).contains(where: { abs(Int(a.bytes[start + $0]) - Int(b.bytes[start + $0])) > 8 }) {
            differing += 1
        }
        return Double(differing) / Double(a.width * a.height)
    }

    /// A PNG's size and its pixels as RGBA bytes.
    private static func pixels(_ png: Data) -> (width: Int, height: Int, bytes: [UInt8])? {
        guard let image = UIImage(data: png)?.cgImage else { return nil }
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? (width, height, bytes) : nil
    }
}
