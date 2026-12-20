// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NetCheck",
    platforms: [.macOS(.v13)],
    targets: [
        // Pure connectivity logic: no UI, fully unit-tested.
        .target(name: "NetCheckCore"),
        // The menu bar app.
        .executableTarget(name: "NetCheck", dependencies: ["NetCheckCore"]),
        .testTarget(name: "NetCheckCoreTests", dependencies: ["NetCheckCore"]),
        .testTarget(name: "NetCheckTests", dependencies: ["NetCheck", "NetCheckCore"]),
    ]
)
