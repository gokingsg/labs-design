import XCTest
import LabsGraphCore
import LabsAlpha
import LabsGraphRunner

// PC00 占位测试：执行契约可用，未接入节点不伪造输出。
final class RunnerContractTests: XCTestCase {
    func testUnavailableExecutorSkipsWithoutFakeOutput() async throws {
        let context = RunContext(projectId: "p1", historyDirectory: FileManager.default.temporaryDirectory,
                                 alpha: MockAlphaTransport(fixtures: [:]))
        let node = GraphNode(id: "n1", position: .zero, data: NodeData(defId: "concept.unknown"))
        let output = try await UnavailableExecutor().run(node: node, inputs: [:], context: context)
        XCTAssertEqual(output.status, .skipped)
        XCTAssertTrue(output.ports.isEmpty, "未接入节点不得产生端口数据")
        XCTAssertFalse(output.mock)
        XCTAssertNotNil(output.notes)
    }

    func testCancellationToken() {
        let token = CancellationToken()
        XCTAssertFalse(token.isCancelled)
        token.cancel()
        XCTAssertTrue(token.isCancelled)
    }
}

final class PortInputContractTests: XCTestCase {
    func testPortInputCarriesProvenanceAndOutputCarriesResult() {
        let input = PortInput(value: "主视觉", sourceNode: "iobrief_1", sourcePort: "text", mock: true)
        XCTAssertTrue(input.mock)
        let output = NodeOutput(status: .done, notes: "最终结果(来源:iobrief_1)。", mock: false, result: input.value, resultType: .any)
        XCTAssertTrue(output.ports.isEmpty, "终端节点没有输出端口，结果放在 result")
        XCTAssertEqual(output.result, "主视觉")
    }
}

final class RunContextCredentialTests: XCTestCase {
    func testContextCarriesCredentialStore() {
        let store = InMemoryCredentialStore([InMemoryCredentialStore.key(role: "generate", project: "4076"): (workflowId: "wf-g", credential: .token("tok-test"))])
        let context = RunContext(projectId: "4076", historyDirectory: FileManager.default.temporaryDirectory,
                                 alpha: MockAlphaTransport(fixtures: [:]), credentials: store)
        XCTAssertEqual(context.credentials.credential(role: "generate", project: "4076")?.workflowId, "wf-g")
        XCTAssertNil(context.credentials.credential(role: "refine", project: "4076"), "未配置的角色取不到凭证")
    }
}
