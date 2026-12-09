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

    /// 数据框内只用右上角小点表示状态，运行中一律为运行态（不显示旧状态）。
    func testStatusDotFollowsActiveRun() {
        let failed = NodeOutput(status: .error, notes: "x", mock: false)
        XCTAssertEqual(CanvasNodeBody.dotStatus(failed, active: true), .running)
        XCTAssertEqual(CanvasNodeBody.dotStatus(failed, active: false), .error)
    }

    func testActiveNodeKeepsPreviousSuccessfulResultWithoutOldNotes() {
        let done = NodeOutput(status: .done, notes: "alphamate workflow 1 · 12s", mock: false, result: .object([:]))
        XCTAssertNil(CanvasNodeBody.shownNotes(done, active: true))
        XCTAssertTrue(CanvasNodeBody.showsPreviousResult(done, active: true))
    }
}
