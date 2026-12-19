// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AttentionReplay",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [
        .library(name: "AttentionReplayCore", targets: ["AttentionReplayCore"]),
        .executable(name: "attention-replay", targets: ["AttentionReplayCLI"])
    ],
    targets: [
        .target(name: "AttentionReplayCore"),
        .executableTarget(name: "AttentionReplayCLI", dependencies: ["AttentionReplayCore"]),
        .testTarget(name: "AttentionReplayTests", dependencies: ["AttentionReplayCore"])
    ]
)
