import AppKit
import LabsGraphCore
import XCTest
@testable import LabsGraphCanvas

@MainActor
final class PC15InteractionTests: XCTestCase {
    private final class Host: GraphCanvasDelegate {
        var editor: GraphEditor
        var commands: [GraphCommand] = []
        var rejections: [String] = []
        var mountsBodies = false

        @MainActor init(_ view: GraphCanvasView) {
            editor = GraphEditor(document: view.document, registry: view.registry)
        }

        func canvas(_ view: GraphCanvasView, apply command: GraphCommand) {
            commands.append(command)
            do { try editor.apply(command); sync(view) }
            catch { XCTFail(error.localizedDescription) }
        }
        func canvasUndo(_ view: GraphCanvasView) { editor.undo(); sync(view) }
        private func sync(_ view: GraphCanvasView) {
            MainActor.assumeIsolated {
                var next = editor.document
                next.viewport = view.document.viewport
                view.document = next
            }
        }
        func canvas(_ view: GraphCanvasView, connectionRejected reason: String) { rejections.append(reason) }
        func canvas(_ view: GraphCanvasView, bodyViewFor node: GraphNode) -> NSView? {
            MainActor.assumeIsolated {
                mountsBodies ? NSButton(title: node.id == "源" ? "源节点控件" : "目标节点控件", target: nil, action: nil) : nil
            }
        }
    }

    private func node(_ id: String, _ x: CGFloat, _ y: CGFloat, _ definition: String) -> GraphNode {
        GraphNode(id: id, position: CGPoint(x: x, y: y), width: 210, height: 170, data: NodeData(defId: definition))
    }

    private func fixture(overlap: Bool = false, edges: [GraphEdge] = [], snap: CGFloat = 0) -> (GraphCanvasView, Host) {
        _ = NSApplication.shared
        let in1 = PortSpec(name: "首选", type: .image), in2 = PortSpec(name: "备选", type: .image, multi: true)
        let out = PortSpec(name: "图像", type: .image)
        let registry = StaticNodeRegistry([
            NodeDefinition(id: "source", title: "图片来源", group: "验收", inputs: [in1], outputs: [out], executor: .local),
            NodeDefinition(id: "sink", title: "图片目标", group: "验收", inputs: [in1, in2], executor: .local),
            NodeDefinition(id: "blocked", title: "未接入目标", group: "验收", inputs: [in1], executor: .unavailable)
        ])
        let a = node("源", 72, 60, "source")
        let b = overlap ? node("目标", 148, 100, "sink") : node("目标", 440, 65, "sink")
        let c = node("不可用", 440, 315, "blocked"), d = node("其他", 72, 310, "source")
        var theme = GraphCanvasTheme()
        theme.snapStep = snap
        let view = GraphCanvasView(document: GraphDocument(nodes: overlap ? [a, b, d] : [a, b, c, d], edges: edges), registry: registry, theme: theme)
        view.frame = CGRect(x: 0, y: 0, width: 900, height: 550)
        let host = Host(view)
        view.delegate = host
        return (view, host)
    }

    private func port(_ view: GraphCanvasView, _ id: String, _ direction: GraphCanvasPortDirection, _ name: String? = nil) throws -> CanvasPortLayout {
        try XCTUnwrap(view.scene.nodeByID[id]?.port(direction, name))
    }

    private func key(_ code: UInt16, type: NSEvent.EventType = .keyDown, in view: GraphCanvasView,
                     flags: NSEvent.ModifierFlags = [], characters: String = "") throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0,
                                     windowNumber: view.window?.windowNumber ?? 0, context: nil, characters: characters,
                                     charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    private func window(for view: GraphCanvasView) -> NSWindow {
        let result = NSWindow(contentRect: view.frame.offsetBy(dx: -4000, dy: -4000), styleMask: [.titled], backing: .buffered, defer: false)
        result.contentView = view
        return result
    }

