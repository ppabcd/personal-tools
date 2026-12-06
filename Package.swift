// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "PersonalTools",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "PersonalTools",
            path: "Sources/PersonalTools"
        ),
        .testTarget(
            name: "PersonalToolsTests",
            dependencies: ["PersonalTools"],
            path: "Tests/PersonalToolsTests"
        ),
    ]
)
