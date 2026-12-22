// swift-tools-version: 5.9
import PackageDescription

// C-v2: a separately named policy. The frozen C-v1 snapshot in ../AttentionReplay is untouched.
let package = Package(
    name: "AttentionPolicyV2",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [
        .library(name: "AttentionPolicyV2Core", targets: ["AttentionPolicyV2Core"])
    ],
    targets: [
        .target(name: "AttentionPolicyV2Core"),
        .testTarget(name: "AttentionPolicyV2Tests", dependencies: ["AttentionPolicyV2Core"])
    ]
)
