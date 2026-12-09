import AppKit
import LabsGraphCanvas
import LabsGraphCore
import XCTest
@testable import LabsDesign

@MainActor
final class CanvasPageEditTests: XCTestCase {
    func testSearchUsesTrimmedCaseInsensitiveTitleOrID() {
        XCTAssertEqual(CanvasLibrary.search(" \nIO.BRIEF  ").flatMap(\.ready).map(\.id), ["io.brief"])
        XCTAssertEqual(CanvasLibrary.search("输入 · Brief").flatMap(\.ready).map(\.id), ["io.brief"])
        XCTAssertEqual(CanvasLibrary.search("m2.FINISH").flatMap(\.ready).map(\.id), ["M2.finish"])
        XCTAssertTrue(CanvasLibrary.search("G1").isEmpty, "内部能力不出现在节点库")
        XCTAssertTrue(CanvasLibrary.search("not-a-node").isEmpty)
        XCTAssertEqual(CanvasLibrary.templates(" \n svg ").map(\.id), ["labs-vector"])
        XCTAssertTrue(CanvasLibrary.templates("labs-vector").isEmpty, "源模板搜索只匹配标题")
    }

    func testGroupsCountOnlyFilteredUnavailableItems() {
        let groups = CanvasLibrary.search("  ")
        XCTAssertEqual(groups.map(\.title), ["输入与输出", "功能模块", "真实执行"])
        XCTAssertEqual(groups.map { $0.waiting.count }, [2, 7, 0])
        XCTAssertEqual(groups.map { $0.ready.count }, [5, 12, 2])
        XCTAssertEqual(CanvasLibrary.search("M3").flatMap(\.waiting).map(\.id), ["M3"])
        XCTAssertEqual(CanvasLibrary.templates("").count, 5)
    }

    func testClickUsesViewportCenterSourceOffsetAndDefaultWidth() throws {
        let (model, view) = makeCanvas()
        XCTAssertTrue(model.addAtCenter("io.brief"))
        let node = try XCTUnwrap(model.document.nodes.first)
        XCTAssertEqual(node.position, CGPoint(x: 20, y: 90))
        // PC12 实测修正：网页默认宽放不下节点体，新放置的节点至少 nodePlacedMinimumWidth。
        XCTAssertEqual(node.style?.width, max(NodeCatalog.standard.definition("io.brief")?.defaultWidth ?? 0, Double(Labs.nodePlacedMinimumWidth)))
        XCTAssertTrue(node.id.hasPrefix("iobrief_"))
        XCTAssertEqual(model.selection, [node.id])
        XCTAssertEqual(view.selectedNodeIDs, [node.id])
        model.undo()
        XCTAssertTrue(model.document.nodes.isEmpty)
        XCTAssertTrue(view.selectedNodeIDs.isEmpty)
        XCTAssertTrue(model.selection.isEmpty)
    }

    func testDragPayloadAndDropAtFlippedZoomedPoint() async throws {
        let (model, view) = makeCanvas()
        let payload = await CanvasNodeDrag.definitionID(from: CanvasNodeDrag.provider("io.image"))
        XCTAssertTrue(model.dropNode(try XCTUnwrap(payload), atViewPoint: CGPoint(x: 155, y: 125)))
        let node = try XCTUnwrap(model.document.nodes.first)
        XCTAssertEqual(node.position, CGPoint(x: 60, y: 47.5))
        XCTAssertEqual(view.viewPoint(fromCanvas: node.position), CGPoint(x: 155, y: 125))
        XCTAssertEqual(model.selection, [node.id])
        XCTAssertFalse(model.dropNode("M3", atViewPoint: CGPoint(x: 100, y: 100)))
        XCTAssertFalse(model.dropNode("G1", atViewPoint: CGPoint(x: 100, y: 100)))
        XCTAssertFalse(model.dropNode("io.brief", atViewPoint: CGPoint(x: -1, y: 20)))
        XCTAssertEqual(model.document.nodes.count, 1)
    }

