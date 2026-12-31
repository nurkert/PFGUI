// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PFGUI",
    platforms: [.macOS(.v26)],
    targets: [
        // Model, pf rule generation and system scripts. No UI, fully testable.
        .target(name: "PFKit"),
        .executableTarget(name: "PFGUI", dependencies: ["PFKit"]),
        // Checks the scripts against the real firewall. Must run as root: `make selftest`.
        .executableTarget(name: "pfgui-selftest", dependencies: ["PFKit"], path: "Sources/SelfTest"),
        .testTarget(name: "PFKitTests", dependencies: ["PFKit"]),
        .testTarget(name: "PFGUITests", dependencies: ["PFGUI", "PFKit"]),
    ]
)
