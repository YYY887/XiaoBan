// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "AiNuanBanFamily",
    platforms: [
        .iOS(.v16),
    ],
    products: [
        .library(
            name: "AiNuanBanFamily",
            targets: ["AiNuanBanFamily"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/livekit/client-sdk-swift.git", from: "2.0.0"),
    ],
    targets: [
        .target(
            name: "AiNuanBanFamily",
            dependencies: [
                .product(name: "LiveKit", package: "client-sdk-swift"),
            ],
            resources: [
                .process("Resources")
            ],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-ObjC"])
            ]
        ),
    ]
)
