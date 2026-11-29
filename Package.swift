// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CozySceneStudio",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "CozySceneStudio",
            targets: ["CozySceneStudio"]
        )
    ],
    targets: [
        .executableTarget(
            name: "CozySceneStudio",
            resources: [
                .process("Resources")
            ]
        )
    ]
)
