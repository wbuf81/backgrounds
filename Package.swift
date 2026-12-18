// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Backgrounds",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "Backgrounds", targets: ["Backgrounds"])],
    targets: [
        .target(name: "BackgroundsCore"),
        .executableTarget(name: "Backgrounds", dependencies: ["BackgroundsCore"]),
        .testTarget(name: "BackgroundsCoreTests", dependencies: ["BackgroundsCore"],
                    resources: [.copy("Fixtures")]),
    ]
)
