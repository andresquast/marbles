// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MeetScribe",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8")
    ],
    targets: [
        .target(name: "MeetScribeCore"),
        .executableTarget(
            name: "MeetScribe",
            dependencies: ["MeetScribeCore", .product(name: "FluidAudio", package: "FluidAudio")]
        ),
        .testTarget(name: "MeetScribeCoreTests", dependencies: ["MeetScribeCore"]),
    ],
    swiftLanguageModes: [.v5]
)
