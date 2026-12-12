// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "AiNuanBanElder",
    platforms: [
        .iOS(.v16),
    ],
    products: [
        .library(
            name: "AiNuanBanElder",
            targets: ["AiNuanBanElder"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/livekit/client-sdk-swift.git", from: "2.0.0"),
    ],
    targets: [
        .target(
            name: "AiNuanBanElder",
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
