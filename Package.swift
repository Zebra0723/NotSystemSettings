// swift-tools-version:5.9
import PackageDescription

// NSSCore is Foundation-only, so it (and its tests) build on macOS and Linux.
// The SwiftUI app + MenuBarExtra target is macOS-only.
var products: [Product] = [.library(name: "NSSCore", targets: ["NSSCore"])]
var targets: [Target] = [
    .target(name: "NSSCore", path: "Sources/NSSCore"),
    .testTarget(name: "NSSCoreTests", dependencies: ["NSSCore"], path: "Tests/NSSCoreTests"),
]

#if os(macOS)
products.append(.executable(name: "NotSystemSettings", targets: ["NotSystemSettings"]))
targets.append(.executableTarget(name: "NotSystemSettings", dependencies: ["NSSCore"], path: "Sources/NotSystemSettings"))
#endif

let package = Package(
    name: "NotSystemSettings",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
