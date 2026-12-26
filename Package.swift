// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotchDrawer",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "NotchDrawerCore",
            targets: ["NotchDrawerCore"]
        ),
        .executable(
            name: "NotchDrawer",
            targets: ["NotchDrawer"]
        ),
        .executable(
            name: "NotchDrawerCoreTests",
            targets: ["NotchDrawerCoreTests"]
        )
    ],
    targets: [
        .target(
            name: "NotchDrawerCore",
            path: "Sources/NotchDrawerCore"
        ),
        .executableTarget(
            name: "NotchDrawer",
            dependencies: ["NotchDrawerCore"],
            path: "Sources/NotchDrawerApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("QuickLookUI"),
                .linkedFramework("QuickLookThumbnailing"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .executableTarget(
            name: "NotchDrawerCoreTests",
            dependencies: ["NotchDrawerCore"],
            path: "Tests/NotchDrawerCoreTests"
        )
    ]
)
