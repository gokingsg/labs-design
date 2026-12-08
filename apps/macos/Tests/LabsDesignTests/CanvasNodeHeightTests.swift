import AppKit
import LabsAlpha
import LabsGraphCanvas
import LabsGraphCore
import LabsGraphRunner
import SwiftUI
import XCTest
@testable import LabsDesign

/// 集成（2026-12-08，PC07a 合入后）：节点高度由节点体内容决定，用户可以直接在节点上输入，
/// 不再被默认 120 点压成「展开」紧凑态；高度不写文档、不进撤销。
@MainActor
final class CanvasNodeHeightTests: XCTestCase {
    private var root: URL { (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() } }

    private func replay() throws -> CanvasRunEnvironment {
        let transport = try MockAlphaTransport(directory: root.appendingPathComponent("tests/fixtures/alpha/image"))
        let folder = root.appendingPathComponent("apps/macos/.build/integration-tmp/heights-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let store = InMemoryCredentialStore([InMemoryCredentialStore.key(role: "generate", project: "4076"): ("wf-gen-1", .token("test"))])
        return CanvasRunEnvironment(projectId: { "4076" }, historyDirectory: folder, liveTransport: { transport },
                                    credentials: { store }, executors: StandardExecutors.all)
    }

    private func canvas(_ model: CanvasPageModel) -> GraphCanvasView {
        let view = GraphCanvasView(registry: NodeCatalog.standard)
        view.frame = CGRect(x: 0, y: 0, width: 1280, height: 800)
        model.attach(view)
        return view
    }

    /// 设置 LABS_PC12_EVIDENCE 时输出 100% 离屏截图（默认尺寸节点，不预置高度）。
    private func snapshot(_ view: GraphCanvasView, _ name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["LABS_PC12_EVIDENCE"] else { return }
        let panel = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: view.bounds.width, height: view.bounds.height),
                             styleMask: [.borderless], backing: .buffered, defer: false)
        panel.contentView = view
        defer { panel.contentView = nil }
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        view.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }

    private func settle() async throws {
        for _ in 0..<3 { try await Task.sleep(for: .milliseconds(20)) }
    }

    /// 与 CanvasScene 的节点体区域一致：去掉标题区、上边距、端口行与下边距。
    private func bodyHeight(_ view: GraphCanvasView, _ node: GraphNode) -> CGFloat {
        let def = NodeCatalog.standard.definition(node.data.defId)
        let rows = CGFloat(max(def?.inputs.count ?? 0, def?.outputs.count ?? 0))
        let t = view.theme
        return view.frame(of: node).height - t.headerHeight - t.contentTop - rows * t.portRowHeight - t.footerInset
    }

    private func node(_ id: String, _ def: String, x: Double) -> GraphNode {
        var value = NodeCatalog.makeNode(definitionID: def, position: CGPoint(x: x, y: 0))
        value.id = id
        return value
    }

    func testDefaultNodesFitTheirBodiesInsteadOfCompactState() async throws {
        let model = CanvasPageModel(environment: try replay())
        let view = canvas(model)
        let kinds = CanvasBodyFactory.kinds.sorted()
        model.apply(.addNodes(kinds.enumerated().map { node("n\($0.offset)", $0.element, x: Double($0.offset) * 400) }))
        try await settle()
        var report: [String] = []
        for current in model.document.nodes {
            XCTAssertNil(current.height, "高度不写文档")
            let frame = view.frame(of: current)
            report.append("\(current.data.defId)=\(Int(frame.height))")
            XCTAssertLessThanOrEqual(frame.height, CanvasBodyHeights.limit)
            if CanvasNodeBody.textKinds.contains(current.data.defId) {
                XCTAssertGreaterThanOrEqual(bodyHeight(view, current), Labs.listRowHeight, "Brief 至少显示三行输入框")
            } else if current.data.defId != "io.output" {
                XCTAssertGreaterThanOrEqual(bodyHeight(view, current), CanvasNodeBody.compactThreshold,
                                            "\(current.data.defId) 节点体不应落入紧凑态")
            }
        }
        print("节点自然高度：", report.joined(separator: " "))
        XCTAssertFalse(model.canRedo)
        let before = model.bodyHeights.measurements
        model.updateBodyHeights()
        XCTAssertEqual(model.bodyHeights.measurements, before, "内容未变时不重复测量")
    }

    func testResultGrowsNodeWithoutTouchingDocumentOrUndo() async throws {
        let model = CanvasPageModel(environment: try replay())
        let view = canvas(model)
        var brief = node("b", "io.brief", x: 0)
        brief.data.params["value"] = "2026 年会主视觉，主题「同行」。"
        var output = node("o", "io.output", x: 640)
        output.position.y = 0
        model.apply(.batch([.addNodes([brief, node("m1", "M1", x: 320), output]),
                            .connect(GraphEdge(id: "e", source: "b", sourceHandle: "text", target: "m1", targetHandle: "brief")),
                            .connect(GraphEdge(id: "e2", source: "m1", sourceHandle: "candidates", target: "o", targetHandle: "result"))]))
        try await settle()
        let idle = view.frame(of: try XCTUnwrap(model.document.nodes.first { $0.id == "m1" })).height
        try snapshot(view, "节点默认尺寸-未运行")
        model.runNode("m1")
        for _ in 0..<500 where model.runs.isRunning { try await Task.sleep(for: .milliseconds(10)) }
        try await settle()
        let m1 = try XCTUnwrap(model.document.nodes.first { $0.id == "m1" })
        XCTAssertNil(m1.height, "结果撑高只影响布局")
        XCTAssertGreaterThan(view.frame(of: m1).height, idle, "候选图出现后节点随内容增高")
        try snapshot(view, "节点默认尺寸-回放结果")
        // 撤销只撤回运行结果的参数写回，不涉及尺寸。
        model.undo()
        XCTAssertNil(model.document.nodes.first { $0.id == "m1" }?.data.params["value"])
        XCTAssertNil(model.document.nodes.first { $0.id == "m1" }?.height)
    }

    func testExplicitHeightWins() async throws {
        let model = CanvasPageModel()
        let view = canvas(model)
        var sized = node("s", "M1", x: 0)
        sized.height = 176
        model.apply(.addNodes([sized, node("free", "M1", x: 400)]))
        try await settle()
        XCTAssertEqual(view.frame(of: try XCTUnwrap(model.document.nodes.first { $0.id == "s" })).height, 176,
                       "用户拖过尺寸的节点保持尺寸，内容超出时滚动")
        XCTAssertNil(view.contentHeights["s"])
        XCTAssertNotNil(view.contentHeights["free"])
    }
}
