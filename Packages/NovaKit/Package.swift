// swift-tools-version: 6.0
import PackageDescription

// NovaKit holds everything that isn't UI: face state, command routing,
// the tool allowlist, model backends. Keeping it UI-free lets `swift test`
// cover it quickly, locally and in CI.
let package = Package(
    name: "NovaKit",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "NovaKit", targets: ["NovaKit"]),
    ],
    targets: [
        .target(name: "NovaKit"),
        .testTarget(name: "NovaKitTests", dependencies: ["NovaKit"]),
    ]
)