    func testParamBypassAndMultiDeleteAreReversible() throws {
        let (model, view) = makeCanvas()
        let brief = NodeCatalog.makeNode(definitionID: "io.brief", position: .zero)
        let output = NodeCatalog.makeNode(definitionID: "io.output", position: .zero)
        let edge = GraphEdge(id: "e1", source: brief.id, sourceHandle: "text", target: output.id, targetHandle: "result")
        let spec = try XCTUnwrap(NodeCatalog.standard.definition("io.brief")?.param)
        let key = CanvasParamField.storageKey(for: spec)
        XCTAssertEqual(key, "value")
        view.delegate?.canvas(view, apply: .batch([.addNodes([brief, output]), .connect(edge)]))
        model.updateParams(brief.id, patch: ["preserved": 7])
        model.updateParams(brief.id, patch: [key: "活动 Brief"])
        XCTAssertEqual(model.document.nodes.first?.data.params, [key: "活动 Brief", "preserved": 7])
        model.setBypass(brief.id, enabled: true)
        XCTAssertEqual(model.document.nodes.first?.data.bypass, true)
        model.updateParams(brief.id, patch: [key: "不可编辑"])
        XCTAssertEqual(model.document.nodes.first?.data.params[key], "活动 Brief")
        view.setSelection(nodes: [brief.id, output.id])
        XCTAssertEqual(model.selection, [brief.id, output.id])
        model.deleteSelection()
        XCTAssertTrue(view.document.nodes.isEmpty)
        XCTAssertTrue(view.document.edges.isEmpty)
        model.undo()
        XCTAssertEqual(model.document.nodes.count, 2)
        XCTAssertEqual(model.document.edges, [edge])
        model.undo()
        XCTAssertEqual(model.document.nodes.first?.data.bypass, false)
        model.undo()
        XCTAssertEqual(model.document.nodes.first?.data.params, ["preserved": 7])
        model.redo()
        XCTAssertEqual(model.document.nodes.first?.data.params[key], "活动 Brief")
    }

    func testEveryTemplateAddsExpectedGraphAndUndoesAsOneCommand() {
        let expected = ["labs-fusion": [5, 4], "labs-presentation": [4, 4], "labs-kv": [4, 3],
                        "labs-rationale": [4, 3], "labs-vector": [4, 3]]
        for template in GraphTemplates.all {
            let (model, view) = makeCanvas()
            model.insertTemplate(template)
            XCTAssertEqual([view.document.nodes.count, view.document.edges.count], expected[template.id], template.id)
            XCTAssertNil(model.notice, "\(template.id): \(model.notice?.text ?? "")")
            model.undo()
            XCTAssertTrue(view.document.nodes.isEmpty)
            XCTAssertTrue(view.document.edges.isEmpty)
            XCTAssertFalse(model.canUndo)
        }
    }

    func testClearAndUndoPreserveViewportAndEdges() throws {
        let (model, view) = makeCanvas()
        model.insertTemplate(try XCTUnwrap(GraphTemplates.template("labs-vector")))
        let before = model.document
        model.clear()
        XCTAssertTrue(model.document.nodes.isEmpty)
        XCTAssertTrue(model.document.edges.isEmpty)
        model.undo()
        XCTAssertEqual(model.document, before)
        XCTAssertEqual(view.document, before)
    }

    func testRejectedDelegateCommandReportsReasonWithoutHistory() {
        let (model, view) = makeCanvas()
        view.delegate?.canvas(view, apply: .connect(GraphEdge(id: "e", source: "missing", sourceHandle: nil,
                                                           target: "also-missing", targetHandle: nil)))
        XCTAssertEqual(model.notice?.text, "连线节点不存在。")
        XCTAssertFalse(model.canUndo)
    }

    func testRunCountsIgnoreMissingAndUnstartedNodes() {
        let counts = CanvasRunCounts(status: ["a": .running, "b": .done, "c": .review, "d": .error,
                                               "e": .queued, "f": .skipped, "deleted": .error],
                                     nodeIDs: ["a", "b", "c", "d", "e", "f"])
        XCTAssertEqual(counts.running, 1)
        XCTAssertEqual(counts.completed, 2)
        XCTAssertEqual(counts.failed, 1)
    }

    private func makeCanvas() -> (CanvasPageModel, GraphCanvasView) {
        let model = CanvasPageModel()
        let view = GraphCanvasView(registry: NodeCatalog.standard)
        view.frame = CGRect(x: 0, y: 0, width: 550, height: 420)
        model.attach(view)
        view.setZoom(2, anchor: .zero)
        view.pan(by: CGPoint(x: 35, y: 30))
        return (model, view)
    }
}
