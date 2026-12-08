import XCTest
import LabsGraphCore
import LabsAlpha

// PC00 占位测试：回放传输读取 tests/fixtures/alpha，结果一律标为模拟。
final class MockTransportTests: XCTestCase {
    static var fixtures: URL {
        URL(fileURLWithPath: #filePath)   // apps/macos/Tests/LabsAlphaTests/<文件>
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("tests/fixtures/alpha")
    }

    private let credential = AlphaCredential.token("fixture-token")

    func testReplaysRunFromStreamAndMarksMock() async throws {
        let transport = try MockAlphaTransport(directory: Self.fixtures)
        let result = try await transport.run(workflowId: "fixture-image", input: ["brief": "主视觉"], credential: credential)
        XCTAssertEqual(result.status, .succeeded)
        XCTAssertTrue(result.mock, "回放结果必须标为模拟")
        XCTAssertEqual(result.requestId, "fixture-req-1")
        XCTAssertEqual(result.elapsedMs, 1200)
        XCTAssertEqual(result.outputs["images"]?.arrayValue?.first?["fileId"], "fixture-file-1")
        XCTAssertEqual(transport.calls.first?.input["brief"], "主视觉")
    }

    func testStreamStopsAtTerminalFrame() async throws {
        let transport = try MockAlphaTransport(directory: Self.fixtures)
        var names: [String] = []
        for try await event in transport.runStream(workflowId: "fixture-denied", input: [:], credential: credential) { names.append(event.name) }
        XCTAssertEqual(names, ["auth.denied"])
        let result = try await transport.run(workflowId: "fixture-denied", input: [:], credential: credential)
        XCTAssertEqual(result.status, .aborted)
        XCTAssertEqual(result.errorMessage, "账号无权运行该工作流")
    }

    func testUploadDownloadAccessAndMissingFixture() async throws {
        let transport = try MockAlphaTransport(directory: Self.fixtures)
        let fileId = try await transport.upload(workflowId: "fixture-image", file: URL(fileURLWithPath: "/tmp/a.png"), credential: credential)
        XCTAssertEqual(fileId, "fixture-upload-1")
        let (data, mime) = try await transport.download(fileId: "fixture-file-1", workflowId: nil, credential: credential)
        XCTAssertEqual(mime, "image/png")
        XCTAssertEqual(Array(data.prefix(4)), [0x89, 0x50, 0x4E, 0x47])
        let granted = await transport.access(workflowId: "fixture-image", credential: credential)
        let denied = await transport.access(workflowId: "fixture-denied", credential: credential)
        let unknown = await transport.access(workflowId: "nope", credential: credential)
        XCTAssertEqual(granted, .accepted)
        XCTAssertEqual(denied, .accountDenied)
        XCTAssertEqual(unknown, .unreachable)
        do {
            _ = try await transport.run(workflowId: "nope", input: [:], credential: credential)
            XCTFail("缺夹具应报错")
        } catch let error as AlphaError {
            XCTAssertEqual(error, .noFixture(workflowId: "nope", operation: "run"))
        }
    }

    func testTerminalRulesMatchWorkflowStreamJS() {
        let ok = AlphaStreamEvent(name: "workflow.completed", data: ["status": "completed", "outputs": ["a": 1]])
        XCTAssertEqual(ok.terminalResult(requestId: "r", mock: false)?.status, .succeeded)
        let failed = AlphaStreamEvent(name: "workflow.completed", data: ["status": "failed", "error": ["message": "超时"]])
        XCTAssertEqual(failed.terminalResult(requestId: nil, mock: false)?.status, .aborted)
        XCTAssertEqual(failed.terminalResult(requestId: nil, mock: false)?.errorMessage, "超时")
        XCTAssertNil(AlphaStreamEvent(name: "node.finished", data: [:]).terminalResult(requestId: nil, mock: false))
        XCTAssertNotNil(AlphaStreamEvent(name: "input.required", data: [:]).terminalResult(requestId: nil, mock: false))
    }
}

final class StreamMockFlagTests: XCTestCase {
    func testReplayStreamFramesCarryMockFlag() async throws {
        let transport = MockAlphaTransport(fixtures: ["wf-s": ["workflowId": "wf-s", "stream": [
            ["event": "node.debug", "data": ["id": "n1"]],
            ["event": "workflow.completed", "data": ["status": "completed", "outputs": ["a": 1]]]]]])
        XCTAssertTrue(transport.producesMockResults)
        var frames: [AlphaStreamEvent] = []
        for try await frame in transport.runStream(workflowId: "wf-s", input: [:], credential: .token("tok-test")) { frames.append(frame) }
        XCTAssertFalse(frames.isEmpty)
        XCTAssertTrue(frames.allSatisfy(\.mock), "回放的每一帧都必须标为模拟")
        XCTAssertEqual(frames.last?.terminalResult(requestId: nil)?.mock, true)
    }

    func testRealFrameDefaultsToNotMock() {
        XCTAssertFalse(AlphaStreamEvent(name: "workflow.completed", data: [:]).mock)
        XCTAssertFalse(URLSessionAlphaTransport().producesMockResults, "真实传输不得标为模拟")
    }
}
