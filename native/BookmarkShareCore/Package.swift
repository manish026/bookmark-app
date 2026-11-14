// swift-tools-version: 5.9
// Pure-Swift logic shared by the iOS/macOS Share Extensions and the Runner
// apps. No Firebase or UIKit/AppKit dependency so it is fully unit testable
// with `swift test`.

import PackageDescription

let package = Package(
    name: "BookmarkShareCore",
    platforms: [
        .iOS("15.0"),
        .macOS("12.0"),
    ],
    products: [
        .library(name: "BookmarkShareCore", targets: ["BookmarkShareCore"]),
    ],
    targets: [
        .target(name: "BookmarkShareCore"),
        .testTarget(
            name: "BookmarkShareCoreTests",
            dependencies: ["BookmarkShareCore"]
        ),
    ]
)
