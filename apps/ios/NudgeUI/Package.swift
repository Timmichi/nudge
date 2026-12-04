// swift-tools-version: 6.2
// NudgeUI: the design tokens and components every Nudge screen is built from (spec Q28, CLAUDE.md "UI components").
import PackageDescription

let package = Package(
    name: "NudgeUI",
    platforms: [.iOS(.v26)],
    products: [.library(name: "NudgeUI", targets: ["NudgeUI"])],
    targets: [
        .target(
            name: "NudgeUI",
            resources: [.process("Resources")],
            swiftSettings: [.treatAllWarnings(as: .error)]
        )
    ]
)
