// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "AiNuanBanFamily",
    platforms: [
        .iOS(.v17),
    ],
    products: [
        .library(
            name: "AiNuanBanFamily",
            targets: ["AiNuanBanFamily"]
        ),
    ],
    targets: [
        .target(
            name: "AiNuanBanFamily",
            resources: [
                .process("Resources")
            ]
        ),
    ]
)
