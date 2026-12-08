// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LabsDesign",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "LabsDesign",
            path: "Sources/LabsDesign"
        ),
        .testTarget(name: "LabsDesignTests", dependencies: ["LabsDesign"], path: "Tests/LabsDesignTests")
    ]
)
