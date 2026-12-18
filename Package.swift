// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "JavelinCore",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [.library(name: "JavelinCore", targets: ["JavelinCore"])],
    targets: [
        .target(name: "JavelinCore", path: "Device", exclude: ["HIDSession.swift"]),
        .testTarget(name: "CoreTests", dependencies: ["JavelinCore"], path: "Tests")
    ]
)
