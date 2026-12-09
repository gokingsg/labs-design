import AppKit
@testable import LabsGraphCanvas
import LabsGraphCore
import XCTest
@testable import LabsDesign

@MainActor
final class PC14TidyLayoutTests: XCTestCase {
    @MainActor private final class Recorder: @preconcurrency GraphCanvasDelegate {
        let model: CanvasPageModel
        var commands: [GraphCommand] = []
        init(_ model: CanvasPageModel) { self.model = model }
        func canvas(_ view: GraphCanvasView, apply command: GraphCommand) {
            commands.append(command)
            model.canvas(view, apply: command)
        }
        func canvas(_ view: GraphCanvasView, viewportChanged viewport: Viewport) {
            model.canvas(view, viewportChanged: viewport)
        }
    }

    private func node(_ id: String, _ type: String, _ x: CGFloat, _ y: CGFloat) -> GraphNode {
        var node = NodeCatalog.makeNode(definitionID: type, position: CGPoint(x: x, y: y))
        node.id = id
        return node
    }

    private func makeModel() -> CanvasPageModel {
        var environment = CanvasRunEnvironment.inert()
        let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        environment.historyDirectory = package.appendingPathComponent(".build/pc14-tmp/history", isDirectory: true)
        return CanvasPageModel(environment: environment, dataDirectory: nil)
    }

    private func fixture() -> (CanvasPageModel, GraphCanvasView, Recorder) {
        let model = makeModel()
        model.replaceDraft(GraphDocument(nodes: [node("a", "io.image", 550, 100), node("b", "io.image", 260, 200),
                                                 node("c", "image.fusion", 0, 0)], edges: [
            GraphEdge(id: "1", source: "a", sourceHandle: "image", target: "c", targetHandle: "background"),
            GraphEdge(id: "2", source: "b", sourceHandle: "image", target: "c", targetHandle: "foreground")
        ]))
        let canvas = GraphCanvasView(registry: NodeCatalog.standard)
        canvas.setFrameSize(CGSize(width: 1000, height: 600))
        model.attach(canvas)
        let recorder = Recorder(model)
        canvas.delegate = recorder
        return (model, canvas, recorder)
    }

    func testWholeGraphMovesOnceUsesActualHeightFitsAndUndoesOnce() async throws {
        let (model, canvas, recorder) = fixture()
        let before = model.document
        canvas.contentHeights = ["a": 410, "b": 160]
        let actual = canvas.frame(of: before.nodes[0]).height
        XCTAssertGreaterThan(actual, 410)
        model.tidyLayout(selectionOnly: false)
        XCTAssertEqual(recorder.commands.count, 1)
        guard case .moveNodes(let positions) = try XCTUnwrap(recorder.commands.first) else {
            return XCTFail("应只发一个移动命令")
        }
        XCTAssertEqual(positions.count, 3)
        let after = model.document.nodes
        XCTAssertEqual(after[1].position.y - after[0].position.y - actual, canvas.theme.tidyRowGap)
        XCTAssertEqual(after[0].position.x, after[1].position.x)
        XCTAssertGreaterThan(after[2].position.x, after[0].position.x)
        XCTAssertEqual(model.document.edges, before.edges)
        XCTAssertTrue(canvas.bounds.contains(canvas.viewRect(fromCanvas: canvas.scene.nodeBounds)))
        XCTAssertEqual(model.document.viewport, canvas.viewport)
        model.undo()
        XCTAssertEqual(model.document.nodes, before.nodes)
        XCTAssertTrue(model.canRedo)
    }

