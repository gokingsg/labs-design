import Foundation
import LabsAlpha
import LabsGraphCore
import LabsGraphRunner
import XCTest

final class PresentationStreamTests: XCTestCase {
  func testFailedReplayPreservesFinishedNodesAndMock() async throws {
    let root = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    let transport = try MockAlphaTransport(directory: root.appendingPathComponent("tests/fixtures/alpha/presentation"))
    let result = try await PresentationStream.collect(transport.runStream(workflowId: "pc05b-stream-example", input: ["brief": "示例"], credential: .token("test")))
    XCTAssertEqual(result.terminal.status, .aborted)
    XCTAssertTrue(result.terminal.mock)
    XCTAssertEqual(result.terminal.errorMessage, "样例失败")
    XCTAssertEqual(result.terminal.requestId, "example")
    XCTAssertEqual(result.nodes["art_1"]?["fields"]?["name"], "示例风格")
    XCTAssertEqual(result.nodes["hero_1"]?["files"]?.arrayValue?.first?["id"], "sample-image")
    XCTAssertEqual(result.timing["art_1"], 1.0)
    XCTAssertEqual(transport.calls.first?.input["brief"], "示例")
  }

  func testInterruptedStreamKeepsNodeOutput() async throws {
    let stream = AsyncThrowingStream<AlphaStreamEvent, Error> { continuation in
      continuation.yield(AlphaStreamEvent(name: "node.debug", data: ["id": "cover_1", "groups": [["id": "llm:output:page", "children": [["type": "text", "title": "已完成"]]]]], mock: true))
      continuation.finish(throwing: AlphaTransportError.streamEnded)
    }
    let result = try await PresentationStream.collect(stream)
    XCTAssertEqual(result.terminal.status, .aborted)
    XCTAssertEqual(result.terminal.errorMessage, "平台连接提前结束，未收到完成事件。")
    XCTAssertTrue(result.terminal.mock)
    XCTAssertEqual(result.nodes["cover_1"]?["text"], "已完成")
  }

  func testMixedFrameMockIsPreserved() async throws {
    let stream = AsyncThrowingStream<AlphaStreamEvent, Error> { continuation in
      continuation.yield(AlphaStreamEvent(name: "node.debug", data: ["id": "art_1"], mock: true))
      continuation.yield(AlphaStreamEvent(name: "workflow.completed", data: ["status": "succeeded"], mock: false))
      continuation.finish()
    }
    let result = try await PresentationStream.collect(stream)
    XCTAssertTrue(result.terminal.mock)
  }
}
