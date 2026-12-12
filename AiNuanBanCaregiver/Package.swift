// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "AiNuanBanCaregiver",
    platforms: [
        .iOS(.v16),
    ],
    products: [
        .library(
            name: "AiNuanBanCaregiver",
            targets: ["AiNuanBanCaregiver"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/livekit/client-sdk-swift.git", from: "2.0.0"),
    ],
    targets: [
        .target(
            name: "AiNuanBanCaregiver",
            dependencies: [
                .product(name: "LiveKit", package: "client-sdk-swift"),
            ],
            resources: [
                .process("Resources")
            ],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-weak_framework", "-Xlinker", "SwiftUI", "-Xlinker", "-ObjC"])
            ]
        ),
    ]
)