    func testSelectedNodesOnlyAndUnchangedLayoutDoesNotSendCommand() async throws {
        let (model, canvas, recorder) = fixture()
        let before = model.document.nodes
        model.select(["a"])
        model.tidyLayout(selectionOnly: true)
        XCTAssertTrue(recorder.commands.isEmpty)
        model.select(["a", "c"])
        let window = NSWindow(contentRect: canvas.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = canvas
        let frame = try XCTUnwrap(canvas.scene.nodeByID["a"]).frame
        let location = canvas.convert(canvas.viewPoint(fromCanvas: CGPoint(x: frame.midX, y: frame.midY)), to: nil)
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: .rightMouseDown, location: location,
            modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1))
        let menu = try XCTUnwrap(canvas.menu(for: event))
        let item = try XCTUnwrap(menu.item(withTitle: "整理所选节点"))
        XCTAssertTrue(item.isEnabled)
        XCTAssertTrue(NSApplication.shared.sendAction(try XCTUnwrap(item.action), to: item.target, from: item))
        XCTAssertEqual(model.document.nodes[1], before[1])
        guard case .moveNodes(let positions) = try XCTUnwrap(recorder.commands.first) else {
            return XCTFail("应只发一个移动命令")
        }
        XCTAssertTrue(Set(positions.keys).isSubset(of: ["a", "c"]))
        XCTAssertEqual(canvas.selectedNodeIDs, ["a", "c"])
        let after = model.document
        model.tidyLayout(selectionOnly: true)
        XCTAssertEqual(recorder.commands.count, 1)
        XCTAssertEqual(model.document, after)
    }

    func testRunningDisablesNodeMenuAndBlocksToolbarAction() async throws {
        let (model, canvas, recorder) = fixture()
        model.select(["a", "c"])
        let before = model.document
        let run = try XCTUnwrap(model.runs.simulate(model.document))
        XCTAssertTrue(model.runs.isRunning)
        // 工具栏用活动态，节点状态尚未同步时也不能执行。
        model.tidyLayout(selectionOnly: true)
        XCTAssertTrue(recorder.commands.isEmpty)
        canvas.runState = ["a": .running]
        let item = try XCTUnwrap(canvas.nodeMenu(for: XCTUnwrap(canvas.scene.nodeByID["a"])).item(withTitle: "整理所选节点"))
        XCTAssertFalse(item.isEnabled)
        XCTAssertEqual(item.toolTip, "运行中不可整理布局")
        canvas.tidyLayout(selectionOnly: true)
        XCTAssertTrue(recorder.commands.isEmpty)
        XCTAssertEqual(model.document, before)
        model.runs.cancel()
        await run.value
    }

    func testTidyApplies100Nodes150EdgesWithin50Milliseconds() async {
        let model = makeModel()
        var nodes: [GraphNode] = []
        var edges: [GraphEdge] = []
        for i in 0..<100 {
            nodes.append(node(String(i), "M2.finish", CGFloat(i * 47 % 1300), CGFloat(i * 73 % 800)))
            for step in [10, 11] where (step == 10 && i < 90) || (step == 11 && i < 60) {
                edges.append(GraphEdge(id: "\(i)-\(step)", source: String(i), sourceHandle: "image",
                                       target: String(i + step), targetHandle: "image"))
            }
        }
        XCTAssertEqual(edges.count, 150)
        model.replaceDraft(GraphDocument(nodes: nodes, edges: edges))
        let canvas = GraphCanvasView(registry: NodeCatalog.standard)
        canvas.setFrameSize(CGSize(width: 1000, height: 600))
        model.attach(canvas)
        let clock = ContinuousClock()
        let start = clock.now
        model.tidyLayout(selectionOnly: false)
        let elapsed = start.duration(to: clock.now)
        print("PC14 100 节点、150 连线，含命令与场景更新：\(elapsed)")
        XCTAssertLessThan(elapsed, .milliseconds(50))
        XCTAssertNotEqual(model.document.nodes, nodes)
        XCTAssertEqual(model.document.edges, edges)
    }

    func testOffscreenBeforeAndAfterSnapshots() async throws {
        let model = makeModel()
        let fusion = try XCTUnwrap(GraphTemplates.template("labs-fusion")).makeDocument()
        let presentation = try XCTUnwrap(GraphTemplates.template("labs-presentation")).makeDocument()
        var nodes = fusion.nodes + presentation.nodes
        XCTAssertTrue((8...10).contains(nodes.count))
        let messy: [(CGFloat, CGFloat)] = [(120, 460), (560, 630), (1300, 40), (190, 150), (900, 330),
                                          (1410, 650), (480, 70), (975, 690), (640, 340)]
        XCTAssertEqual(nodes.count, messy.count)
        for (i, point) in zip(nodes.indices, messy) { nodes[i].position = CGPoint(x: point.0, y: point.1) }
        model.replaceDraft(GraphDocument(nodes: nodes, edges: fusion.edges + presentation.edges))
        _ = NSApplication.shared
        let canvas = GraphCanvasView(registry: NodeCatalog.standard)
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 1500, height: 900),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = canvas
        model.attach(canvas)
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        canvas.zoomToFit()
        try await snapshot(canvas, named: "整理前.png")
        model.tidyLayout(selectionOnly: false)
        XCTAssertNotEqual(model.document.nodes, nodes)
        XCTAssertEqual(model.document.edges.count, fusion.edges.count + presentation.edges.count)
        try await snapshot(canvas, named: "整理后.png")
    }

    private func snapshot(_ canvas: GraphCanvasView, named name: String) async throws {
        try await Task.sleep(for: .milliseconds(120))
        canvas.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds))
        canvas.cacheDisplay(in: canvas.bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        if let path = ProcessInfo.processInfo.environment["LABS_PC14_SNAPSHOTS"] {
            try data.write(to: URL(fileURLWithPath: path).appendingPathComponent(name), options: .atomic)
        }
    }
}
