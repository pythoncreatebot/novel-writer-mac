// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NovelWriter",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "NovelWriter",
            path: "Sources/NovelWriter"
        ),
        .testTarget(
            name: "NovelWriterTests",
            dependencies: ["NovelWriter"],
            path: "Tests/NovelWriterTests"
        ),
    ]
)
