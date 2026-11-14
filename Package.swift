// swift-tools-version:5.9
import PackageDescription

// The app is still assembled into Wokyintosh.app by "Build Wokyintosh.command";
// SwiftPM compiles the code and runs the tests.
//
// - WokyintoshCore: pure logic with no AppKit/WebKit dependency (usage
//   pricing, transcript parsing, browser targets, URL helpers). Unit-tested.
// - Wokyintosh: the macOS app (AppKit, WebKit, CoreAudio, AppleScript).
let package = Package(
    name: "Wokyintosh",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Wokyintosh", targets: ["Wokyintosh"])
    ],
    targets: [
        .target(
            name: "WokyintoshCore",
            path: "Wokyintosh/Core"
        ),
        .executableTarget(
            name: "Wokyintosh",
            dependencies: ["WokyintoshCore"],
            path: "Wokyintosh",
            exclude: [
                "Core",
                "Resources",
                "Assets.xcassets",
                "Info.plist",
                "Wokyintosh.entitlements"
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("WebKit"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("CoreAudio"),
                .linkedLibrary("sqlite3")
            ]
        ),
        .testTarget(
            name: "WokyintoshCoreTests",
            dependencies: ["WokyintoshCore"],
            path: "Tests/WokyintoshCoreTests"
        )
    ]
)
