import AppKit
import LabsAlpha
import LabsGraphCanvas
import LabsGraphCore
import LabsGraphRunner
import SwiftUI
import XCTest
@testable import LabsDesign

/// PC12：整窗离屏快照（侧栏 + 专业画布页），与 RootView 同一布局，只把画布模型换成注入回放环境的实例。
/// 设置 LABS_PC12_EVIDENCE=<目录> 时写出 PNG；不读取用户数据目录、不联网、不启动 .app。
@MainActor
final class PC12ShellSnapshotTests: XCTestCase {
    private static let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }

    private static func canvasView(in view: NSView) -> GraphCanvasView? {
        if let canvas = view as? GraphCanvasView { return canvas }
        return view.subviews.lazy.compactMap { canvasView(in: $0) }.first
    }

    func testCanvasPageWithSidebarSnapshot() async throws {
        let root = CanvasDataDirectory.testScratch.appendingPathComponent("pc12-shell-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let alpha = try MockAlphaTransport(directory: Self.repo.appendingPathComponent("tests/fixtures/alpha/image"))
        let credentials = InMemoryCredentialStore([InMemoryCredentialStore.key(role: "generate", project: "4076"): ("wf-gen-1", .token("test"))])
        let environment = CanvasRunEnvironment(projectId: { "4076" }, historyDirectory: root.appendingPathComponent("history", isDirectory: true),
                                               liveTransport: { alpha }, credentials: { credentials }, executors: StandardExecutors.all)
        let canvas = CanvasPageModel(environment: environment, dataDirectory: root, jobs: CanvasJobs(root: root))
        let project = Project(id: "pc12", name: "年会主视觉（示例）", brief: "", style: "editorial", updatedAt: nil, sectionCount: 0,
                              websiteVersion: 0, nodeCount: 3, edgeCount: 2, isSample: true)
        let store = WorkspaceStore(projects: [project])
        let app = AppModel()
        app.route = .canvas

        let view = HStack(spacing: 0) {
            SidebarView()
            Rectangle().fill(Labs.hairline).frame(width: Labs.hairlineWidth)
            CanvasPage(model: canvas).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Labs.paper)
        .environmentObject(store)
        .environmentObject(app)
        .environment(\.colorScheme, .light)
        .environment(\.locale, Locale(identifier: "zh_CN"))

        let size = CGSize(width: 1600, height: 960)
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(300))

        var brief = NodeCatalog.makeNode(definitionID: "io.brief", position: CGPoint(x: 0, y: 0))
        brief.id = "brief"
        brief.data.params["value"] = "2026 年会主视觉，主题「同行」，云海与晨光，为活动标题留出空间。"
        var m1 = NodeCatalog.makeNode(definitionID: "M1", position: CGPoint(x: 420, y: 0))
        m1.id = "m1"
        var output = NodeCatalog.makeNode(definitionID: "io.output", position: CGPoint(x: 900, y: 0))
        output.id = "out"
        XCTAssertTrue(canvas.apply(.batch([
            .addNodes([brief, m1, output]),
            .connect(GraphEdge(id: "e1", source: "brief", sourceHandle: "text", target: "m1", targetHandle: "brief")),
            .connect(GraphEdge(id: "e2", source: "m1", sourceHandle: "candidates", target: "out", targetHandle: "result")),
        ])))
        canvas.runNode("m1")
        for _ in 0..<500 where canvas.runs.isRunning { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(canvas.runs.outputs["m1"]?.mock, true, "回放结果必须标模拟")
        canvas.select(["m1"])
        try await Task.sleep(for: .milliseconds(300))
        host.layoutSubtreeIfNeeded()
        Self.canvasView(in: host)?.zoomToFit()
        try await Task.sleep(for: .milliseconds(600))
        host.layoutSubtreeIfNeeded()

        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        XCTAssertEqual(bitmap.size.width, size.width)
        if let folder = ProcessInfo.processInfo.environment["LABS_PC12_EVIDENCE"] {
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("整窗-专业画布.png"), options: .atomic)
        }
    }
}
