import AppKit
import XCTest
import LabsGraphCore
@testable import LabsGraphCanvas

@MainActor
final class CanvasInteractionTests: XCTestCase {
    private final class Recorder: GraphCanvasDelegate {
        var selections: [Set<String>] = []
        var viewports: [Viewport] = []
        var requested: [String] = []
        var supplied: [String: NSView] = [:]
        var missing: Set<String> = []
        func canvas(_ view: GraphCanvasView, apply command: GraphCommand) { XCTFail("PC02 不应发编辑命令") }
        func canvas(_ view: GraphCanvasView, selectionChanged ids: Set<String>) { selections.append(ids) }
        func canvas(_ view: GraphCanvasView, viewportChanged viewport: Viewport) { viewports.append(viewport) }
        func canvas(_ view: GraphCanvasView, bodyViewFor node: GraphNode) -> NSView? {
            requested.append(node.id)
            guard !missing.contains(node.id) else { return nil }
            // 代理签名沿用 PC00；实际调用总在 AppKit 主线程。
            let body = MainActor.assumeIsolated { NSView() }
            supplied[node.id] = body
            return body
        }
    }

    private func makeCanvas() -> GraphCanvasView {
        let input = PortSpec(name: "输入", type: .image), output = PortSpec(name: "输出", type: .image)
        let def = NodeDefinition(id: "可用", title: "测试节点", group: "测试", inputs: [input], outputs: [output], executor: .local)
        let unavailable = NodeDefinition(id: "未接入", title: "概念节点", group: "测试", inputs: [input], executor: .unavailable)
        let nodes = [GraphNode(id: "a", position: CGPoint(x: 20, y: 20), data: NodeData(defId: def.id)),
                     GraphNode(id: "b", position: CGPoint(x: 360, y: 100), data: NodeData(defId: def.id)),
                     GraphNode(id: "c", position: CGPoint(x: 1500, y: 100), data: NodeData(defId: unavailable.id))]
        let edges = [GraphEdge(id: "ab", source: "a", sourceHandle: nil, target: "b", targetHandle: "输入"),
                     GraphEdge(id: "missing", source: "a", sourceHandle: "不存在", target: "b", targetHandle: nil)]
        let view = GraphCanvasView(document: GraphDocument(nodes: nodes, edges: edges), registry: StaticNodeRegistry([def, unavailable]))
        view.frame = CGRect(x: 0, y: 0, width: 640, height: 420)
        return view
    }

    func testHitPriorityPortIdentityAndCurveDistanceAtMultipleZooms() throws {
        let view = makeCanvas()
        let port = try XCTUnwrap(view.portCenter(nodeID: "a", direction: .output, name: "输出"))
        let input = try XCTUnwrap(view.portCenter(nodeID: "b", direction: .input, name: "输入"))
        XCTAssertEqual(view.scene.edges.map(\.id), ["ab"], "空 handle 使用首端口，未知具名 handle 不误接")
        let portID = GraphCanvasPort(nodeID: "a", direction: .output, name: "输出", type: .image, isConnectable: true)
        let mid = CGPoint(x: (port.x + input.x) / 2, y: (port.y + input.y) / 2)
        XCTAssertEqual(view.hitTest(at: view.viewPoint(fromCanvas: port)), .port(portID))
        XCTAssertEqual(view.hitTest(at: CGPoint(x: 85, y: 40)), .node("a"))
        XCTAssertNil(view.hitTest(at: CGPoint(x: 20, y: 20)), "圆角空白不应命中节点")
        for zoom in [0.5, 1, 2.0] {
            view.setZoom(zoom, anchor: mid)
            // 两端切线非垂直，在中点沿屏幕法线偏移。
            let dy = input.y - port.y, dx = (input.x - port.x - 2 * view.theme.portRadius) / 2
            let normal = CGPoint(x: -dy / hypot(dx, dy), y: dx / hypot(dx, dy))
            let inside = view.theme.edgeHitRadius - 2, outside = view.theme.edgeHitRadius + 4
            XCTAssertEqual(view.hitTest(at: CGPoint(x: mid.x + inside * normal.x, y: mid.y + inside * normal.y)), .edge("ab"))
            XCTAssertNil(view.hitTest(at: CGPoint(x: mid.x + outside * normal.x, y: mid.y + outside * normal.y)))
        }
        view.document.viewport = Viewport(x: -1200)
        let p = try XCTUnwrap(view.portCenter(nodeID: "c", direction: .input, name: "输入"))
        XCTAssertEqual(view.hitTest(at: view.viewPoint(fromCanvas: p)),
                       .port(GraphCanvasPort(nodeID: "c", direction: .input, name: "输入", type: .image, isConnectable: false)))
        view.document.viewport = nil
        view.document.nodes[1].position = CGPoint(x: 100, y: 50)
        XCTAssertEqual(view.hitTest(at: CGPoint(x: 150, y: 100)), .node("b"))
        view.document.nodes.swapAt(0, 1)
        XCTAssertEqual(view.hitTest(at: CGPoint(x: 150, y: 100)), .node("a"))
    }

