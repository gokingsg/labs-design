import AppKit
import XCTest
import LabsGraphCore
@testable import LabsGraphCanvas

@MainActor
final class CanvasAnatomyTests: XCTestCase {
    private final class Host: GraphCanvasDelegate {
        var editor: GraphEditor
        var commands: [GraphCommand] = []
        @MainActor init(_ view: GraphCanvasView) { editor = GraphEditor(document: view.document, registry: view.registry) }
        func canvas(_ view: GraphCanvasView, apply command: GraphCommand) {
            commands.append(command)
            do {
                try editor.apply(command)
                MainActor.assumeIsolated { view.document = editor.document }
            } catch { XCTFail(error.localizedDescription) }
        }
    }

    private func fixture() -> GraphCanvasView {
        let output = PortSpec(name: "图片", type: .image, optional: false)
        let inputs = [PortSpec(name: "蒙版", type: .mask, optional: true),
                      PortSpec(name: "提示词", type: .text, optional: false),
                      PortSpec(name: "参考图", type: .image, optional: true, multi: true),
                      PortSpec(name: "区域", type: .regions, optional: true)]
        let registry = StaticNodeRegistry([
            NodeDefinition(id: "source", title: "图片来源", group: "本地", outputs: [output], executor: .local),
            NodeDefinition(id: "sink", title: "示例 · 端口状态", group: "本地", summary: "离屏示意，未执行",
                           inputs: inputs, executor: .alpha(role: "fixture"))
        ])
        let nodes = [GraphNode(id: "a", position: CGPoint(x: 35, y: 115), data: NodeData(defId: "source")),
                     GraphNode(id: "b", position: CGPoint(x: 35, y: 265), data: NodeData(defId: "source")),
                     GraphNode(id: "target", position: CGPoint(x: 530, y: 30), width: 250, height: 330, data: NodeData(defId: "sink"))]
        let view = GraphCanvasView(document: GraphDocument(nodes: nodes), registry: registry)
        view.frame = CGRect(x: 0, y: 0, width: 840, height: 455)
        return view
    }

    func testExternalSquareHitWireAnchorAndMultiAppend() throws {
        let view = fixture(), host = Host(view)
        view.delegate = host
        let target = try XCTUnwrap(view.scene.nodeByID["target"])
        let first = try XCTUnwrap(target.ports.first)
        XCTAssertEqual(first.center, CGPoint(x: target.frame.minX, y: target.frame.minY + 91))
        XCTAssertEqual(first.hitFrame(radius: view.theme.portHitRadius).size, CGSize(width: 32, height: 32))
        XCTAssertEqual(first.labelFrame.maxX, target.frame.minX - 20)
        XCTAssertEqual(target.ports[1].center.y - first.center.y, 60)
        XCTAssertEqual(target.bodyFrame.minY - target.frame.minY, 59)
        XCTAssertTrue(view.scene.nodeBounds.contains(first.labelFrame))
        XCTAssertEqual(view.hitTest(at: CGPoint(x: first.center.x - 15, y: first.center.y + 15)), .port(first.id))
        let input = target.ports[2]
        for id in ["a", "b"] {
            let port = try XCTUnwrap(view.scene.nodeByID[id]?.port(.output, "图片"))
            view.beginEditing(at: CGPoint(x: port.center.x + 13, y: port.center.y + 13), modifiers: [])
            guard case .wire(let drag) = view.editGesture else { return XCTFail("边缘命中没有开始拖线") }
            XCTAssertEqual(drag.start, port.anchor(radius: view.theme.portRadius))
            let outsideTarget = CGPoint(x: input.center.x - 14, y: input.center.y)
            view.updateEditing(at: outsideTarget, modifiers: [])
            view.finishEditing(at: outsideTarget, modifiers: [])
        }
        XCTAssertEqual(view.document.edges.map(\.source), ["a", "b"])
        XCTAssertEqual(view.scene.nodeByID["target"]?.ports[2].state.count, 2)
        XCTAssertTrue(host.commands.allSatisfy { if case .connect = $0 { return true }; return false })
    }

    func testMenuItemsUseUndoableEditingAndExistingSelection() throws {
        let view = fixture(), host = Host(view)
        view.delegate = host
        let original = view.document
        let node = try XCTUnwrap(view.scene.nodeByID["a"])
        let point = CGPoint(x: node.menuFrame.midX, y: node.menuFrame.midY)
        XCTAssertEqual(view.menuNode(at: point)?.id, node.id)
        let items = view.nodeMenu(for: node).items
        XCTAssertEqual(items.map(\.title), ["旁路", "复制", "删除", "在属性栏查看"])
        view.performNodeMenuItem(items[0])
        XCTAssertEqual(host.commands.last, .setBypass([node.id], true))
        XCTAssertTrue(host.editor.undo())
        view.document = host.editor.document
        view.performNodeMenuItem(items[1])
        let duplicate = try XCTUnwrap(view.document.nodes.last)
        XCTAssertNotEqual(duplicate.id, node.id)
        XCTAssertEqual(duplicate.data, node.node.data)
        XCTAssertEqual(host.commands.last, .addNodes([duplicate]))
        XCTAssertTrue(host.editor.undo())
        view.document = host.editor.document
        view.performNodeMenuItem(items[2])
        XCTAssertEqual(host.commands.last, .removeNodes([node.id]))
        XCTAssertTrue(host.editor.undo())
        view.document = host.editor.document
        view.performNodeMenuItem(items[3])
        XCTAssertEqual(view.selectedNodeIDs, [node.id])
        XCTAssertEqual(view.document, original)
        XCTAssertFalse(host.editor.canUndo, "查看属性是选中，不改草稿")
    }

