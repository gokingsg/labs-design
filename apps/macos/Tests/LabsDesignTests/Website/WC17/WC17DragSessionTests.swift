import LabsWebsiteCore
import XCTest
@testable import LabsDesign

@MainActor
final class WC17DragSessionTests: XCTestCase {
    private let preview = WebsiteCanvasDragSession.Preview(name: "验收区块", symbol: "rectangle")

    func testDistanceAndHitTestingInWorkspacePoints() throws {
        let fixture = try WC05Fixture(test: self)
        let first = try fixture.insert("nav")
        _ = try fixture.insert("hero-split")
        let session = geometry(fixture.model)
        let payload = WebsiteCanvasDragSession.Payload.block(first.id)
        let start = CGPoint(x: 300, y: 80)

        session.update(payload, preview: preview, start: start, at: CGPoint(x: 303, y: 80), model: fixture.model)
        XCTAssertNil(session.payload)
        XCTAssertNil(session.preview)
        XCTAssertFalse(session.finish(payload, at: start, model: fixture.model))
        for (point, index) in [(CGPoint(x: 304, y: 80), 0), (CGPoint(x: 300, y: 110), 1),
                               (CGPoint(x: 300, y: 165), 1), (CGPoint(x: 300, y: 190), 1),
                               (CGPoint(x: 300, y: 225), 2), (CGPoint(x: 300, y: 310), 2),
                               (CGPoint(x: 180, y: 225), nil), (CGPoint(x: 601, y: 225), nil),
                               (CGPoint(x: 300, y: 35), nil)] {
            session.update(payload, preview: preview, start: start, at: point, model: fixture.model)
            XCTAssertEqual(session.payload, payload)
            XCTAssertEqual(session.pointer, point)
            XCTAssertEqual(session.insertionIndex, index, "指针 \(point)")
        }
        XCTAssertFalse(session.finish(payload, at: CGPoint(x: 180, y: 225), model: fixture.model))
        XCTAssertNil(session.pointer)
        XCTAssertNil(session.insertionIndex)
        XCTAssertEqual(fixture.model.draft.blocks.first?.id, first.id)
    }

    func testMoveUndoAndBothOriginalGapsAreNoOps() throws {
        let fixture = try WC05Fixture(test: self)
        let first = try fixture.insert("nav")
        let second = try fixture.insert("hero-split")
        let third = try fixture.insert("footer")
        let model = fixture.model
        let session = geometry(model)
        let payload = WebsiteCanvasDragSession.Payload.block(first.id)
        let start = CGPoint(x: 300, y: 75)
        for y in [85, 140, 231] {
            let end = CGPoint(x: 300, y: y)
            session.update(payload, preview: preview, start: start, at: end, model: model)
            XCTAssertEqual(session.finish(payload, at: end, model: model), y == 231)
            XCTAssertNil(session.payload)
        }
        XCTAssertEqual(model.draft.blocks.map(\.id), [second.id, first.id, third.id])
        model.undo()
        XCTAssertEqual(model.draft.blocks.map(\.id), [first.id, second.id, third.id])
        model.undo()
        XCTAssertEqual(model.draft.blocks.map(\.id), [first.id, second.id], "原位放下没有写入撤销栈")
    }

    func testInsertPresetOnEmptyBoardAndBetweenBlocksWithUndo() throws {
        let fixture = try WC05Fixture(test: self)
        let model = fixture.model
        let payload = WebsiteCanvasDragSession.Payload.preset("faq")
        let start = CGPoint(x: 110, y: 200)
        let end = CGPoint(x: 300, y: 120)
        let session = geometry(model)
        session.update(payload, preview: preview, start: start, at: start, model: model)
        XCTAssertNil(session.payload)
        session.update(payload, preview: preview, start: start, at: end, model: model)
        XCTAssertEqual(session.insertionIndex, 0)
        XCTAssertTrue(session.finish(payload, at: end, model: model))
        XCTAssertEqual(model.draft.blocks.map(\.preset), ["faq"])
        model.undo()
        XCTAssertTrue(model.draft.blocks.isEmpty)

        _ = try fixture.insert("hero-split")
        _ = try fixture.insert("footer")
        _ = geometry(model)
        session.update(payload, preview: preview, start: start, at: end, model: model)
        XCTAssertEqual(session.insertionIndex, 1)
        XCTAssertTrue(session.finish(payload, at: CGPoint(x: 300, y: 85), model: model), "松手按最新位置计算")
        XCTAssertEqual(model.draft.blocks.map(\.preset), ["faq", "hero-split", "footer"])
        model.undo()
        XCTAssertEqual(model.draft.blocks.map(\.preset), ["hero-split", "footer"])
    }

    func testNonStructuralStagesAndReadOnlyCannotStartDrag() throws {
        let fixture = try WC05Fixture(test: self)
        let block = try fixture.insert("nav")
        let model = fixture.model
        let session = geometry(model)
        let start = CGPoint(x: 300, y: 100)
        let end = CGPoint(x: 300, y: 250)
        let payload = WebsiteCanvasDragSession.Payload.block(block.id)
        session.update(payload, preview: preview, start: start, at: end, model: model)
        model.stage = .content
        XCTAssertNil(session.payload)
        XCTAssertFalse(session.finish(payload, at: end, model: model))
        for stage in [WebsiteCanvasModel.Stage.content, .design] {
            model.stage = stage
            for source in [payload, .preset("faq")] {
                session.update(source, preview: preview, start: start, at: end, model: model)
                XCTAssertEqual(session.payload, stage == .content && source == payload ? payload : nil)
                session.cancel()
            }
        }
        let readOnly = try WC05Fixture(test: self, writable: false).model
        readOnly.canvasDrag.update(.preset("faq"), preview: preview, start: start, at: end, model: readOnly)
        XCTAssertNil(readOnly.canvasDrag.payload)
    }

    private func geometry(_ model: WebsiteCanvasModel) -> WebsiteCanvasDragSession {
        let session = model.canvasDrag
        session.viewport = CGRect(x: 65, y: 40, width: 535, height: 460)
        session.drawer = CGRect(x: 0, y: 0, width: 220, height: 500)
        session.blockFrames = Dictionary(uniqueKeysWithValues: model.draft.blocks.enumerated().map { index, block in
            (block.id, CGRect(x: 120, y: 60 + index * 115, width: 460, height: 100))
        })
        return session
    }
}