    func testReverseBezierFollowsReactFlowControlOffsets() {
        let start = CGPoint(x: 330, y: 40), end = CGPoint(x: 74, y: 200)
        let edge = CanvasEdgeLayout(id: "逆向", start: start, end: end)
        var controls: [CGPoint] = []
        edge.path.applyWithBlock { element in
            if element.pointee.type == .addCurveToPoint { controls = Array(UnsafeBufferPointer(start: element.pointee.points, count: 3)) }
        }
        XCTAssertEqual(controls, [CGPoint(x: 430, y: 40), CGPoint(x: -26, y: 200), end])
    }

    func testNodeAndEdgeSelectionDoNotMutateDocument() throws {
        let view = makeCanvas(), d = Recorder()
        view.delegate = d
        let page = view.document
        view.mouseDown(with: try mouse(.leftMouseDown, at: CGPoint(x: 80, y: 45), in: view))
        XCTAssertEqual(view.selectedNodeIDs, ["a"])
        view.mouseDown(with: try mouse(.leftMouseDown, at: CGPoint(x: 294, y: 163), in: view))
        XCTAssertEqual(view.selectedEdgeID, "ab")
        view.mouseDown(with: try mouse(.leftMouseDown, at: CGPoint(x: 320, y: 295), in: view))
        XCTAssertNil(view.selectedEdgeID)
        XCTAssertEqual(d.selections, [["a"], []])
        XCTAssertEqual(view.document, page)
    }

    func testVirtualizedBodiesDoNotReloadForPanZoomOrParamChanges() throws {
        let view = makeCanvas(), d = Recorder()
        // 任何缩放下都挂载节点体（用户决定 2026-12-10）：0.49 也立即请求。
        view.setZoom(0.49, anchor: .zero)
        d.missing = ["b"]
        view.delegate = d
        XCTAssertEqual(d.requested, ["a", "b"])
        view.setZoom(0.5, anchor: .zero)
        XCTAssertEqual(d.requested, ["a", "b"], "缩放变化不重新请求")
        let firstBody = try XCTUnwrap(d.supplied["a"])
        let firstHost = try XCTUnwrap(firstBody.superview)
        let bodySize = firstBody.frame.size
        view.pan(by: CGPoint(x: 10, y: 20))
        view.setZoom(0.75, anchor: .zero)
        view.document.nodes[0].data.params["值"] = .string("编辑中")
        XCTAssertEqual(d.requested, ["a", "b"])
        XCTAssertTrue(firstBody.superview === firstHost)
        XCTAssertEqual(firstHost.frame.width, bodySize.width * 0.75, accuracy: 0.01)
        XCTAssertEqual(firstBody.frame.size, bodySize, "控件继续使用画布尺寸布局")
        view.pan(by: CGPoint(x: -920, y: 0))
        XCTAssertNil(firstHost.superview)
        XCTAssertEqual(d.requested, ["a", "b", "c"])
        let unavailable = try XCTUnwrap(d.supplied["c"]?.superview as? CanvasBodyHost)
        XCTAssertFalse(unavailable.acceptsInput)
        view.document.viewport = Viewport()
        XCTAssertEqual(d.requested, ["a", "b", "c", "a", "b"], "滚回视口时重新请求 a；b 宿主没给节点体，也再请求一次")
        XCTAssertFalse(d.supplied["a"] === firstBody)
    }

    func testAncestorClipScrollMountsOnlyVisibleBodies() throws {
        let view = makeCanvas(), d = Recorder()
        view.setFrameSize(CGSize(width: 1800, height: 420))
        let scroll = NSScrollView(frame: CGRect(x: 0, y: 0, width: 300, height: 400))
        scroll.documentView = view
        view.delegate = d
        XCTAssertEqual(d.requested, ["a"])
        let initialHost = try XCTUnwrap(d.supplied["a"]?.superview)
        scroll.contentView.scroll(to: CGPoint(x: 330, y: 0))
        XCTAssertEqual(d.requested, ["a", "b"])
        XCTAssertNil(initialHost.superview)
        XCTAssertEqual(Set(view.bodies.keys), ["b"])
    }

