// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "AiNuanBanElder",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(
            name: "AiNuanBanElder",
            targets: ["AiNuanBanElder"]
        ),
    ],
    targets: [
        .target(
            name: "AiNuanBanElder",
            resources: [
                .process("Resources")
            ]
        ),
    ]
)
