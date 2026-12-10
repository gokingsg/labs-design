// swift-tools-version: 5.9
import PackageDescription

// 目标划分见 docs/19 §3。依赖只能向下：
//   LabsDesign → LabsGraphCanvas → LabsGraphCore
//   LabsDesign → LabsGraphRunner → LabsAlpha → LabsGraphCore
//   LabsDesign → LabsProjectStore → LabsGraphCore（docs/20：项目文件夹与素材，只用 Foundation）
//   LabsDesign → LabsCalendarCore（docs/21：工作日历排期、存储与布局，只用 Foundation）
// LabsGraphCore 不依赖 AppKit 与网络；LabsGraphCanvas 不依赖网络与执行。
let package = Package(
    name: "LabsDesign",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "LabsGraphCore", path: "Sources/LabsGraphCore"),
        .target(name: "LabsAlpha", dependencies: ["LabsGraphCore"], path: "Sources/LabsAlpha"),
        // 资源（D4）：插画、风格、版式 JSON 放在 Resources/ 下，整目录拷贝。
        // 打包后的 .app 里 Bundle.module 找不到资源包，读取须走 Bundle.main.resourceURL 优先的查找（见 docs/dispatch/PC09.md）。
        .target(name: "LabsGraphRunner", dependencies: ["LabsGraphCore", "LabsAlpha"], path: "Sources/LabsGraphRunner",
                resources: [.copy("Resources")]),
        .target(name: "LabsGraphCanvas", dependencies: ["LabsGraphCore"], path: "Sources/LabsGraphCanvas"),
        .target(name: "LabsProjectStore", dependencies: ["LabsGraphCore"], path: "Sources/LabsProjectStore"),
        .target(name: "LabsCalendarCore", path: "Sources/LabsCalendarCore"),
        .executableTarget(
            name: "LabsDesign",
            dependencies: ["LabsGraphCanvas", "LabsGraphRunner", "LabsProjectStore", "LabsCalendarCore"],
            path: "Sources/LabsDesign"
        ),
        .testTarget(name: "LabsGraphCoreTests", dependencies: ["LabsGraphCore"], path: "Tests/LabsGraphCoreTests"),
        .testTarget(name: "LabsAlphaTests", dependencies: ["LabsAlpha"], path: "Tests/LabsAlphaTests"),
        .testTarget(name: "LabsGraphRunnerTests", dependencies: ["LabsGraphRunner"], path: "Tests/LabsGraphRunnerTests"),
        .testTarget(name: "LabsGraphCanvasTests", dependencies: ["LabsGraphCanvas"], path: "Tests/LabsGraphCanvasTests"),
        .testTarget(name: "LabsProjectStoreTests", dependencies: ["LabsProjectStore"], path: "Tests/LabsProjectStoreTests"),
        .testTarget(name: "LabsCalendarCoreTests", dependencies: ["LabsCalendarCore"], path: "Tests/LabsCalendarCoreTests"),
        .testTarget(name: "LabsDesignTests", dependencies: ["LabsDesign"], path: "Tests/LabsDesignTests")
    ]
)