    func testSnapUsesNearestEligiblePortAndViewRadius() throws {
        let (view, host) = fixture()
        let source = try port(view, "源", .output)
        let first = try port(view, "目标", .input, "首选"), second = try port(view, "目标", .input, "备选")
        for zoom: CGFloat in [0.5, 1, 1.5] {
            view.setZoom(zoom, anchor: .zero)
            view.beginEditing(at: view.viewPoint(fromCanvas: source.center), modifiers: [])
            let center = view.viewPoint(fromCanvas: second.center)
            let near = CGPoint(x: center.x - 17, y: center.y - 3)
            view.updateEditing(at: near, modifiers: [])
            guard case .wire(let drag) = view.editGesture else { return XCTFail("未开始拉线") }
            XCTAssertTrue(drag.highlights(first.id))
            XCTAssertEqual(drag.snappedPort, second.id)
            XCTAssertEqual(drag.end, second.anchor(radius: view.theme.portRadius))
            let far = CGPoint(x: center.x - 21, y: center.y)
            view.updateEditing(at: far, modifiers: [])
            guard case .wire(let farDrag) = view.editGesture else { return XCTFail("拉线提前结束") }
            XCTAssertNil(farDrag.snappedPort)
            XCTAssertEqual(view.viewPoint(fromCanvas: farDrag.end).x, far.x, accuracy: 0.001)
            if zoom == 1 {
                view.updateEditing(at: near, modifiers: [])
                try snapshot(view, name: "01-连线吸附")
            }
            if zoom == 1.5 { view.finishEditing(at: near, modifiers: []) }
            else { view.cancelEditing() }
        }
        XCTAssertEqual(host.editor.document.edges.map(\.targetHandle), ["备选"])
    }

    func testSnapIgnoresNearerRejectedPort() throws {
        let edge = GraphEdge(id: "existing", source: "源", sourceHandle: "图像", target: "目标", targetHandle: "首选")
        let (view, host) = fixture(edges: [edge])
        view.setZoom(0.5, anchor: .zero)
        let source = try port(view, "源", .output)
        let first = try port(view, "目标", .input, "首选"), second = try port(view, "目标", .input, "备选")
        let center = view.viewPoint(fromCanvas: first.center)
        let pointer = CGPoint(x: center.x - 9, y: center.y + 4)
        view.beginEditing(at: view.viewPoint(fromCanvas: source.center), modifiers: [])
        view.updateEditing(at: pointer, modifiers: [])
        guard case .wire(let drag) = view.editGesture else { return XCTFail("未开始拉线") }
        XCTAssertFalse(drag.highlights(first.id))
        XCTAssertEqual(drag.snappedPort, second.id)
        let blocked = try port(view, "不可用", .input)
        let rejected = view.viewPoint(fromCanvas: blocked.center)
        view.updateEditing(at: rejected, modifiers: [])
        guard case .wire(let blockedDrag) = view.editGesture else { return XCTFail("未开始拉线") }
        XCTAssertNil(blockedDrag.snappedPort)
        view.finishEditing(at: rejected, modifiers: [])
        XCTAssertEqual(host.rejections, [CanvasConnection.Rejection.unavailable.rawValue])
        XCTAssertTrue(host.commands.isEmpty)
    }

    func testNodeDropUsesFirstFreePortInBothDirectionsAndReportsFailure() throws {
        let existing = GraphEdge(id: "existing", source: "其他", sourceHandle: "图像", target: "目标", targetHandle: "首选")
        for edges in [[], [existing]] {
            let (view, host) = fixture(edges: edges)
            view.beginEditing(at: try port(view, "源", .output).center, modifiers: [])
            view.finishEditing(at: CGPoint(x: 520, y: 150), modifiers: [])
            XCTAssertEqual(host.editor.document.edges.last?.targetHandle, edges.isEmpty ? "首选" : "备选")
            XCTAssertEqual(host.editor.document.edges.count, edges.count + 1)
            view.beginEditing(at: try port(view, "源", .output).center, modifiers: [])
            view.finishEditing(at: CGPoint(x: 520, y: 390), modifiers: [])
            XCTAssertEqual(host.rejections, [CanvasConnection.Rejection.unavailable.rawValue])
            if !edges.isEmpty {
                view.beginEditing(at: try port(view, "源", .output).center, modifiers: [])
                view.finishEditing(at: CGPoint(x: 520, y: 150), modifiers: [])
                XCTAssertEqual(host.rejections.last, CanvasConnection.Rejection.occupied.rawValue)
                XCTAssertEqual(host.commands.count, 1)
            }
        }
        let (view, host) = fixture()
        view.beginEditing(at: try port(view, "目标", .input).center, modifiers: [])
        view.finishEditing(at: CGPoint(x: 130, y: 145), modifiers: [])
        XCTAssertEqual(host.editor.document.edges.first?.sourceHandle, "图像")
    }

