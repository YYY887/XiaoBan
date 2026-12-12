// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "AiNuanBanCaregiver",
    platforms: [
        .iOS(.v17),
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
            ]
        ),
    ]
)
