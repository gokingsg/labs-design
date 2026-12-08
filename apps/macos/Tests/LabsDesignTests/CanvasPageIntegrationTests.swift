import AppKit
import LabsGraphCanvas
import LabsGraphCore
import XCTest
@testable import LabsDesign

// PC03 × PC06 集成：画布转发的复制、粘贴、撤销、重做与拒绝提示由页面执行。
@MainActor
final class CanvasPageIntegrationTests: XCTestCase {
    private func makeCanvas() -> (CanvasPageModel, GraphCanvasView) {
        let model = CanvasPageModel()
        let view = GraphCanvasView(registry: NodeCatalog.standard)
        view.frame = CGRect(x: 0, y: 0, width: 900, height: 600)
        model.attach(view)
        return (model, view)
    }

    func testCopyPasteUndoRedoThroughCanvasDelegate() throws {
        let (model, view) = makeCanvas()
        XCTAssertTrue(model.addAtCenter("io.brief"))
        let original = try XCTUnwrap(model.document.nodes.first?.id)
        model.canvasCopy(view, selection: [original])
        model.canvasPaste(view)
        XCTAssertEqual(model.document.nodes.count, 2)
        let pasted = model.document.nodes.map(\.id).filter { $0 != original }
        XCTAssertEqual(model.selection, Set(pasted), "粘贴后选中新节点")
        XCTAssertEqual(view.selectedNodeIDs, Set(pasted))
        XCTAssertEqual(view.document.nodes.count, 2, "画布显示与编辑器一致")
        model.canvasUndo(view)
        XCTAssertEqual(model.document.nodes.map(\.id), [original])
        XCTAssertEqual(view.document.nodes.count, 1)
        model.canvasRedo(view)
        XCTAssertEqual(model.document.nodes.count, 2)
    }

    func testPasteWithoutCopyDoesNothing() {
        let (model, view) = makeCanvas()
        model.canvasPaste(view)
        XCTAssertTrue(model.document.nodes.isEmpty)
    }

    func testConnectionRejectedShowsNotice() {
        let (model, view) = makeCanvas()
        model.canvas(view, connectionRejected: "输入口已占用")
        XCTAssertEqual(model.notice?.text, "输入口已占用")
    }
}
