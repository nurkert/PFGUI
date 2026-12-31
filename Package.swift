// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PFGUI",
    platforms: [.macOS(.v26)],
    targets: [
        // Model, pf rule generation and system scripts. No UI, fully testable.
        .target(name: "PFKit"),
        .executableTarget(name: "PFGUI", dependencies: ["PFKit"]),
        .testTarget(name: "PFKitTests", dependencies: ["PFKit"]),
    ]
)
