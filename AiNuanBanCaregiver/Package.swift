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
    targets: [
        .target(
            name: "AiNuanBanCaregiver",
            resources: [
                .process("Resources")
            ],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-weak_framework", "-Xlinker", "SwiftUI"])
            ]
        ),
    ]
)
