import Foundation
import XCTest
import LabsAlpha
import LabsGraphCore
import LabsGraphRunner

final class CanvasAnatomyRunnerTests: XCTestCase {
    private struct NoCalls: AlphaTransport {
        let replay: MockAlphaTransport
        var producesMockResults: Bool { true }
        func run(workflowId: String, input: [String: JSONValue], credential: AlphaCredential) async throws -> AlphaRunResult {
            XCTFail("错误连线不得调用传输层")
            return try await replay.run(workflowId: workflowId, input: input, credential: credential)
        }
        func runStream(workflowId: String, input: [String: JSONValue], credential: AlphaCredential) -> AsyncThrowingStream<AlphaStreamEvent, Error> {
            XCTFail("错误连线不得调用传输层")
            return replay.runStream(workflowId: workflowId, input: input, credential: credential)
        }
        func upload(workflowId: String, file: URL, credential: AlphaCredential) async throws -> String {
            XCTFail("错误连线不得上传")
            return try await replay.upload(workflowId: workflowId, file: file, credential: credential)
        }
        func download(fileId: String, workflowId: String?, credential: AlphaCredential) async throws -> (Data, String) {
            XCTFail("错误连线不得下载")
            return try await replay.download(fileId: fileId, workflowId: workflowId, credential: credential)
        }
        func access(workflowId: String, credential: AlphaCredential) async -> AlphaAccessStatus {
            XCTFail("错误连线不得检查访问权限")
            return await replay.access(workflowId: workflowId, credential: credential)
        }
    }

    func testMismatchStopsSimulationLiveReplayAndSingleRunBeforeExecuting() async throws {
        let root = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        let replay = try MockAlphaTransport(directory: root.appendingPathComponent("tests/fixtures/alpha/image"))
        let history = root.appendingPathComponent("apps/macos/.build/pc13-tmp/runner-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: history, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: history) }
        let credentials = InMemoryCredentialStore([InMemoryCredentialStore.key(role: "generate", project: "4076"): ("wf-gen-1", .token("fixture"))])
        let context = RunContext(projectId: "4076", historyDirectory: history, alpha: NoCalls(replay: replay), credentials: credentials)
        let nodes = [GraphNode(id: "source", position: .zero, data: NodeData(defId: "io.image", params: ["value": "示例图片"])),
                     GraphNode(id: "model", position: .zero, data: NodeData(defId: "M1")),
                     GraphNode(id: "out", position: .zero, data: NodeData(defId: "io.output"))]
        let wrong = GraphEdge(id: "bad", source: "source", sourceHandle: "image", target: "model", targetHandle: "brief")
        let downstream = GraphEdge(id: "next", source: "model", sourceHandle: "candidates", target: "out", targetHandle: "result")
        let document = GraphDocument(nodes: nodes, edges: [wrong, downstream])
        let expected = "连线类型不匹配：image → text，请改接或删除这条连线。"
        let runner = WorkflowRunner(executors: ImageSupport.imageExecutors(), configuration: .init(mockDelays: false))
        for mode in [RunMode.simulate, .live] {
            let result = await runner.run(document: document, mode: mode, context: context)
            XCTAssertEqual(result.outputs["model"]?.status, .error)
            XCTAssertEqual(result.outputs["model"]?.notes, expected)
            XCTAssertEqual(result.outputs["model"]?.mock, false)
            XCTAssertEqual(result.outputs["out"]?.notes, "已连接的上游没有可用数据，请检查跳过状态或先运行上游节点。")
        }
        let single = await runner.runNode("model", document: document, context: context)
        XCTAssertEqual(single.output.status, .error)
        XCTAssertEqual(single.output.notes, expected)
        XCTAssertTrue(single.pushedOutputs.isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: history.path).isEmpty)
    }
}
