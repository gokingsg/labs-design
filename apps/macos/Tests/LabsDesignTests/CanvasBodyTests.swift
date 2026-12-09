import AppKit
import LabsAlpha
import LabsGraphCanvas
import LabsGraphCore
import LabsGraphRunner
import SwiftUI
import XCTest
@testable import LabsDesign

@MainActor
final class CanvasBodyTests: XCTestCase {
    private var root: URL { (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() } }

    private func environment(replay: Bool = false) throws -> CanvasRunEnvironment {
        let transport = replay ? try MockAlphaTransport(directory: root.appendingPathComponent("tests/fixtures/alpha/image"))
            : MockAlphaTransport(fixtures: [:])
        let folder = root.appendingPathComponent("apps/macos/.build/pc07a-tmp/\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) } }
        let store = InMemoryCredentialStore([InMemoryCredentialStore.key(role: "generate", project: "4076"): ("wf-gen-1", .token("test"))])
        return CanvasRunEnvironment(projectId: { "4076" }, historyDirectory: folder, liveTransport: { transport },
                                    credentials: { store }, executors: StandardExecutors.all)
    }

    private func view(_ model: CanvasPageModel, size: CGSize = .init(width: 1120, height: 640)) -> GraphCanvasView {
        let canvas = GraphCanvasView(registry: NodeCatalog.standard)
        canvas.frame = CGRect(origin: .zero, size: size)
        model.attach(canvas)
        return canvas
    }

    private func node(_ id: String, _ def: String, _ x: Double, _ y: Double, height: Double? = nil) -> GraphNode {
        var value = NodeCatalog.makeNode(definitionID: def, position: CGPoint(x: x, y: y))
        value.id = id
        value.height = height
        return value
    }

    private func hosts(in view: NSView) -> [CanvasNodeBodyHost] {
        collect(view, as: CanvasNodeBodyHost.self)
    }

    private func collect<T: NSView>(_ view: NSView, as type: T.Type) -> [T] {
        if let target = view as? T { return [target] }
        return view.subviews.flatMap { collect($0, as: type) }
    }

    private func window(_ canvas: GraphCanvasView) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -4000, y: -4000), size: canvas.bounds.size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = canvas
        return window
    }

    private func settle(_ view: NSView, ms: Int = 80) async throws {
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(ms))
        view.layoutSubtreeIfNeeded()
    }

    func testEachSupportedBodyMountsAndFollowsZoomGate() throws {
        let model = CanvasPageModel(environment: try environment())
        let canvas = view(model, size: CGSize(width: 2200, height: 2000))
        let defs = (CanvasBodyFactory.kinds.union(["io.file", "io.config"])).sorted()
        let nodes = (defs + ["M3"]).enumerated().map { i, def in
            node(def, def, Double(i % 5) * 420 + 10, Double(i / 5) * 380 + 10, height: 340)
        }
        model.apply(.addNodes(nodes))
        XCTAssertEqual(Set(hosts(in: canvas).map { $0.rootView.content.id }), Set(defs))
        canvas.setZoom(0.49, anchor: canvas.bounds.origin)
        XCTAssertTrue(hosts(in: canvas).isEmpty)
        canvas.setZoom(0.5, anchor: canvas.bounds.origin)
        XCTAssertEqual(Set(hosts(in: canvas).map { $0.rootView.content.id }), Set(defs))
    }

    func testBriefNativeTypingDeleteSpaceAndUndoStayInEditor() async throws {
        let model = CanvasPageModel(environment: try environment())
        let canvas = view(model)
        let panel = window(canvas)
        defer { panel.contentView = nil }
        var brief = node("brief", "io.brief", 40, 40, height: 180)
        brief.data.params["value"] = "原始"
        model.apply(.addNodes([brief]))
        canvas.setSelection(nodes: [brief.id])
        try await settle(canvas)
        let host = try XCTUnwrap(hosts(in: canvas).first)
        let editor = try XCTUnwrap(collect(host, as: NSTextView.self).first)
        XCTAssertTrue(panel.makeFirstResponder(editor))
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        func key(_ string: String, code: UInt16, flags: NSEvent.ModifierFlags = []) throws {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, characters: string, charactersIgnoringModifiers: string,
                isARepeat: false, keyCode: code))
            panel.sendEvent(event)
        }
        try key("a", code: 0)
        try key("b", code: 11)
        try key("\u{7F}", code: 51)
        try key(" ", code: 49)
        try key("c", code: 8)
        XCTAssertEqual(editor.string, "原始a c")
        XCTAssertEqual(canvas.selectedNodeIDs, [brief.id])
        XCTAssertEqual(canvas.viewport, Viewport())
        XCTAssertEqual(model.document.nodes.first?.data.params["value"], "原始", "输入期间不逐字写命令")
        try await settle(canvas, ms: 370)
        XCTAssertEqual(model.document.nodes.first?.data.params["value"], "原始a c")
        for (character, code): (String, UInt16) in [("z", 6), ("c", 8), ("v", 9)] {
            let shortcut = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, characters: character, charactersIgnoringModifiers: character,
                isARepeat: false, keyCode: code))
            _ = canvas.performKeyEquivalent(with: shortcut)
        }
        XCTAssertEqual(model.document.nodes.count, 1)
        XCTAssertEqual(model.document.nodes.first?.data.params["value"], "原始a c", "文本聚焦时不撤销画布")
        _ = panel.makeFirstResponder(canvas)
        model.undo()
        try await settle(canvas)
        XCTAssertEqual(editor.string, "原始")
        model.undo()
        XCTAssertTrue(model.document.nodes.isEmpty, "仅一条文档撤销步骤")
    }

    func testDebounceFlushAndExternalEditAreOrdered() async throws {
        let model = CanvasPageModel(environment: try environment())
        let brief = node("brief", "io.brief", 0, 0)
        model.apply(.addNodes([brief]))
        let field = CanvasBodyEdits.Field(id: brief.id, key: "value")
        model.bodyEdits.change(field, to: "连续")
        model.bodyEdits.change(field, to: "连续文字")
        model.updateParams(brief.id, patch: ["value": "属性栏输入"])
        model.bodyEdits.flush()
        XCTAssertEqual(model.bodyEdits.current(field), "属性栏输入")
        model.bodyEdits.change(field, to: "失焦提交")
        model.bodyEdits.flush(field)
        XCTAssertEqual(model.bodyEdits.current(field), "失焦提交")
        model.undo()
        XCTAssertEqual(model.bodyEdits.current(field), "属性栏输入")
    }

    func testReplayChainAndEvidence() async throws {
        let model = CanvasPageModel(environment: try environment(replay: true))
        let canvas = view(model)
        let panel = window(canvas)
        panel.orderFrontRegardless()
        panel.makeKey()
        defer { panel.orderOut(nil); panel.contentView = nil }
        var brief = node("brief", "io.brief", 40, 40, height: 176)
        brief.data.params["value"] = "2026 年会主视觉，主题「同行」。"
        var m1 = node("m1", "M1", 330, 40, height: 420)
        m1.width = 366
        var output = node("out", "io.output", 762, 40, height: 420)
        output.width = 320
        model.apply(.batch([.addNodes([brief, m1, output]),
          .connect(GraphEdge(id: "e1", source: "brief", sourceHandle: "text", target: "m1", targetHandle: "brief")),
          .connect(GraphEdge(id: "e2", source: "m1", sourceHandle: "candidates", target: "out", targetHandle: "result"))]))
        try await settle(canvas)
        try snapshot(canvas, "01-三节点-未运行")
        let m1Host = try XCTUnwrap(hosts(in: canvas).first { $0.rootView.content.id == "m1" })
        let body = m1Host.rootView.content
        XCTAssertEqual(body.generateTitle, "生成本节点")
        canvas.setSelection(nodes: [brief.id])
        let y = m1Host.isFlipped ? m1Host.bounds.maxY - Labs.controlHeight / 2 : m1Host.bounds.minY + Labs.controlHeight / 2
        let button = CGPoint(x: m1Host.bounds.maxX - 58, y: y)
        let point = m1Host.convert(button, to: canvas.superview)
        let hit = try XCTUnwrap(canvas.hitTest(point))
        XCTAssertTrue(hit === m1Host || hit.isDescendant(of: m1Host), "生成按钮命中留在节点体，不落回画布拖拽处理")
        let location = m1Host.convert(button, to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            panel.sendEvent(event)
        }
        XCTAssertEqual(canvas.selectedNodeIDs, [brief.id], "按下生成按钮不触发框选或节点切换")
        XCTAssertEqual(model.runs.activity, .node("m1"))
        XCTAssertTrue(body.active)
        try snapshot(canvas, "02-三节点-运行中")
        for _ in 0..<500 where model.runs.isRunning { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(model.runs.isRunning)
        let result = try XCTUnwrap(body.visibleOutput)
        XCTAssertEqual(result.status, .review)
        XCTAssertEqual(CanvasBodyResult.badge(result), "模拟")
        let candidates = CanvasBodyResult(result.result).candidates
        XCTAssertEqual(candidates.count, 2)
        let terminal = try XCTUnwrap(hosts(in: canvas).first { $0.rootView.content.id == "out" }).rootView.content
        XCTAssertEqual(terminal.visibleOutput?.mock, true)
        XCTAssertEqual(CanvasBodyResult(terminal.visibleOutput?.result).candidates.count, candidates.count)
        try await settle(canvas, ms: 350)
        try snapshot(canvas, "03-三节点-回放结果")
        XCTAssertEqual(model.document.nodes.first { $0.id == "m1" }?.height, 420, "结果面板不写入额外的撤销步骤")
        model.selectBodyCandidate("m1", index: 1)
        XCTAssertEqual(body.params["selectedCand"], .number(1))
        model.selectBodyCandidate("m1", index: nil)
        XCTAssertNil(body.params["selectedCand"])
        model.deriveBodyNode(from: "m1", candidate: 1)
        let derived = try XCTUnwrap(model.document.nodes.last)
        XCTAssertEqual(derived.data.defId, "M2")
        // PC12 实测修正：派生节点放在源节点（宽 366）右侧 60，不再与源节点重叠。
        XCTAssertEqual(derived.position, CGPoint(x: 756, y: 40))
        XCTAssertEqual(derived.data.params, [:])
        let edge = try XCTUnwrap(model.document.edges.last)
        XCTAssertEqual(edge.source, "m1")
        XCTAssertEqual(edge.sourceHandle, "candidates")
        XCTAssertEqual(edge.target, derived.id)
        XCTAssertEqual(edge.targetHandle, "image")
        XCTAssertEqual(body.params["selectedCand"], .number(1))
        model.undo()
        XCTAssertEqual(model.document.nodes.count, 3)
        XCTAssertNil(body.params["selectedCand"])
    }

    func testImagesAreDownsampledAndOnlyLocalHistoryIsResolved() async throws {
        let history = try environment().historyDirectory
        let loader = CanvasBodyImageLoader()
        let source = CanvasBodyPicture.Source.bundled("styles/png/Activity/Ballon.Activity.Decoration.Front_1.00.png")
        let decoded = await loader.image(source, history: history, pixels: 32)
        let thumb = try XCTUnwrap(decoded)
        XCTAssertEqual(max(thumb.width, thumb.height), 32)
        XCTAssertNil(CanvasBodyImageLoader.historyFile("/api/history/a/%2E%2E%2F..%2Fsecret.png", history: history))
        XCTAssertNil(CanvasBodyImageLoader.historyFile("/api/file/123", history: history))
        XCTAssertNil(CanvasBodyImageLoader.historyFile("https://example.com/image.png", history: history))
        XCTAssertEqual(CanvasBodyImageLoader.historyFile("/api/history/run/image.png", history: history)?.lastPathComponent, "image.png")
    }

    func testRefineAndFusionEvidence() async throws {
        let model = CanvasPageModel(environment: try environment())
        let canvas = view(model, size: CGSize(width: 860, height: 620))
        let panel = window(canvas)
        defer { panel.contentView = nil }
        var m2 = node("m2", "M2", 40, 40, height: 340)
        m2.data.params["instruction"] = "保留主体构图，将标题移至画面左上。"
        var fusion = node("fusion", "image.fusion", 40, 40, height: 500)
        fusion.data.params["instruction"] = "将人物放在右侧，统一柔和光照。"
        model.apply(.addNodes([m2]))
        try await settle(canvas)
        try snapshot(canvas, "04-M2-修改指令")
        model.apply(.batch([.removeNodes([m2.id]), .addNodes([fusion])]))
        try await settle(canvas)
        try snapshot(canvas, "05-融合-前景与背景")
    }

    func testHundredNodesPanTiming() async throws {
        let model = CanvasPageModel(environment: try environment())
        let canvas = view(model, size: CGSize(width: 1280, height: 800))
        let panel = window(canvas)
        defer { panel.contentView = nil }
        var nodes: [GraphNode] = []
        for i in 0..<100 {
            let x = Double(i % 10 * 300 + 24), y = Double(i / 10 * 200 + 24)
            let def = i % 2 == 0 ? "io.brief" : "M1"
            nodes.append(node("n\(i)", def, x, y, height: 156))
        }
        let edges = stride(from: 0, to: nodes.count, by: 2).map { i in
            GraphCommand.connect(GraphEdge(id: "p\(i)", source: "n\(i)", sourceHandle: "text", target: "n\(i + 1)", targetHandle: "brief"))
        }
        XCTAssertTrue(model.apply(.batch([.addNodes(nodes)] + edges)))
        try await settle(canvas)
        var count = hosts(in: canvas).count
        var turnover = 0
        var previous = Set(hosts(in: canvas).map { $0.rootView.content.id })
        let bitmap = try XCTUnwrap(canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds))
        var samples: [(Double, Double)] = []
        for frame in 0..<130 {
            let forward = frame % 40 < 20
            let start = DispatchTime.now().uptimeNanoseconds
            canvas.pan(by: CGPoint(x: forward ? -68 : 68, y: forward ? -32 : 32))
            canvas.layoutSubtreeIfNeeded()
            let mounted = DispatchTime.now().uptimeNanoseconds
            canvas.cacheDisplay(in: canvas.bounds, to: bitmap)
            let end = DispatchTime.now().uptimeNanoseconds
            let visible = Set(hosts(in: canvas).map { $0.rootView.content.id })
            count = max(count, visible.count)
            turnover += visible.symmetricDifference(previous).count
            previous = visible
            if frame >= 10 { samples.append((Double(mounted - start) / 1e6, Double(end - start) / 1e6)) }
        }
        XCTAssertGreaterThan(turnover, 100)
        XCTAssertLessThan(count, 100)
        func stats(_ values: [Double]) -> String {
            let ordered = values.sorted()
            return String(format: "平均 %.3f ms，P95 %.3f ms，最大 %.3f ms", values.reduce(0, +) / Double(values.count),
                          ordered[Int(ceil(Double(values.count) * 0.95)) - 1], ordered.last ?? 0)
        }
        print("PC07a 100 节点，至多挂载 \(count)，挂卸变更 \(turnover)；更新+布局：\(stats(samples.map(\.0)))；含离屏绘制：\(stats(samples.map(\.1)))")
        if let directory = evidenceDirectory {
            var csv = "frame,pan_layout_ms,with_bitmap_ms\n"
            for (i, sample) in samples.enumerated() { csv += "\(i + 1),\(sample.0),\(sample.1)\n" }
            try csv.write(to: directory.appendingPathComponent("逐帧性能.csv"), atomically: true, encoding: .utf8)
        }
    }

    private var evidenceDirectory: URL? {
        ProcessInfo.processInfo.environment["LABS_PC07A_EVIDENCE"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private func snapshot(_ canvas: GraphCanvasView, _ name: String) throws {
        guard let evidenceDirectory else { return }
        XCTAssertEqual(canvas.viewport.zoom, 1)
        canvas.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds))
        canvas.cacheDisplay(in: canvas.bounds, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try png.write(to: evidenceDirectory.appendingPathComponent("\(name).png"))
    }
}
