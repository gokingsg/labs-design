import XCTest
import AppKit
import LabsGraphCore
import LabsGraphCanvas

// PC00 占位测试：画布视图可创建、缩放受限、适应视窗把节点放进可视区。
@MainActor
final class CanvasContractTests: XCTestCase {
    final class Recorder: GraphCanvasDelegate {
        var viewports: [Viewport] = []
        func canvas(_ view: GraphCanvasView, apply command: GraphCommand) {}
        func canvas(_ view: GraphCanvasView, viewportChanged viewport: Viewport) { viewports.append(viewport) }
    }

    private func makeCanvas() -> GraphCanvasView {
        let registry = StaticNodeRegistry([NodeDefinition(id: "lab.m1", title: "M1", group: "生成", defaultWidth: 340)])
        let document = GraphDocument(nodes: [
            GraphNode(id: "a", position: CGPoint(x: 0, y: 0), data: NodeData(defId: "lab.m1")),
            GraphNode(id: "b", position: CGPoint(x: 1600, y: 900), width: 200, height: 100, data: NodeData(defId: "lab.m1"))
        ])
        let view = GraphCanvasView(document: document, registry: registry)
        view.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        return view
    }

    func testZoomIsClampedAndAnchorStaysFixed() {
        let view = makeCanvas()
        let recorder = Recorder()
        view.delegate = recorder
        view.setZoom(10, anchor: nil)
        XCTAssertEqual(view.viewport.zoom, 2)
        view.setZoom(0.01, anchor: CGPoint(x: 100, y: 100))
        XCTAssertEqual(view.viewport.zoom, 0.25)
        let anchor = CGPoint(x: 300, y: 200)
        let before = view.canvasPoint(fromView: anchor)
        view.setZoom(1.3, anchor: anchor)
        let after = view.canvasPoint(fromView: anchor)
        XCTAssertEqual(before.x, after.x, accuracy: 0.001)
        XCTAssertEqual(before.y, after.y, accuracy: 0.001)
        XCTAssertEqual(recorder.viewports.count, 3, "每次视口变化都应通知代理，以便写回草稿")
    }

    func testZoomToFitContainsAllNodes() throws {
        let view = makeCanvas()
        view.zoomToFit()
        for node in view.document.nodes {
            let rect = view.frame(of: node)
            let topLeft = view.viewPoint(fromCanvas: rect.origin)
            let bottomRight = view.viewPoint(fromCanvas: CGPoint(x: rect.maxX, y: rect.maxY))
            XCTAssertTrue(view.bounds.contains(topLeft) && view.bounds.contains(bottomRight), "节点 \(node.id) 应在可视区内")
        }
        XCTAssertEqual(view.frame(of: view.document.nodes[0]).width, 340, "未设宽度时取节点定义的默认宽")
        // 能实际绘制。
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        XCTAssertGreaterThan(rep.pixelsWide, 0)
    }
}
