// swift-tools-version: 5.7
import PackageDescription

let package = Package(
    name: "CloudSync",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(
            name: "CloudSync",
            targets: ["CloudSync"]
        )
    ],
    targets: [
        .executableTarget(
            name: "CloudSync",
            path: "CloudSync"
        )
    ]
)
