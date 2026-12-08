import AppKit
import XCTest
import LabsGraphCore
@testable import LabsGraphCanvas

@MainActor
final class CanvasEditingTests: XCTestCase {
    private final class Host: GraphCanvasDelegate {
        var editor: GraphEditor
        var commands: [GraphCommand] = []
        var selections: [Set<String>] = []
        var edgeSelections: [String?] = []
        var notices: [String] = []
        var unavailable: Set<String> = []
        var ignoreCommands = false
        var bodyNode: String?
        var clipboard: GraphClipboard?

        init(_ document: GraphDocument, registry: NodeRegistry) { editor = GraphEditor(document: document, registry: registry) }

        func canvas(_ view: GraphCanvasView, apply command: GraphCommand) {
            commands.append(command)
            guard !ignoreCommands else { return }
            do {
                try editor.apply(command)
                sync(view)
            } catch { notices.append(error.localizedDescription) }
        }
        func canvas(_ view: GraphCanvasView, selectionChanged ids: Set<String>) { selections.append(ids) }
        func canvas(_ view: GraphCanvasView, edgeSelectionChanged id: String?) { edgeSelections.append(id) }
        func canvas(_ view: GraphCanvasView, connectionRejected reason: String) { notices.append(reason) }
        func canvas(_ view: GraphCanvasView, canConnect node: GraphNode) -> Bool { !unavailable.contains(node.id) }
        func canvas(_ view: GraphCanvasView, bodyViewFor node: GraphNode) -> NSView? {
            guard node.id == bodyNode else { return nil }
            return MainActor.assumeIsolated { NSTextField(string: "节点体测试输入") }
        }
        func canvas(_ view: GraphCanvasView, viewportChanged viewport: Viewport) { editor.setViewport(viewport) }
        func canvasCopy(_ view: GraphCanvasView, selection: Set<String>) { clipboard = editor.copy(selection) }
        func canvasPaste(_ view: GraphCanvasView) {
            guard let clipboard else { return }
            let ids = editor.paste(clipboard)
            sync(view)
            MainActor.assumeIsolated { view.setSelection(nodes: Set(ids)) }
        }
        func canvasUndo(_ view: GraphCanvasView) { editor.undo(); sync(view) }
        func canvasRedo(_ view: GraphCanvasView) { editor.redo(); sync(view) }
        private func sync(_ view: GraphCanvasView) { MainActor.assumeIsolated { view.document = editor.document } }
    }

    private func fixture(edges: [GraphEdge] = [], theme: GraphCanvasTheme = GraphCanvasTheme()) -> (GraphCanvasView, Host) {
        let image = PortSpec(name: "图像", type: .image)
        let text = PortSpec(name: "说明", type: .text)
        let multi = PortSpec(name: "参考", type: .image, multi: true)
        let registry = StaticNodeRegistry([
            NodeDefinition(id: "image", title: "示例 · 图像整理", group: "验收", summary: "离屏示例，未执行",
                           inputs: [image, multi], outputs: [image], executor: .alpha(role: "fixture")),
            NodeDefinition(id: "text", title: "示例 · 文字输入", group: "验收", inputs: [text], outputs: [text], executor: .local),
            NodeDefinition(id: "unavailable", title: "示例 · 未接入能力", group: "验收", inputs: [image], outputs: [image])
        ])
        let nodes = [node("a", "image", 48, 48), node("b", "image", 360, 48), node("c", "text", 670, 48),
                     node("d", "image", 48, 260), node("e", "unavailable", 360, 260)]
        let document = GraphDocument(nodes: nodes, edges: edges)
        let view = GraphCanvasView(document: document, registry: registry, theme: theme)
        view.frame = CGRect(x: 0, y: 0, width: 950, height: 590)
        let host = Host(document, registry: registry)
        view.delegate = host
        return (view, host)
    }

