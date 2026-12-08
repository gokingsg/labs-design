import Foundation
import XCTest
import LabsAlpha
import LabsGraphCore
import LabsGraphRunner

/// 集成验收（2026-12-08，集成负责人）：内置模板在回放下按「整图真实运行」跑通。
/// 传输层是 `MockAlphaTransport`，夹具为手写样例，所有平台结果必须标 `mock = true`。
final class IntegrationTemplateLiveTests: XCTestCase {
    private var root: URL { (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() } }
    private static let png = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAAEklEQVR4nGNQcGj4j4wZSBcAAONpHfG/AzBtAAAAAElFTkSuQmCC"

    private final class Recorder: RunObserver, @unchecked Sendable {
        private let lock = NSLock()
        private var statuses: [(String, RunStatus)] = []
        var order: [String] { lock.withLock { statuses.filter { $0.1 == .running }.map(\.0) } }
        func runner(_ id: String, status: RunStatus) { lock.withLock { statuses.append((id, status)) } }
        func runner(_ id: String, output: NodeOutput) {}
        func runnerLog(_ line: String) {}
    }

    /// 合并 image/ 与 presentation/ 两个回放目录（只读顶层 *.json，与 `MockAlphaTransport(directory:)` 一致）。
    private func transport() throws -> MockAlphaTransport {
        var table: [String: [String: JSONValue]] = [:]
        for name in ["image", "presentation"] {
            let dir = root.appendingPathComponent("tests/fixtures/alpha/\(name)")
            for file in try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
                where file.pathExtension == "json" {
                let object = try XCTUnwrap(JSONValue.parse(Data(contentsOf: file)).objectValue)
                table[try XCTUnwrap(object["workflowId"]?.stringValue)] = object
            }
        }
        return MockAlphaTransport(fixtures: table)
    }

    private func context(_ transport: MockAlphaTransport) throws -> RunContext {
        let roles = ["generate": "wf-gen-1", "refine": "wf-ref-1", "fusion": "wf-fus-1", "vectorize": "wf-vec-1",
                     "rationale": "wf-rat-1", "slideStyle": "pc05b-style", "slideStyleAuto": "pc05b-auto", "deck": "pc05b-deck"]
        var entries: [String: (workflowId: String, credential: AlphaCredential)] = [:]
        for (role, id) in roles { entries[InMemoryCredentialStore.key(role: role, project: "4076")] = (id, .token("test")) }
        let history = root.appendingPathComponent("apps/macos/.build/integration-tmp/history-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: history, withIntermediateDirectories: true)
        return RunContext(projectId: "4076", historyDirectory: history, alpha: transport,
                          credentials: InMemoryCredentialStore(entries))
    }

    /// 插入模板并像用户一样填入需求与参考图。
    private func document(_ id: String) throws -> GraphDocument {
        var document = try XCTUnwrap(GraphTemplates.template(id)).makeDocument()
        for index in document.nodes.indices {
            switch document.nodes[index].data.defId {
            case "io.brief": document.nodes[index].data.params["value"] = "2026 年会主视觉，主题「同行」。"
            case "io.image": document.nodes[index].data.params["images"] = [.string(Self.png)]
            case "design.presentation": document.nodes[index].data.params["pageCount"] = 2
            case "M2": document.nodes[index].data.params["instruction"] = "把标题改成「同行 2026」"
            default: break
            }
        }
        return document
    }

    private func runLive(_ id: String) async throws -> (RunOutcome, GraphDocument, MockAlphaTransport, [String]) {
        let transport = try transport()
        let context = try context(transport)
        defer { try? FileManager.default.removeItem(at: context.historyDirectory) }
        let document = try document(id)
        let recorder = Recorder()
        let runner = WorkflowRunner(executors: StandardExecutors.all())
        let outcome = await runner.run(document: document, mode: .live, context: context, observer: recorder)
        return (outcome, document, transport, recorder.order)
    }

    private func assertAllPlatformOutputsMock(_ outcome: RunOutcome, _ document: GraphDocument, file: StaticString = #filePath, line: UInt = #line) {
        for node in document.nodes {
            guard case .alpha = NodeCatalog.standard.definition(node.data.defId)?.executor else { continue }
            let output = outcome.outputs[node.id]
            XCTAssertNotEqual(output?.status, .error, "\(node.data.defId)：\(output?.notes ?? "")", file: file, line: line)
            XCTAssertEqual(output?.mock, true, "\(node.data.defId) 回放结果必须标模拟", file: file, line: line)
        }
        if let sink = document.nodes.first(where: { $0.data.defId == "io.output" }) {
            XCTAssertEqual(outcome.outputs[sink.id]?.mock, true, "输出节点继承上游模拟标记", file: file, line: line)
        }
    }

    func testStandardExecutorsCoverEveryAlphaRole() {
        let roles = Set(NodeCatalog.standard.all.compactMap { definition -> String? in
            if case .alpha(let role) = definition.executor { return role } else { return nil }
        })
        XCTAssertEqual(Set(StandardExecutors.all().keys), roles, "每个 Alpha 角色都有执行器，不多不少")
    }

    func testKVTemplateLiveReplay() async throws {
        let (outcome, document, transport, order) = try await runLive("labs-kv")
        XCTAssertNil(outcome.summary.error)
        XCTAssertEqual(outcome.summary.failed, 0, "失败：\(outcome.summary.failures)")
        XCTAssertEqual(outcome.outputs.count, document.nodes.count)
        let m1 = try XCTUnwrap(document.nodes.first { $0.data.defId == "M1" }).id
        let m2 = try XCTUnwrap(document.nodes.first { $0.data.defId == "M2" }).id
        XCTAssertLessThan(try XCTUnwrap(order.firstIndex(of: m1)), try XCTUnwrap(order.firstIndex(of: m2)), "M1 先于 M2")
        XCTAssertTrue(transport.calls.contains { $0.operation == "run" && $0.workflowId == "wf-gen-1" })
        XCTAssertTrue(transport.calls.contains { $0.operation == "run" && $0.workflowId == "wf-ref-1" })
        assertAllPlatformOutputsMock(outcome, document)
    }

    func testFusionTemplateLiveReplay() async throws {
        let (outcome, document, transport, _) = try await runLive("labs-fusion")
        XCTAssertNil(outcome.summary.error)
        XCTAssertEqual(outcome.summary.failed, 0, "失败：\(outcome.summary.failures)")
        XCTAssertEqual(outcome.outputs.count, document.nodes.count)
        XCTAssertTrue(transport.calls.contains { $0.operation == "run" && $0.workflowId == "wf-fus-1" })
        XCTAssertTrue(transport.calls.contains { $0.operation == "run" && $0.workflowId == "wf-ref-1" })
        assertAllPlatformOutputsMock(outcome, document)
    }

    func testBrandPresentationTemplateLiveReplay() async throws {
        let (outcome, document, transport, _) = try await runLive("labs-presentation")
        XCTAssertNil(outcome.summary.error)
        XCTAssertEqual(outcome.summary.failed, 0, "失败：\(outcome.summary.failures)")
        let deck = try XCTUnwrap(document.nodes.first { $0.data.defId == "design.presentation" }).id
        let pages = outcome.outputs[deck]?.ports["presentation"]?["pages"]?.arrayValue
        XCTAssertEqual(pages?.count, 2, "deck 经调度器读回样式存档并生成页面")
        XCTAssertTrue(transport.calls.contains { $0.workflowId == "pc05b-style" })
        XCTAssertTrue(transport.calls.contains { $0.workflowId == "pc05b-deck" })
        assertAllPlatformOutputsMock(outcome, document)
    }
}