    func testAutoPanDeltaAndNodeRemainsUnderPointerUntilEscape() throws {
        let (view, host) = fixture()
        let edge = view.theme.autoPanEdge, speed = view.theme.autoPanSpeed
        func delta(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            GraphCanvasView.autoPanDelta(at: CGPoint(x: x, y: y), in: view.bounds, edge: edge, speed: speed)
        }
        XCTAssertEqual(delta(edge / 2, 100).x, speed / 2)
        XCTAssertGreaterThan(delta(1, 100).x, delta(edge / 2, 100).x)
        XCTAssertLessThan(delta(view.bounds.maxX - 1, 100).x, 0)
        XCTAssertGreaterThan(delta(200, 1).y, 0)
        XCTAssertLessThan(delta(200, view.bounds.maxY - 1).y, 0)
        XCTAssertEqual(delta(200, 200), .zero)
        view.setZoom(1.5, anchor: .zero)
        let start = CGPoint(x: 150, y: 140), pointer = CGPoint(x: view.bounds.maxX - 5, y: 190)
        let initial = try XCTUnwrap(view.scene.nodeByID["源"]?.frame.origin)
        let offset = view.viewPoint(fromCanvas: initial) - start
        view.beginEditing(at: start, modifiers: [])
        view.mouseDragged(with: try mouse(.leftMouseDragged, at: pointer, in: view))
        XCTAssertNotNil(view.autoPanTimer)
        let previous = view.viewport
        view.stepAutoPan()
        XCTAssertLessThan(view.viewport.x, previous.x)
        let next = try XCTUnwrap(view.scene.nodeByID["源"]?.frame.origin)
        XCTAssertEqual(view.viewPoint(fromCanvas: next).x, pointer.x + offset.x, accuracy: 0.001)
        XCTAssertEqual(view.viewPoint(fromCanvas: next).y, pointer.y + offset.y, accuracy: 0.001)
        view.keyDown(with: try key(53, in: view))
        XCTAssertNil(view.autoPanTimer)
        let after = view.viewport
        view.stepAutoPan()
        XCTAssertEqual(view.viewport, after)
        XCTAssertEqual(view.scene.nodeByID["源"]?.frame.origin, initial)
        XCTAssertFalse(host.editor.canUndo)
    }

    func testAutoPanReprojectsWireAndMarqueeAndStopsOnExitAndRelease() throws {
        let (view, _) = fixture()
        let edge = CGPoint(x: 2, y: 260), interior = CGPoint(x: 230, y: 260)
        view.beginEditing(at: try port(view, "源", .output).center, modifiers: [])
        view.mouseDragged(with: try mouse(.leftMouseDragged, at: edge, in: view))
        view.stepAutoPan()
        guard case .wire(let wire) = view.editGesture else { return XCTFail("未开始拉线") }
        XCTAssertEqual(view.viewPoint(fromCanvas: wire.end), edge)
        view.mouseDragged(with: try mouse(.leftMouseDragged, at: interior, in: view))
        XCTAssertNil(view.autoPanTimer)
        view.cancelEditing()
        view.beginEditing(at: interior, modifiers: [])
        view.mouseDragged(with: try mouse(.leftMouseDragged, at: edge, in: view))
        view.stepAutoPan()
        guard case .marquee(let start, _, _, let rect) = view.editGesture else { return XCTFail("未开始框选") }
        XCTAssertEqual(rect, canvasSelectionRect(start, view.canvasPoint(fromView: edge)))
        view.mouseUp(with: try mouse(.leftMouseUp, at: edge, in: view))
        XCTAssertNil(view.autoPanTimer)
    }