    func testEdgeSelectionAndDeleteAtNewAnchorGeometry() throws {
        let view = fixture()
        let edge = GraphEdge(id: "wire", source: "a", sourceHandle: "图片", target: "target", targetHandle: "参考图")
        view.document.edges = [edge]
        let host = Host(view)
        view.delegate = host
        let layout = try XCTUnwrap(view.scene.edgeByID[edge.id])
        let point = CGPoint(x: (layout.start.x + layout.end.x) / 2, y: (layout.start.y + layout.end.y) / 2)
        view.beginEditing(at: point, modifiers: [])
        view.finishEditing(at: point, modifiers: [])
        XCTAssertEqual(view.selectedEdgeID, edge.id)
        let key = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                               windowNumber: 0, context: nil, characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}",
                                               isARepeat: false, keyCode: 51))
        XCTAssertTrue(view.handleEditKey(key))
        XCTAssertEqual(host.commands, [.disconnect([edge.id])])
        XCTAssertTrue(view.document.edges.isEmpty)
        XCTAssertTrue(host.editor.undo())
        XCTAssertEqual(host.editor.document.edges, [edge])
    }

    func testOutputPortsNeverShowRequiredMark() throws {
        let view = fixture()
        let output = try XCTUnwrap(view.scene.nodeByID["a"]?.port(.output, "图片"))
        XCTAssertFalse(output.isRequired)
        XCTAssertFalse(output.isFilled, "未连输出应为空心")
        XCTAssertEqual(output.label.value, "图片")
        view.document.edges = [GraphEdge(id: "wire", source: "a", sourceHandle: "图片", target: "target", targetHandle: "参考图")]
        let connected = try XCTUnwrap(view.scene.nodeByID["a"]?.port(.output, "图片"))
        XCTAssertTrue(connected.isFilled, "已连输出应为实心")
        XCTAssertFalse(connected.isRequired)
        XCTAssertEqual(connected.label.value, "图片")
    }

    func testPortStatesErrorTooltipAndEvidence() throws {
        let view = fixture()
        view.document.edges = [
            GraphEdge(id: "good", source: "a", sourceHandle: "图片", target: "target", targetHandle: "参考图"),
            GraphEdge(id: "bad", source: "b", sourceHandle: "图片", target: "target", targetHandle: "区域"),
        ]
        let ports = try XCTUnwrap(view.scene.nodeByID["target"]?.ports)
        XCTAssertFalse(ports[0].isRequired)
        XCTAssertTrue(ports[1].isRequired)
        XCTAssertEqual(ports[1].label.value, "提示词*")
        XCTAssertEqual(ports.map(\.state.count), [0, 0, 1, 1])
        XCTAssertEqual(ports[3].state.typeError, "类型不匹配：image → regions")
        let path = try XCTUnwrap(view.scene.edgeByID["bad"])
        XCTAssertEqual(path.typeError, ports[3].state.typeError)
        view.updateHover(at: ports[3].center)
        XCTAssertEqual(view.toolTip, path.typeError)
        let middle = CGPoint(x: (path.start.x + path.end.x) / 2, y: (path.start.y + path.end.y) / 2)
        view.updateHover(at: CGPoint(x: middle.x, y: middle.y + 14))
        XCTAssertEqual(view.hoveredItem, .edge("bad"), "超出旧 20 点命中带，仍命中 40 点命中带")
        XCTAssertEqual(view.toolTip, path.typeError)
        view.updateHover(at: nil)
        XCTAssertNil(view.toolTip)
        try snapshot(view, "03-端口状态", crop: CGRect(x: 420, y: 18, width: 370, height: 325))
        try snapshot(view, "04-错误连线")
        view.setSelection(nodes: [], edge: "good")
        XCTAssertEqual(view.selectedEdgeID, "good")
        try snapshot(view, "05-选中连线")
    }

    private func snapshot(_ view: GraphCanvasView, _ name: String, crop: CGRect? = nil) throws {
        guard let directory = ProcessInfo.processInfo.environment["LABS_PC13_EVIDENCE"] else { return }
        let area = crop ?? view.bounds
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(area.width), pixelsHigh: Int(area.height),
                                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                   isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        bitmap.size = area.size
        view.cacheDisplay(in: area, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
    }
}
