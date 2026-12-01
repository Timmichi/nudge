// swift-tools-version:6.0
// Pins Apple's swift-openapi-generator for scripts/gen-swift-client.sh. Not part of the app.
import PackageDescription

let package = Package(
    name: "OpenAPIGeneratorTool",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/apple/swift-openapi-generator", exact: "1.14.4"),
    ]
)
