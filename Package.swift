// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NotSystemSettings",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "NotSystemSettings", targets: ["NotSystemSettings"]),
        .library(name: "NSSCore", targets: ["NSSCore"]),
    ],
    targets: [
        // Pure logic: Foundation only, compiles on macOS and Linux so tests run anywhere.
        .target(name: "NSSCore", path: "Sources/NSSCore"),
        // The SwiftUI app + MenuBarExtra (macOS only).
        .executableTarget(
            name: "NotSystemSettings",
            dependencies: ["NSSCore"],
            path: "Sources/NotSystemSettings"
        ),
        .testTarget(name: "NSSCoreTests", dependencies: ["NSSCore"], path: "Tests/NSSCoreTests"),
    ]
)
