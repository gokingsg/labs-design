// swift-tools-version: 5.9
import PackageDescription

// 目标划分见 docs/19 §3。依赖只能向下：
//   LabsDesign → LabsGraphCanvas → LabsGraphCore
//   LabsDesign → LabsGraphRunner → LabsAlpha → LabsGraphCore
// LabsGraphCore 不依赖 AppKit 与网络；LabsGraphCanvas 不依赖网络与执行。
let package = Package(
    name: "LabsDesign",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "LabsGraphCore", path: "Sources/LabsGraphCore"),
        .target(name: "LabsAlpha", dependencies: ["LabsGraphCore"], path: "Sources/LabsAlpha"),
        .target(name: "LabsGraphRunner", dependencies: ["LabsGraphCore", "LabsAlpha"], path: "Sources/LabsGraphRunner"),
        .target(name: "LabsGraphCanvas", dependencies: ["LabsGraphCore"], path: "Sources/LabsGraphCanvas"),
        .executableTarget(
            name: "LabsDesign",
            dependencies: ["LabsGraphCanvas", "LabsGraphRunner"],
            path: "Sources/LabsDesign"
        ),
        .testTarget(name: "LabsGraphCoreTests", dependencies: ["LabsGraphCore"], path: "Tests/LabsGraphCoreTests"),
        .testTarget(name: "LabsAlphaTests", dependencies: ["LabsAlpha"], path: "Tests/LabsAlphaTests"),
        .testTarget(name: "LabsGraphRunnerTests", dependencies: ["LabsGraphRunner"], path: "Tests/LabsGraphRunnerTests"),
        .testTarget(name: "LabsGraphCanvasTests", dependencies: ["LabsGraphCanvas"], path: "Tests/LabsGraphCanvasTests"),
        .testTarget(name: "LabsDesignTests", dependencies: ["LabsDesign"], path: "Tests/LabsDesignTests")
    ]
)
