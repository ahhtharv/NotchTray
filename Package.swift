// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotchTray",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "NotchTrayCore",
            targets: ["NotchTrayCore"]
        ),
        .executable(
            name: "NotchTray",
            targets: ["NotchTray"]
        ),
        .executable(
            name: "NotchTrayCoreTests",
            targets: ["NotchTrayCoreTests"]
        )
    ],
    targets: [
        .target(
            name: "NotchTrayCore",
            path: "Sources/NotchTrayCore"
        ),
        .executableTarget(
            name: "NotchTray",
            dependencies: ["NotchTrayCore"],
            path: "Sources/NotchTrayApp",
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
            name: "NotchTrayCoreTests",
            dependencies: ["NotchTrayCore"],
            path: "Tests/NotchTrayCoreTests"
        )
    ]
)
