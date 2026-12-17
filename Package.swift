// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MonitorBlackout",
    defaultLocalization: "ru",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "BlackoutCore", targets: ["BlackoutCore"]),
        .library(name: "BlackoutSystem", targets: ["BlackoutSystem"]),
        .library(name: "BlackoutPresentation", targets: ["BlackoutPresentation"]),
        .executable(name: "Blackout", targets: ["Blackout"]),
        .executable(name: "blackoutctl", targets: ["blackoutctl"]),
        .executable(name: "BlackoutChecks", targets: ["BlackoutChecks"]),
    ],
    targets: [
        .target(
            name: "BlackoutCore",
            path: "Sources/BlackoutCore"
        ),
        .target(
            name: "BlackoutPresentation",
            dependencies: ["BlackoutCore"],
            path: "Sources/BlackoutPresentation"
        ),
        .target(
            name: "BlackoutSystem",
            dependencies: ["BlackoutCore"],
            path: "Sources/BlackoutSystem",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("IOKit"),
                .linkedFramework("Foundation"),
            ]
        ),
        .executableTarget(
            name: "Blackout",
            dependencies: ["BlackoutCore", "BlackoutSystem", "BlackoutPresentation"],
            path: "Sources/Blackout",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
            ]
        ),
        .executableTarget(
            name: "blackoutctl",
            dependencies: ["BlackoutCore", "BlackoutSystem", "BlackoutPresentation"],
            path: "Sources/blackoutctl",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Foundation"),
            ]
        ),
        .executableTarget(
            name: "BlackoutChecks",
            dependencies: ["BlackoutCore", "BlackoutSystem", "BlackoutPresentation"],
            path: "Tests/BlackoutChecks"
        ),
    ],
    swiftLanguageModes: [.v6]
)