    func testAutoPanTimerRunsWithoutFurtherMouseEvents() async throws {
        let (view, host) = fixture()
        view.beginEditing(at: CGPoint(x: 150, y: 140), modifiers: [])
        view.mouseDragged(with: try mouse(.leftMouseDragged, at: CGPoint(x: 2, y: 140), in: view))
        let before = view.viewport
        for _ in 0..<10 where view.viewport == before { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertGreaterThan(view.viewport.x, before.x)
        view.cancelEditing()
        let stopped = view.viewport
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertEqual(view.viewport, stopped)
        XCTAssertTrue(host.commands.isEmpty)
    }

    func testElevationChangesBodyHitAndPaintOrderWithoutDocumentEdit() throws {
        let (view, host) = fixture(overlap: true)
        let window = window(for: view)
        defer { window.orderOut(nil); window.contentView = nil }
        host.mountsBodies = true
        view.reloadBodyViews()
        window.orderFrontRegardless()
        window.displayIfNeeded()
        let overlap = CGPoint(x: 208, y: 192), before = view.document
        let low = try XCTUnwrap(view.bodies["源"]), high = try XCTUnwrap(view.bodies["目标"])
        let appKitPoint = view.convert(overlap, to: view.superview)
        XCTAssertNil(low.hitTest(overlap))
        XCTAssertTrue(view.hitTest(appKitPoint) === high.body)
        XCTAssertEqual(view.hitTest(at: overlap), .node("目标"))
        view.setSelection(nodes: ["源"])
        XCTAssertEqual(view.scene.paintOrder.map(\.id), ["目标", "其他", "源"])
        XCTAssertNil(high.hitTest(overlap))
        XCTAssertTrue(view.hitTest(appKitPoint) === low.body)
        XCTAssertEqual(view.hitTest(at: overlap), .node("源"))
        try snapshot(view, name: "02-选中节点置顶", area: CGRect(x: 0, y: 26, width: 400, height: 268))
        view.setSelection(nodes: ["目标", "源"])
        XCTAssertEqual(view.scene.paintOrder.map(\.id), ["其他", "源", "目标"])
        XCTAssertEqual(view.document, before)
        XCTAssertTrue(host.commands.isEmpty)
        XCTAssertFalse(host.editor.canUndo)
    }

    func testArrowNudgeCoalescesInOneUndoAndRespectsGrid() throws {
        for snap: CGFloat in [0, 8] {
            let (view, host) = fixture(snap: snap)
            let window = window(for: view)
            defer { window.contentView = nil }
            XCTAssertTrue(window.makeFirstResponder(view))
            view.setSelection(nodes: ["源", "目标"])
            let before = view.document
            view.keyDown(with: try key(124, in: view))
            view.keyDown(with: try key(125, in: view, flags: .shift))
            view.keyDown(with: try key(124, in: view))
            let x = snap == 0 ? CGFloat(2) : 2 * snap, y = snap == 0 ? CGFloat(10) : snap
            for node in before.nodes.prefix(2) {
                XCTAssertEqual(view.scene.nodeByID[node.id]?.node.position, CGPoint(x: node.position.x + x, y: node.position.y + y))
            }
            XCTAssertEqual(view.document, before)
            XCTAssertFalse(host.editor.canUndo)
            view.keyUp(with: try key(124, type: .keyUp, in: view))
            XCTAssertEqual(host.commands.count, 1)
            XCTAssertTrue(host.editor.canUndo)
            view.keyDown(with: try key(6, in: view, flags: .command, characters: "z"))
            XCTAssertEqual(view.document, before)
            XCTAssertFalse(host.editor.canUndo)
        }
    }

    func testArrowNudgeCommitsAfterIdleAndNotDuringDrag() async throws {
        let (view, host) = fixture()
        let window = window(for: view)
        defer { window.contentView = nil }
        XCTAssertTrue(window.makeFirstResponder(view))
        view.setSelection(nodes: ["源"])
        let before = try XCTUnwrap(view.document.nodes.first?.position)
        view.beginEditing(at: CGPoint(x: 150, y: 150), modifiers: [])
        let right = try key(124, in: view)
        view.keyDown(with: right)
        XCTAssertNil(view.nudgeTask)
        view.cancelEditing()
        view.keyDown(with: right)
        view.contentHeights["源"] = 150 // 布局回报不应覆盖尚未提交的预览。
        XCTAssertEqual(view.scene.nodeByID["源"]?.node.position, CGPoint(x: before.x + 1, y: before.y))
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(host.commands.count, 1)
        XCTAssertEqual(view.document.nodes.first?.position, CGPoint(x: before.x + 1, y: before.y))
    }

    private func snapshot(_ view: GraphCanvasView, name: String, area: CGRect? = nil) throws {
        guard let output = ProcessInfo.processInfo.environment["LABS_PC15_SNAPSHOTS"] else { return }
        let rect = area ?? view.bounds
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: rect))
        view.cacheDisplay(in: rect, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(
            to: URL(fileURLWithPath: output, isDirectory: true).appendingPathComponent(name + ".png"))
    }
}

private func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
