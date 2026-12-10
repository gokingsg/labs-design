import AppKit
import LabsGraphCanvas
import LabsGraphCore
import XCTest
@testable import LabsDesign
@testable import LabsGraphCanvas

/// 用户实测（2026-12-09）：运行节点或添加节点时节点体像被拉伸、内容停在旧状态，过一会儿才恢复。
@MainActor
final class PC12BodyRefreshTests: XCTestCase {
    private func setup() -> (CanvasPageModel, GraphCanvasView) {
        let folder = CanvasDataDirectory.testScratch.appendingPathComponent("pc12-refresh-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let model = CanvasPageModel(environment: .inert(), dataDirectory: folder)
        let view = GraphCanvasView(registry: NodeCatalog.standard)
        view.frame = CGRect(x: 0, y: 0, width: 1280, height: 800)
        model.attach(view)
        return (model, view)
    }

    /// 运行一个节点只应重测它自己，不应因全局运行状态变化把整张图都离屏排版一遍（每个约 15 ms，主线程）。
    func testRunningOneNodeRemeasuresOnlyThatNode() throws {
        let (model, view) = setup()
        for (i, kind) in ["io.brief", "M1", "M2", "io.image", "io.style", "design.rationale", "image.fusion", "M1"].enumerated() {
            XCTAssertTrue(model.dropNode(kind, atViewPoint: CGPoint(x: 40 + Double(i) * 140, y: 60)))
        }
        let heights = CanvasBodyHeights()
        _ = heights.heights(for: model, inset: view.theme.contentInset)
        let cold = heights.measurements
        let target = try XCTUnwrap(model.document.nodes.first { $0.data.defId == "io.style" }).id
        model.generateFromBody(target)
        _ = heights.heights(for: model, inset: view.theme.contentInset)
        XCTAssertLessThanOrEqual(heights.measurements - cold, 1, "只有正在运行的节点需要重测")
    }

    /// 节点体重新挂载后，尺寸先变、内容后到时旧内容贴左上角，不被拉伸。
    func testRemountedBodyKeepsTopLeftPlacement() throws {
        let (model, view) = setup()
        XCTAssertTrue(model.dropNode("prompt.creative", atViewPoint: CGPoint(x: 200, y: 200)))
        let id = try XCTUnwrap(model.document.nodes.first).id
        view.updateBodyViews()
        XCTAssertNotNil(view.bodies[id])
        view.reloadBodyViews()
        view.removeBody(for: id)
        let host = try XCTUnwrap(view.bodies[id] ?? { view.updateBodyViews(); return view.bodies[id] }())
        XCTAssertEqual(host.layerContentsPlacement, .topLeft)
        XCTAssertEqual(host.body.layerContentsPlacement, .topLeft)
    }

    /// 参考 SwiftFlow / React Flow：屏上节点体回报自己的自然高度，画布直接用它，不再离屏另排一份。
    func testMountedBodyReportsRenderedHeightInsteadOfOffscreenMeasure() async throws {
        let (model, view) = setup()
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 1280, height: 800),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        defer { window.contentView = nil }
        XCTAssertTrue(model.dropNode("prompt.creative", atViewPoint: CGPoint(x: 300, y: 200)))
        let id = try XCTUnwrap(model.document.nodes.first).id
        func settle() async throws {
            for _ in 0..<6 { try await Task.sleep(for: .milliseconds(50)); view.layoutSubtreeIfNeeded(); view.updateBodyViews() }
        }
        try await settle()
        let reported = try XCTUnwrap(model.bodyHeights.renderedHeight(id), "挂载后应回报屏上高度")
        XCTAssertGreaterThan(reported, CanvasNodeBody.compactThreshold)
        let before = model.bodyHeights.measurements
        model.updateBodyHeights()
        XCTAssertEqual(model.bodyHeights.measurements, before, "有屏上高度时不应再离屏测量")
        XCTAssertEqual(view.contentHeights[id], reported)

        // 运行结果出现（带较长说明）时，屏上回报随之更新，节点跟着变高——用户实测：结果出现后节点不刷新。
        model.runs.restoreStoredOutputs([id: NodeOutput(status: .done, notes: String(repeating: "本次 KV 围绕年夜饭背后的协作展开。", count: 12),
                                                        mock: true, result: .string("结果"))])
        try await settle()
        let grown = try XCTUnwrap(model.bodyHeights.renderedHeight(id))
        XCTAssertGreaterThan(grown, reported, "结果出现后节点应变高")
        XCTAssertEqual(view.contentHeights[id], grown)

        // 用户实测（2026-12-09）：缩放时节点反复卸载、挂载，卸载就丢屏上高度，节点高度来回变、内容闪动。
        // 卸载（缩小到快照）后保留屏上高度，节点不变高也不重新离屏测量。
        let measured = model.bodyHeights.measurements
        view.removeBody(for: id)
        try await Task.sleep(for: .milliseconds(100))
        model.updateBodyHeights()
        XCTAssertEqual(model.bodyHeights.renderedHeight(id), grown, "卸载后保留屏上高度")
        XCTAssertEqual(view.contentHeights[id], grown, "卸载后节点高度不变")
        XCTAssertEqual(model.bodyHeights.measurements, measured)

        // 卸载期间内容变了：旧高度作废，回到离屏测量。
        model.runs.restoreStoredOutputs([:])
        model.updateBodyHeights()
        XCTAssertNil(model.bodyHeights.renderedHeight(id), "排版输入变了，旧的屏上高度作废")
        XCTAssertNotEqual(view.contentHeights[id], grown, "回到无结果时的离屏高度（可能直接命中最初的测量缓存）")
    }

