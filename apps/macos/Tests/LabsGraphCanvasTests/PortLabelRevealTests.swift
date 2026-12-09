import AppKit
import XCTest
import LabsGraphCore
@testable import LabsGraphCanvas

/// 端口说明默认隐藏；悬停端口时本节点说明从上到下依次亮起，拖连线时全图亮起（参考 Weavy，2026-12-09）。
@MainActor
final class PortLabelRevealTests: XCTestCase {
    private func makeCanvas() -> GraphCanvasView {
        let def = NodeDefinition(id: "可用", title: "测试节点", group: "测试",
                                 inputs: [PortSpec(name: "甲", type: .image), PortSpec(name: "乙", type: .text)],
                                 outputs: [PortSpec(name: "输出", type: .image)], executor: .local)
        let nodes = [GraphNode(id: "a", position: CGPoint(x: 20, y: 20), data: NodeData(defId: def.id)),
                     GraphNode(id: "b", position: CGPoint(x: 360, y: 100), data: NodeData(defId: def.id))]
        let view = GraphCanvasView(document: GraphDocument(nodes: nodes, edges: []), registry: StaticNodeRegistry([def]))
        view.frame = CGRect(x: 0, y: 0, width: 800, height: 500)
        return view
    }
    private func hover(_ view: GraphCanvasView, _ point: CGPoint?) {
        view.hoverPoint = point; view.refreshHover()
    }

    func testLabelsHiddenUntilPortHoverThenRevealTopToBottom() throws {
        let view = makeCanvas()
        let theme = view.theme
        XCTAssertTrue(view.portLabels.states.isEmpty, "默认不显示端口说明")
        hover(view, CGPoint(x: 120, y: 60))
        XCTAssertTrue(view.portLabels.states.isEmpty, "悬停节点本身不亮起")
        let port = try XCTUnwrap(view.portCenter(nodeID: "a", direction: .input, name: "乙"))
        hover(view, view.viewPoint(fromCanvas: port))
        XCTAssertEqual(view.portLabels.states["a"]?.visible, true)
        XCTAssertNil(view.portLabels.states["b"], "只亮起悬停所在节点")
        let since = try XCTUnwrap(view.portLabels.states["a"]?.since)
        let order = CanvasPortLabelReveal.order(of: try XCTUnwrap(view.scene.nodeByID["a"]))
        XCTAssertEqual(order["in|甲"], 0); XCTAssertEqual(order["out|输出"], 1); XCTAssertEqual(order["in|乙"], 2)
        // 依次出现：同一时刻上方端口比下方端口更显。
        let mid = since + theme.portLabelStagger * 1.5
        let first = view.portLabels.appearance(node: "a", rank: 0, now: mid, theme: theme, reduceMotion: false)
        let last = view.portLabels.appearance(node: "a", rank: 2, now: mid, theme: theme, reduceMotion: false)
        XCTAssertGreaterThan(first.alpha, last.alpha)
        XCTAssertEqual(last.alpha, 0)
        let end = since + theme.portLabelStagger * 2 + theme.portLabelRevealDuration
        XCTAssertEqual(view.portLabels.appearance(node: "a", rank: 2, now: end, theme: theme, reduceMotion: false).alpha, 1)
        XCTAssertNotNil(view.portLabelTimer, "动画进行中靠计时器刷新")
    }

    func testLeavingPortFadesAfterGraceAndMovingBetweenPortsKeepsLabels() throws {
        let view = makeCanvas()
        let a = try XCTUnwrap(view.portCenter(nodeID: "a", direction: .input, name: "甲"))
        let b = try XCTUnwrap(view.portCenter(nodeID: "a", direction: .input, name: "乙"))
        hover(view, view.viewPoint(fromCanvas: a))
        let since = try XCTUnwrap(view.portLabels.states["a"]?.since)
        hover(view, CGPoint(x: 120, y: 60))
        XCTAssertEqual(view.portLabels.states["a"]?.visible, true, "宽限内仍亮着")
        hover(view, view.viewPoint(fromCanvas: b))
        XCTAssertEqual(view.portLabels.states["a"]?.since, since, "同一节点端口之间移动不重播动画")
        hover(view, nil)
        view.updatePortLabels(now: CACurrentMediaTime() + view.theme.portLabelHoverGrace + 0.01)
        XCTAssertEqual(view.portLabels.states["a"]?.visible, false, "宽限结束后淡出")
    }

    func testWireDragRevealsEveryNode() throws {
        let view = makeCanvas()
        let output = try XCTUnwrap(view.portCenter(nodeID: "a", direction: .output, name: "输出"))
        view.beginEditing(at: view.viewPoint(fromCanvas: output), modifiers: [])
        guard case .wire = view.editGesture else { return XCTFail("应开始连线拖拽") }
        XCTAssertEqual(Set(view.portLabels.states.filter { $0.value.visible }.keys), ["a", "b"])
        view.cancelEditing()
        XCTAssertEqual(view.portLabels.states["b"]?.visible, false, "结束拖拽后其它节点隐藏")
        XCTAssertEqual(view.portLabels.states["a"]?.visible, true, "指针仍停在起点端口上，本节点保持亮起")
    }
}
