// swift-tools-version: 5.9
import PackageDescription

// 目标划分见 docs/19 §3。依赖只能向下：
//   LabsDesign → LabsGraphCanvas → LabsGraphCore
//   LabsDesign → LabsGraphRunner → LabsAlpha → LabsGraphCore
//   LabsDesign → LabsProjectStore → LabsGraphCore（docs/20：项目文件夹与素材，只用 Foundation）
//   LabsDesign → LabsCalendarCore（docs/21：工作日历排期、存储与布局，只用 Foundation）
//   LabsDesign → LabsWebCapture（docs/23：网页抓取与 Figma 交付，Foundation + WebKit + Network，不依赖其它 Labs 模块与界面）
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
        // 资源：序列化与页面稳定脚本、Figma 导入插件（docs/23 §3），整目录拷贝；读取同样优先 Bundle.main.resourceURL。
        .target(name: "LabsWebCapture", path: "Sources/LabsWebCapture", resources: [.copy("Resources")]),
        // 网站画布（docs/22）：Core 为模型、模板、编辑与校验（资源为 53 套风格 styles.json），Render 生成站点 HTML/CSS；均只用 Foundation。
        .target(name: "LabsWebsiteCore", path: "Sources/LabsWebsiteCore", resources: [.copy("Resources")]),
        .target(name: "LabsWebsiteRender", dependencies: ["LabsWebsiteCore"], path: "Sources/LabsWebsiteRender"),
        .executableTarget(
            name: "LabsDesign",
            dependencies: ["LabsGraphCanvas", "LabsGraphRunner", "LabsProjectStore", "LabsCalendarCore", "LabsWebCapture",
                           "LabsWebsiteCore", "LabsWebsiteRender"],
            path: "Sources/LabsDesign"
        ),
        .testTarget(name: "LabsGraphCoreTests", dependencies: ["LabsGraphCore"], path: "Tests/LabsGraphCoreTests"),
        .testTarget(name: "LabsAlphaTests", dependencies: ["LabsAlpha"], path: "Tests/LabsAlphaTests"),
        .testTarget(name: "LabsGraphRunnerTests", dependencies: ["LabsGraphRunner"], path: "Tests/LabsGraphRunnerTests"),
        .testTarget(name: "LabsGraphCanvasTests", dependencies: ["LabsGraphCanvas"], path: "Tests/LabsGraphCanvasTests"),
        .testTarget(name: "LabsProjectStoreTests", dependencies: ["LabsProjectStore"], path: "Tests/LabsProjectStoreTests"),
        .testTarget(name: "LabsCalendarCoreTests", dependencies: ["LabsCalendarCore"], path: "Tests/LabsCalendarCoreTests"),
        .testTarget(name: "LabsWebCaptureTests", dependencies: ["LabsWebCapture"], path: "Tests/LabsWebCaptureTests"),
        .testTarget(name: "LabsWebsiteCoreTests", dependencies: ["LabsWebsiteCore"], path: "Tests/LabsWebsiteCoreTests"),
        .testTarget(name: "LabsWebsiteRenderTests", dependencies: ["LabsWebsiteRender"], path: "Tests/LabsWebsiteRenderTests"),
        .testTarget(name: "LabsDesignTests", dependencies: ["LabsDesign"], path: "Tests/LabsDesignTests")
    ]
)