    /// 缩小状态下运行：节点体一直挂载，运行状态变化直接反映在可操作的节点上（用户决定 2026-12-10）。
    func testZoomedOutBodyStaysMountedAcrossRunState() async throws {
        let (model, view) = setup()
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 1280, height: 800),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        defer { window.contentView = nil }
        XCTAssertTrue(model.dropNode("prompt.creative", atViewPoint: CGPoint(x: 300, y: 200)))
        let id = try XCTUnwrap(model.document.nodes.first).id
        view.setZoom(0.4, anchor: nil)
        view.updateBodyViews()
        let host = try XCTUnwrap(view.bodies[id], "缩小到 50% 以下仍挂载节点体")
        view.runState = [id: .running]
        view.runState = [:]
        XCTAssertTrue(view.bodies[id] === host, "运行状态变化不重建节点体")
    }

    /// 用户录屏（2026-12-09）：插画风格节点选「手动选取」后，静止不动也在不停跳动。
    /// 元素网格是懒加载的，总高度是随可见区域变化的估算值；节点按屏上高度定尺寸，二者互相牵动。
    func testManualStyleNodeHeightSettles() async throws {
        let (model, view) = setup()
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 1280, height: 800),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        defer { window.contentView = nil }
        XCTAssertTrue(model.dropNode("io.style", atViewPoint: CGPoint(x: 300, y: 120)))
        let id = try XCTUnwrap(model.document.nodes.first).id
        model.updateParams(id, patch: ["mode": .string("manual"), "limit": .number(1)])
        view.setZoom(0.6, anchor: nil)
        view.updateBodyViews()
        var heights: [CGFloat] = []
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(100)); view.layoutSubtreeIfNeeded(); view.updateBodyViews()
            if let height = view.contentHeights[id] { heights.append(height) }
        }
        let tail = Array(heights.suffix(20))
        XCTAssertEqual(Set(tail).count, 1, "静止时节点高度应稳定，实际 \(tail)")
        XCTAssertLessThan(tail.last ?? .infinity, CanvasBodyHeights.limit, "元素网格不应把节点撑到上限")
        // 修复前网格在节点里的高度为 0（一个元素也看不到）；固定高度后应占出完整的元素框。
        // 与同一节点的「AI 按需求检索」（没有网格）比较。
        model.updateParams(id, patch: ["mode": .string("auto")])
        for _ in 0..<15 { try await Task.sleep(for: .milliseconds(100)); view.layoutSubtreeIfNeeded(); view.updateBodyViews() }
        let auto = try XCTUnwrap(view.contentHeights[id])
        XCTAssertGreaterThanOrEqual((tail.last ?? 0) - auto, CanvasBodyReferenceForm.choicesHeight, "手动选取时应显示元素网格")
    }

    /// 用户第二段录屏（2026-12-09）：缩小时插画风格节点在「矮 → 高 → 高但下半截空白」之间循环。
    /// 现在缩小时也是屏上节点体，静止时高度应稳定。
    func testZoomedOutManualStyleHeightSettles() async throws {
        let (model, view) = setup()
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 1280, height: 800),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        defer { window.contentView = nil }
        XCTAssertTrue(model.dropNode("io.style", atViewPoint: CGPoint(x: 300, y: 120)))
        let id = try XCTUnwrap(model.document.nodes.first).id
        model.updateParams(id, patch: ["mode": .string("manual"), "limit": .number(1)])
        view.setZoom(0.3, anchor: nil)
        view.updateBodyViews()
        var heights: [CGFloat] = []
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(100)); view.layoutSubtreeIfNeeded(); view.updateBodyViews()
            if let height = view.contentHeights[id], heights.last != height { heights.append(height) }
        }
        XCTAssertNotNil(view.bodies[id], "缩小时节点体也挂载")
        XCTAssertLessThanOrEqual(heights.count, 3, "静止时节点高度不应来回变：\(heights)")
    }
}
