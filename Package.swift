// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "DoubaoTranslate",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "DoubaoTranslate", targets: ["DoubaoTranslate"])
    ],
    targets: [
        .target(
            name: "DoubaoTranslateCore"
        ),
        .executableTarget(
            name: "DoubaoTranslate",
            dependencies: ["DoubaoTranslateCore"],
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "DoubaoTranslateCoreTests",
            dependencies: ["DoubaoTranslateCore"]
        )
    ]
)
