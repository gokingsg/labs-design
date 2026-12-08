import XCTest
import LabsGraphCore

final class CanvasAnatomyEditorTests: XCTestCase {
    func testDraftAcceptsMismatchButPublishRefusesSameEdge() throws {
        let brief = GraphNode(id: "brief", position: .zero, data: NodeData(defId: "io.brief"))
        let model = GraphNode(id: "model", position: .zero, data: NodeData(defId: "M2"))
        let invalid = GraphEdge(id: "invalid", source: brief.id, sourceHandle: "text", target: model.id, targetHandle: "image")
        var editor = GraphEditor(document: GraphDocument(nodes: [brief, model]))
        XCTAssertTrue(try editor.apply(.connect(invalid)))
        XCTAssertEqual(editor.document.edges, [invalid])
        XCTAssertThrowsError(try GraphCompiler.compileGraph(editor.document)) {
            XCTAssertEqual(($0 as? GraphRuleError)?.message, "连线端口不存在或类型不匹配。")
        }
        XCTAssertTrue(editor.undo())
        XCTAssertTrue(editor.document.edges.isEmpty)
    }
}