    private func node(_ id: String, _ definition: String, _ x: CGFloat, _ y: CGFloat) -> GraphNode {
        GraphNode(id: id, position: CGPoint(x: x, y: y), width: 208, height: 144, data: NodeData(defId: definition))
    }

    private func edge(_ source: String, _ target: String, input: String = "图像") -> GraphEdge {
        GraphEdge(id: "已有-\(source)-\(target)-\(input)", source: source, sourceHandle: "图像", target: target, targetHandle: input)
    }

    private func port(_ view: GraphCanvasView, _ id: String, _ direction: GraphCanvasPortDirection, _ name: String = "图像") throws -> CGPoint {
        view.viewPoint(fromCanvas: try XCTUnwrap(view.portCenter(nodeID: id, direction: direction, name: name)))
    }

    private func pointer(_ type: NSEvent.EventType, _ point: CGPoint, _ view: GraphCanvasView,
                         _ modifiers: NSEvent.ModifierFlags = []) throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: modifiers,
                                                   timestamp: 0, windowNumber: view.window?.windowNumber ?? 0, context: nil,
                                                   eventNumber: 0, clickCount: 1, pressure: 1))
        switch type {
        case .leftMouseDown: view.mouseDown(with: event)
        case .leftMouseDragged: view.mouseDragged(with: event)
        case .leftMouseUp: view.mouseUp(with: event)
        default: XCTFail("非测试用鼠标事件")
        }
    }

    private func click(_ point: CGPoint, _ view: GraphCanvasView, _ modifiers: NSEvent.ModifierFlags = []) throws {
        try pointer(.leftMouseDown, point, view, modifiers)
        try pointer(.leftMouseUp, point, view, modifiers)
    }

    private func wire(_ view: GraphCanvasView, _ start: CGPoint, _ end: CGPoint) throws {
        try pointer(.leftMouseDown, start, view)
        try pointer(.leftMouseDragged, end, view)
        try pointer(.leftMouseUp, end, view)
    }

    private func key(_ view: GraphCanvasView, _ char: String, code: UInt16 = 0, modifiers: NSEvent.ModifierFlags = []) throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                                                 windowNumber: 0, context: nil, characters: char, charactersIgnoringModifiers: char,
                                                 isARepeat: false, keyCode: code))
        view.keyDown(with: event)
    }

    func testWireHighlightsOnlyEligiblePortsAndConnectsInBothDirections() throws {
        let (view, host) = fixture()
        let original = view.document
        try pointer(.leftMouseDown, port(view, "a", .output), view)
        try pointer(.leftMouseDragged, CGPoint(x: 318, y: 251), view)
        guard case .wire(let drag) = view.editGesture else { return XCTFail("没有拖线状态") }
        XCTAssertEqual(drag.eligible, ["b": ["图像", "参考"], "c": ["说明"], "d": ["图像", "参考"]])
        XCTAssertEqual(view.document, original)
        XCTAssertTrue(host.commands.isEmpty)
        try snapshot(view, "01-拖线与可连端口")
        let target = try port(view, "b", .input)
        try pointer(.leftMouseUp, target, view)
        XCTAssertEqual(view.document.edges.map(\.source), ["a"])
        XCTAssertEqual(view.document.edges.map(\.target), ["b"])
        try wire(view, port(view, "b", .input, "参考"), port(view, "d", .output))
        try wire(view, port(view, "a", .output), port(view, "b", .input, "参考"))
        XCTAssertEqual(view.document.edges.map(\.source), ["a", "d", "a"])
        XCTAssertEqual(view.document.edges.map(\.targetHandle), ["图像", "参考", "参考"])
        XCTAssertEqual(Set(view.document.edges.map(\.id)).count, 3)
        XCTAssertEqual(host.commands.count, 3)
        XCTAssertTrue(host.notices.isEmpty)
        XCTAssertNil(view.editGesture)
    }

    func testWireAllowsTypeMismatchButRejectsSameNodeSameDirectionAndUnavailable() throws {
        let (view, host) = fixture()
        let source = try port(view, "a", .output)
        try wire(view, source, port(view, "c", .input, "说明"))
        try wire(view, source, port(view, "a", .input))
        try wire(view, source, port(view, "b", .output))
        try wire(view, source, port(view, "e", .input))
        try wire(view, port(view, "e", .output), port(view, "b", .input))
        XCTAssertEqual(host.notices, ["连线会形成环。", "请连接一个输出端口和一个输入端口。",
                                      "连线节点未接入。", "连线节点未接入。"])
        XCTAssertEqual(host.commands.count, 1)
        XCTAssertTrue(host.editor.canUndo)
        XCTAssertEqual(view.scene.edges.first?.typeError, "类型不匹配：image → text")
    }

    func testWireReplacesOccupiedButRejectsDuplicateAndIndirectCycle() throws {
        let existing = [edge("a", "b"), edge("b", "d")]
        let (view, host) = fixture(edges: existing)
        // 另起无环节点接入占用端口（避免「成环」优先于「占用」）。
        var doc = view.document
        doc.nodes.append(node("f", "image", 670, 260))
        view.document = doc
        host.editor = GraphEditor(document: doc, registry: view.registry)
        try wire(view, port(view, "a", .output), port(view, "b", .input))
        try wire(view, port(view, "a", .input), port(view, "d", .output))
        try wire(view, port(view, "f", .output), port(view, "b", .input))
        XCTAssertEqual(host.notices, ["连线重复。", "连线会形成环。"])
        let replacement = try XCTUnwrap(view.document.edges.last)
        XCTAssertEqual(replacement.source, "f")
        XCTAssertEqual(view.document.edges, [existing[1], replacement])
        XCTAssertEqual(host.commands, [.batch([.disconnect([existing[0].id]), .connect(replacement)])])
        host.canvasUndo(view)
        XCTAssertEqual(view.document.edges, existing)
        XCTAssertFalse(host.editor.canUndo)
    }

    func testStalePortOrNodeIsRejectedAndAvailabilityIsRecheckedAtDrop() throws {
        let (view, host) = fixture()
        let source = try port(view, "a", .output)
        guard case .port(let origin) = view.hitTest(at: source) else { return XCTFail("未命中输出口") }
        let connection = CanvasConnection(origin: origin, document: view.document, registry: view.registry) { _ in true }
        XCTAssertEqual(connection.rejection(for: GraphCanvasPort(nodeID: "b", direction: .input, name: "过期端口", type: .image, isConnectable: true)), .port)
        XCTAssertEqual(connection.rejection(for: GraphCanvasPort(nodeID: "旧节点", direction: .input, name: "图像", type: .image, isConnectable: true)), .node)
        try pointer(.leftMouseDown, source, view)
        host.unavailable.insert("b")
        try pointer(.leftMouseUp, port(view, "b", .input), view)
        XCTAssertEqual(host.notices, ["连线节点未接入。"])
        XCTAssertTrue(host.commands.isEmpty)
        host.notices = []
        var staleOrigin = view.document
        staleOrigin.nodes.removeAll { $0.id == "a" }
        try pointer(.leftMouseDown, source, view)
        view.document = staleOrigin
        try pointer(.leftMouseUp, port(view, "d", .input), view)
        XCTAssertTrue(host.commands.isEmpty)
        XCTAssertTrue(host.notices.isEmpty)
    }

    func testHostTurnsEditorRejectionIntoNoticeWithoutCommittingCanvas() throws {
        let (view, host) = fixture()
        let original = view.document
        try host.editor.apply(.connect(edge("a", "b")))
        try wire(view, port(view, "a", .output), port(view, "b", .input))
        XCTAssertEqual(host.commands.count, 1)
        XCTAssertEqual(host.notices, ["连线重复。"])
        XCTAssertEqual(view.document, original)
        XCTAssertTrue(view.scene.edges.isEmpty)
    }

    func testWireCancelsOnBlankAndEscape() throws {
        let (view, host) = fixture()
        try wire(view, port(view, "a", .output), CGPoint(x: 312, y: 520))
        try pointer(.leftMouseDown, port(view, "a", .output), view)
        try key(view, "\u{1b}", code: 53)
        try pointer(.leftMouseUp, port(view, "b", .input), view)
        XCTAssertTrue(host.commands.isEmpty)
        XCTAssertTrue(host.notices.isEmpty)
        XCTAssertNil(view.editGesture)
    }

    func testMovePreviewSnapsAndMovesGroupWithOneUndoAndRedo() throws {
        let (view, host) = fixture(edges: [edge("a", "b")])
        let original = view.document
        let from = CGPoint(x: 90, y: 76), to = CGPoint(x: 109, y: 86)
        view.setSelection(nodes: ["a", "d"])
        try pointer(.leftMouseDown, from, view)
        try pointer(.leftMouseDragged, CGPoint(x: 104, y: 84), view)
        try pointer(.leftMouseDragged, to, view)
        XCTAssertEqual(view.scene.nodeByID["a"]?.frame.origin, CGPoint(x: 64, y: 56))
        XCTAssertEqual(view.scene.nodeByID["d"]?.frame.origin, CGPoint(x: 64, y: 268))
        XCTAssertEqual(view.scene.edges[0].start.x, 64 + 208 + view.theme.portRadius)
        XCTAssertEqual(view.document, original)
        XCTAssertTrue(host.commands.isEmpty)
        try pointer(.leftMouseUp, to, view)
        XCTAssertEqual(host.commands, [.moveNodes(["a": CGPoint(x: 64, y: 56), "d": CGPoint(x: 64, y: 268)])])
        let moved = view.document
        XCTAssertEqual(moved, host.editor.document)
        try key(view, "z", modifiers: .command)
        XCTAssertEqual(view.document, original)
        XCTAssertEqual(view.document, host.editor.document)
        XCTAssertEqual(view.scene.nodeByID["a"]?.frame.origin, original.nodes[0].position)
        XCTAssertFalse(host.editor.canUndo)
        try key(view, "Z", modifiers: [.command, .shift])
        XCTAssertEqual(view.document, moved)
        XCTAssertEqual(view.document, host.editor.document)
        XCTAssertEqual(view.scene.nodeByID["d"]?.frame.origin, moved.nodes[3].position)
    }

    func testCommandDisablesSnappingAndAlignmentGuideFollowsActualPosition() throws {
        let (view, host) = fixture()
        let from = CGPoint(x: 90, y: 290), to = CGPoint(x: 90, y: 267)
        try pointer(.leftMouseDown, from, view, .command)
        try pointer(.leftMouseDragged, to, view, .command)
        guard case .move(_, _, let guides) = view.editGesture else { return XCTFail("没有移动预览") }
        XCTAssertEqual(view.scene.nodeByID["d"]?.frame.origin, CGPoint(x: 48, y: 237))
        XCTAssertEqual(guides, [CanvasGuide(start: CGPoint(x: 48, y: 48), end: CGPoint(x: 48, y: 381))])
        try snapshot(view, "03-对齐辅助线")
        try pointer(.leftMouseUp, to, view, .command)
        XCTAssertEqual(host.commands, [.moveNodes(["d": CGPoint(x: 48, y: 237)])])
    }

    func testGuidesIncludeCenterAndTrailingAnchorsOnBothAxes() throws {
        let (view, _) = fixture()
        view.document.nodes[0].width = 100
        view.document.nodes[0].height = 100
        let drag = CanvasMoveDrag(anchor: "a", start: CGPoint(x: 48, y: 48), selected: ["a"], scene: view.scene)
        let centered = drag.geometry(at: CGPoint(x: 414, y: 70), snap: 0, tolerance: 0)
        XCTAssertEqual(centered.guides, [CanvasGuide(start: CGPoint(x: 464, y: 48), end: CGPoint(x: 464, y: 192)),
                                         CanvasGuide(start: CGPoint(x: 360, y: 120), end: CGPoint(x: 568, y: 120))])
        let trailing = drag.geometry(at: CGPoint(x: 468, y: 92), snap: 0, tolerance: 0)
        XCTAssertEqual(trailing.guides, [CanvasGuide(start: CGPoint(x: 568, y: 48), end: CGPoint(x: 568, y: 192)),
                                         CanvasGuide(start: CGPoint(x: 360, y: 192), end: CGPoint(x: 568, y: 192))])
    }

    func testMoveBackToOriginAndRejectedHostDoNotLeavePreview() throws {
        let (view, host) = fixture()
        view.document.nodes[0].position.x = 50
        host.editor = GraphEditor(document: view.document, registry: view.registry)
        let from = CGPoint(x: 90, y: 72), to = CGPoint(x: 140, y: 110)
        try pointer(.leftMouseDown, from, view)
        try pointer(.leftMouseDragged, to, view)
        try pointer(.leftMouseUp, from, view)
        XCTAssertTrue(host.commands.isEmpty)
        host.ignoreCommands = true
        try wire(view, from, to)
        XCTAssertEqual(host.commands.count, 1)
        XCTAssertNil(view.baseScene)
        XCTAssertEqual(view.scene.nodeByID["a"]?.frame.origin, CGPoint(x: 50, y: 48))
        XCTAssertEqual(view.document, host.editor.document)
    }

    func testModifierClicksMarqueeAndBlankNotifySelection() throws {
        let (view, host) = fixture()
        try click(CGPoint(x: 84, y: 75), view)
        try click(CGPoint(x: 412, y: 75), view, .shift)
        try click(CGPoint(x: 84, y: 75), view, .command)
        XCTAssertEqual(view.selectedNodeIDs, ["b"])
        let start = CGPoint(x: 20, y: 22), end = CGPoint(x: 275, y: 425)
        try pointer(.leftMouseDown, start, view, .shift)
        try pointer(.leftMouseDragged, end, view, .shift)
        XCTAssertEqual(view.selectedNodeIDs, ["a", "b", "d"])
        try snapshot(view, "02-框选")
        try pointer(.leftMouseUp, end, view, .shift)
        try pointer(.leftMouseDown, start, view)
        try pointer(.leftMouseDragged, CGPoint(x: 258, y: 206), view)
        try pointer(.leftMouseUp, CGPoint(x: 258, y: 206), view)
        XCTAssertEqual(view.selectedNodeIDs, ["a"])
        try click(CGPoint(x: 320, y: 500), view)
        XCTAssertEqual(host.selections, [["a"], ["a", "b"], ["b"], ["a", "b", "d"], [], ["a"], []])
        XCTAssertTrue(host.commands.isEmpty)
    }

    func testDeleteEdgeBackspaceNodeAndUndoRestoreConnectedGraph() throws {
        let ab = edge("a", "b")
        let (view, host) = fixture(edges: [ab])
        let path = try XCTUnwrap(view.scene.edgeByID[ab.id])
        // 水平控制点对称，曲线在 t = 0.5 时经过两锚点的中点。
        let midpoint = CGPoint(x: (path.start.x + path.end.x) / 2, y: (path.start.y + path.end.y) / 2)
        try click(view.viewPoint(fromCanvas: midpoint), view)
        XCTAssertEqual(view.selectedEdgeID, ab.id)
        try key(view, "\u{7f}", code: 117)
        XCTAssertEqual(host.commands, [.disconnect([ab.id])])
        XCTAssertEqual(host.edgeSelections, [ab.id, nil])
        XCTAssertTrue(view.scene.edges.isEmpty)
        try key(view, "z", modifiers: .command)
        XCTAssertEqual(view.document.edges, [ab])
        try click(CGPoint(x: 84, y: 75), view)
        try key(view, "\u{7f}", code: 51)
        XCTAssertEqual(host.commands.last, .removeNodes(["a"]))
        XCTAssertNil(view.scene.nodeByID["a"])
        XCTAssertTrue(view.scene.edges.isEmpty)
        try key(view, "z", modifiers: .command)
        XCTAssertEqual(view.document, host.editor.document)
        XCTAssertEqual(view.scene.edges.map(\.id), [ab.id])
    }

    func testSelectAllCopyPasteRemapsIDsAndHistoryUsesHost() throws {
        let ab = edge("a", "b")
        let (view, host) = fixture(edges: [ab])
        let original = view.document
        try key(view, "a", modifiers: .command)
        XCTAssertEqual(view.selectedNodeIDs, Set(original.nodes.map(\.id)))
        try key(view, "c", modifiers: .command)
        XCTAssertEqual(host.clipboard?.edges, [ab])
        try key(view, "v", modifiers: .command)
        let pasted = view.document
        XCTAssertEqual(pasted.nodes.count, 10)
        let copied = try XCTUnwrap(pasted.edges.last)
        XCTAssertNotEqual(copied.id, ab.id)
        let expectedIDs = Set(pasted.nodes.dropFirst(original.nodes.count).map(\.id))
        XCTAssertEqual(view.selectedNodeIDs, expectedIDs)
        XCTAssertTrue(expectedIDs.isDisjoint(with: original.nodes.map(\.id)))
        XCTAssertTrue(expectedIDs.contains(copied.source))
        XCTAssertTrue(expectedIDs.contains(copied.target))
        XCTAssertEqual(copied.sourceHandle, ab.sourceHandle)
        XCTAssertTrue(host.commands.isEmpty)
        try key(view, "z", modifiers: .command)
        XCTAssertEqual(view.document, original)
        XCTAssertTrue(view.selectedNodeIDs.isEmpty)
        try key(view, "Z", modifiers: [.command, .shift])
        XCTAssertEqual(view.document, pasted)
        XCTAssertEqual(view.document, host.editor.document)
        XCTAssertEqual(view.scene.edges.map(\.id), pasted.edges.map(\.id))
    }

    func testResizeUsesSourceMinimumAndOneCommandAtZoom() throws {
        let (view, host) = fixture(edges: [edge("a", "b")])
        view.setZoom(0.75, anchor: .zero)
        let original = view.document
        view.setSelection(nodes: ["a"])
        let from = view.viewPoint(fromCanvas: CGPoint(x: 256, y: 192)), to = CGPoint(x: 130, y: 31)
        try pointer(.leftMouseDown, from, view)
        try pointer(.leftMouseDragged, to, view)
        XCTAssertEqual(view.scene.nodeByID["a"]?.frame.size, CGSize(width: 208, height: 84))
        let ports = try XCTUnwrap(view.scene.nodeByID["a"]?.ports.filter { $0.id.direction == .input })
        XCTAssertGreaterThanOrEqual(ports[1].center.y - ports[0].center.y, 2 * view.theme.portRadius)
        XCTAssertEqual(view.document, original)
        XCTAssertTrue(host.commands.isEmpty)
        try pointer(.leftMouseUp, to, view)
        XCTAssertEqual(host.commands, [.resizeNode("a", CGSize(width: 208, height: 84))])
        try key(view, "z", modifiers: .command)
        XCTAssertEqual(view.document, original)
        let fusion = node("融合", "image.fusion", 0, 0)
        XCTAssertEqual(view.theme.minimumSize(of: fusion, definition: nil), CGSize(width: 360, height: 720))
    }

    func testMinimapClickAndDragProjectToViewportAndControlsClamp() throws {
        let (view, host) = fixture()
        try snapshot(view, "04-小地图与缩放控件")
        let map = try XCTUnwrap(view.minimap)
        let point = CGPoint(x: map.rect.midX + 20, y: map.rect.midY - 10)
        func assertCenter(_ expected: CGPoint) {
            let center = view.canvasPoint(fromView: CGPoint(x: view.bounds.midX, y: view.bounds.midY))
            XCTAssertEqual(center.x, expected.x, accuracy: 0.001)
            XCTAssertEqual(center.y, expected.y, accuracy: 0.001)
        }
        try click(point, view)
        assertCenter(map.canvasPoint(point))
        let map2 = try XCTUnwrap(view.minimap), end = CGPoint(x: point.x - 17, y: point.y + 10)
        try pointer(.leftMouseDown, point, view)
        try pointer(.leftMouseDragged, end, view)
        assertCenter(map2.canvasPoint(end))
        try pointer(.leftMouseUp, end, view)
        assertCenter(map2.canvasPoint(end))
        let wheel = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0))
        wheel.location = view.convert(point, to: nil)
        view.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: wheel)))
        XCTAssertGreaterThan(view.viewport.zoom, 1)
        for _ in 0..<10 { try click(CGPoint(x: 25, y: 562), view) }
        XCTAssertEqual(view.viewport.zoom, 2)
        for _ in 0..<15 { try click(CGPoint(x: 55, y: 562), view) }
        XCTAssertEqual(view.viewport.zoom, 0.25)
        try click(CGPoint(x: 85, y: 562), view)
        assertCenter(CGPoint(x: view.scene.nodeBounds.midX, y: view.scene.nodeBounds.midY))
        XCTAssertTrue(host.commands.isEmpty)
        XCTAssertFalse(host.editor.canUndo)
        XCTAssertEqual(view.document, host.editor.document)
    }

    func testChromeOverlapsNodeBodyWithoutStealingTextFieldShortcuts() throws {
        let (view, host) = fixture()
        host.bodyNode = "a"
        var large = node("a", "image", 0, 0)
        large.width = 950; large.height = 590
        view.document.nodes = [large]
        let window = NSWindow(contentRect: view.bounds, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view
        defer { window.contentView = nil }
        view.reloadBodyViews()
        let body = try XCTUnwrap(view.bodies["a"]?.body)
        let map = try XCTUnwrap(view.minimap)
        let onMap = CGPoint(x: map.rect.midX, y: map.rect.minY + 4)
        XCTAssertTrue(try XCTUnwrap(view.bodies["a"]).frame.contains(onMap))
        XCTAssertTrue(view.subviews.last === view.chromeOverlay)
        XCTAssertTrue(view.hitTest(view.convert(onMap, to: view.superview)) === view)
        XCTAssertTrue(view.hitTest(view.convert(CGPoint(x: 200, y: 220), to: view.superview)) === body)
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                                 windowNumber: window.windowNumber, context: nil, characters: "a",
                                                 charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0))
        XCTAssertTrue(window.makeFirstResponder(body))
        _ = view.performKeyEquivalent(with: event)
        XCTAssertTrue(view.selectedNodeIDs.isEmpty)
        XCTAssertTrue(window.makeFirstResponder(view))
        XCTAssertTrue(view.performKeyEquivalent(with: event))
        XCTAssertEqual(view.selectedNodeIDs, ["a"])
    }

    func testEmptyStateAndTitleBeforeAfterSnapshots() throws {
        let (view, _) = fixture()
        var before = view.theme
        before.titleCaptionGap = 0
        before.headerHeight = 48
        view.theme = before
        view.setFrameSize(CGSize(width: 600, height: 228))
        try snapshot(view, "06-标题区修正前")
        view.theme = GraphCanvasTheme()
        try snapshot(view, "07-标题区修正后")
        view.document = GraphDocument()
        XCTAssertNil(view.minimap)
        try snapshot(view, "05-空态")
    }

    private func snapshot(_ view: GraphCanvasView, _ name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["LABS_PC03_EVIDENCE"] else { return }
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
    }
}