    func testGestureHandlersPanAndZoomWithoutSelecting() throws {
        let view = makeCanvas(), d = Recorder()
        view.delegate = d
        view.keyDown(with: try key(.keyDown))
        let from = CGPoint(x: 80, y: 50), to = CGPoint(x: 108, y: 42)
        view.mouseDown(with: try mouse(.leftMouseDown, at: from, in: view))
        view.mouseDragged(with: try mouse(.leftMouseDragged, at: to, in: view))
        view.mouseUp(with: try mouse(.leftMouseUp, at: to, in: view))
        view.keyUp(with: try key(.keyUp))
        XCTAssertEqual(view.viewport, Viewport(x: 28, y: -8))
        let down = try otherMouse(.otherMouseDown, at: from)
        let drag = try otherMouse(.otherMouseDragged, at: to)
        let up = try otherMouse(.otherMouseUp, at: to)
        let p0 = view.point(for: down), p1 = view.point(for: drag)
        XCTAssertEqual(down.buttonNumber, 2)
        view.otherMouseDown(with: down)
        view.otherMouseDragged(with: drag)
        view.otherMouseUp(with: up)
        XCTAssertEqual(view.viewport, Viewport(x: 28 + p1.x - p0.x, y: -8 + p1.y - p0.y))
        XCTAssertEqual(d.selections, [])

        let precise = try scroll(.pixel, y: 21, x: -12, phase: 2)
        XCTAssertTrue(precise.hasPreciseScrollingDeltas)
        XCTAssertFalse(precise.phase.isEmpty)
        let beforePan = view.viewport
        view.scrollWheel(with: precise)
        XCTAssertEqual(view.viewport, Viewport(x: beforePan.x + precise.scrollingDeltaX, y: beforePan.y + precise.scrollingDeltaY))
        let wheel = try scroll(.line, y: 1, x: 0)
        XCTAssertFalse(wheel.hasPreciseScrollingDeltas)
        let anchor = view.point(for: wheel), beforeZoom = view.canvasPoint(fromView: anchor)
        view.scrollWheel(with: wheel)
        XCTAssertGreaterThan(view.viewport.zoom, 1)
        let afterZoom = view.canvasPoint(fromView: anchor)
        XCTAssertEqual(afterZoom.x, beforeZoom.x, accuracy: 0.001)
        XCTAssertEqual(afterZoom.y, beforeZoom.y, accuracy: 0.001)
        let hiResWheel = try scroll(.pixel, y: 24, x: 0)
        XCTAssertTrue(hiResWheel.phase.isEmpty)
        view.scrollWheel(with: hiResWheel)
        XCTAssertGreaterThan(view.viewport.zoom, 1)
        let fixed = view.canvasPoint(fromView: anchor)
        view.zoom(byMagnification: 100, anchor: anchor)
        XCTAssertEqual(view.viewport.zoom, 2)
        XCTAssertEqual(view.canvasPoint(fromView: anchor).x, fixed.x, accuracy: 0.001)
        XCTAssertEqual(view.canvasPoint(fromView: anchor).y, fixed.y, accuracy: 0.001)
        XCTAssertEqual(d.viewports.count, 6)
    }

    private func otherMouse(_ type: CGEventType, at point: CGPoint) throws -> NSEvent {
        let event = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .center))
        return try XCTUnwrap(NSEvent(cgEvent: event))
    }

    private func scroll(_ units: CGScrollEventUnit, y: Int32, x: Int32, phase: Int64 = 0) throws -> NSEvent {
        let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 2, wheel1: y, wheel2: x, wheel3: 0))
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        event.location = CGPoint(x: 200, y: 135)
        return try XCTUnwrap(NSEvent(cgEvent: event))
    }

    private func key(_ type: NSEvent.EventType) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                        context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49))
    }
}

@MainActor
func mouse(_ type: NSEvent.EventType, at point: CGPoint, in view: NSView) throws -> NSEvent {
    // 无需权限或向系统注入；走与真实事件相同的视图回调。
    try XCTUnwrap(NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                                     windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
}
