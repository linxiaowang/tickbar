// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TickBar",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "TickBar", targets: ["TickBar"])
    ],
    targets: [
        .executableTarget(
            name: "TickBar",
            path: "Sources/TickBar",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Network"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "TickBarTests",
            dependencies: ["TickBar"],
            path: "Tests/TickBarTests"
        )
    ]
)
