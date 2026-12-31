// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TouchStrip",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "TouchStrip", targets: ["TouchStrip"]),
        .library(name: "TouchStripCore", targets: ["TouchStripCore"]),
    ],
    targets: [
        // Pure logic: report parsing, calibration, coordinate mapping, gesture recognition.
        // No IOKit, no AppKit, no global state. Everything here is unit tested.
        .target(name: "TouchStripCore"),

        // The display classes of CoreGraphics that have no public header, reached by name at run
        // time. Objective-C, because Swift cannot catch the exception such a class may raise.
        .target(name: "PrivateDisplay"),

        // Thin macOS adapters: HID device access, display lookup, event injection, permissions.
        // Deliberately independent of TouchStripCore so the two can evolve separately.
        .target(name: "TouchStripKit", dependencies: ["PrivateDisplay"]),

        // The menu bar app and its command line subcommands. Wires Core and Kit together.
        .executableTarget(name: "TouchStrip", dependencies: ["TouchStripCore", "TouchStripKit"]),

        .testTarget(
            name: "TouchStripCoreTests",
            dependencies: ["TouchStripCore"],
            resources: [.copy("Fixtures")]
        ),

        // The parts of the app and the adapters that can be checked without hardware or events.
        .testTarget(name: "TouchStripTests", dependencies: ["TouchStrip", "TouchStripCore", "TouchStripKit"]),
    ],
    swiftLanguageModes: [.v5]
)
