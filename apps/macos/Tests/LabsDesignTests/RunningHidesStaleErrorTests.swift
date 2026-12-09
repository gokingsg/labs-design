import LabsGraphCore
import XCTest
@testable import LabsDesign

/// 运行中的节点不能同时显示上一次的失败原因（2026-12-09 用户反馈）。
@MainActor
final class RunningHidesStaleErrorTests: XCTestCase {
    func testActiveNodeHidesPreviousErrorNotesAndResult() {
        let failed = NodeOutput(status: .error, notes: "请在「Alpha 接入」登录 Alpha。", mock: false)
        XCTAssertNil(CanvasNodeBody.shownNotes(failed, active: true))
        XCTAssertFalse(CanvasNodeBody.showsPreviousResult(failed, active: true))
        XCTAssertEqual(CanvasNodeBody.shownNotes(failed, active: false), failed.notes, "运行结束后照常显示失败原因")
        XCTAssertTrue(CanvasNodeBody.showsPreviousResult(failed, active: false))
    }

    /// 图片结果附带的长说明只在预览窗口显示；纯文字结果仍在节点里显示（2026-12-09）。
    func testImageResultTextMovesToSidebar() {
        let refine = CanvasBodyResult(.object(["candidates": .array([.object(["url": .string("/api/history/r/1.png")])]),
                                               "prompt": .string("Refine and enhance …")]))
        XCTAssertNotNil(refine.text)
        XCTAssertFalse(CanvasBodyResult.textBelongsInNode(refine))
        let rationale = CanvasBodyResult(.object(["text": .string("设计说明")]))
        XCTAssertTrue(CanvasBodyResult.textBelongsInNode(rationale))
    }

    func testActiveNodeKeepsPreviousSuccessfulResultWithoutOldNotes() {
        let done = NodeOutput(status: .done, notes: "alphamate workflow 1 · 12s", mock: false, result: .object([:]))
        XCTAssertNil(CanvasNodeBody.shownNotes(done, active: true))
        XCTAssertTrue(CanvasNodeBody.showsPreviousResult(done, active: true))
    }
}
