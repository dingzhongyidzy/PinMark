// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PinMark",
    platforms: [.macOS(.v14)],
    targets: [
        // Resources holds the translations. scripts/build-pinmark.sh copies them
        // into the app, so SwiftPM leaves them alone.
        .executableTarget(name: "PinMark", path: "Sources/Tendedero", exclude: ["Resources"]),
        .testTarget(name: "PinMarkTests", dependencies: ["PinMark"])
    ]
)
