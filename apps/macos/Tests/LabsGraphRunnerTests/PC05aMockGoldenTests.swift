import Foundation
import XCTest
import LabsAlpha
import LabsGraphCore
import LabsGraphRunner

/// PC05a 模拟试跑黄金样例对拍。
/// `tests/fixtures/alpha/image/mock-golden/mock-golden.json` 由 `export-mock-golden.mjs` 运行网页版
/// `engine.js run()` 导出；这里把同一张图交给 `WorkflowRunner(.simulate)` 逐字段对拍。
/// `durationMs`/`at` 不参与（原生关闭模拟延迟）；`value` 按 JSONValue 结构相等比较。
final class PC05aMockGoldenTests: XCTestCase {
    private var root: URL {
        (0..<5).reduce(URL(fileURLWithPath: #filePath)) { u, _ in u.deletingLastPathComponent() }
    }

    private struct Golden: Decodable {
        struct Summary: Decodable {
            let ok: Bool
            let total: Int?
            let failed: Int?
            let review: Int?
            let skipped: Int?
            let error: String?
        }
        struct Node: Decodable {
            let id: String
            let defId: String
            let params: [String: JSONValue]?
            let bypass: Bool?
        }
        struct Edge: Decodable {
            let id: String
            let from: String
            let fromPort: String?
            let to: String
            let toPort: String?
        }
        struct Output: Decodable {
            let status: String
            let portType: String?
            let value: JSONValue?
            let notes: String?
            let mock: Bool
        }
        struct Scenario: Decodable {
            let name: String
            let comment: String?
            let nodes: [Node]
            let edges: [Edge]
            let summary: Summary
            let outputs: [String: Output]
        }
        let projectId: String
        let scenarios: [Scenario]
    }

    func testMockGoldenScenarios() async throws {
        let url = root.appendingPathComponent("tests/fixtures/alpha/image/mock-golden/mock-golden.json")
        let golden = try JSONDecoder().decode(Golden.self, from: Data(contentsOf: url))
        XCTAssertEqual(golden.scenarios.count, 15, "黄金样例场景数：5 个手写场景 + 5 个模板各两种（重跑 export-mock-golden.mjs 后应同步）")
        for scenario in golden.scenarios {
            try await check(scenario, projectId: golden.projectId)
        }
    }

    private func check(_ scenario: Golden.Scenario, projectId: String) async throws {
        let nodes = scenario.nodes.map { node in
            GraphNode(id: node.id, position: .zero,
                      data: NodeData(defId: node.defId, params: node.params ?? [:], bypass: node.bypass ?? false))
        }
        let edges = scenario.edges.map { edge in
            GraphEdge(id: edge.id, source: edge.from, sourceHandle: edge.fromPort,
                      target: edge.to, targetHandle: edge.toPort)
        }
        let document = GraphDocument(nodes: nodes, edges: edges)
        let runner = WorkflowRunner(configuration: .init(concurrency: 1, mockDelays: false))
        let context = RunContext(projectId: projectId,
                                 historyDirectory: FileManager.default.temporaryDirectory,
                                 alpha: MockAlphaTransport(fixtures: [:]),
                                 credentials: InMemoryCredentialStore([:]))
        let outcome = await runner.run(document: document, mode: .simulate, context: context)
        let label = scenario.name
        if let expectedError = scenario.summary.error {
            XCTAssertEqual(outcome.summary.error, expectedError, "\(label) 整次失败文案")
            XCTAssertFalse(outcome.summary.ok, "\(label) 成环应整次失败")
            XCTAssertTrue(outcome.outputs.isEmpty, "\(label) 成环不应有节点输出")
            return
        }
        XCTAssertNil(outcome.summary.error, "\(label) 不应整次失败")
        XCTAssertEqual(outcome.summary.ok, scenario.summary.ok, "\(label) summary.ok")
        XCTAssertEqual(outcome.summary.total, scenario.summary.total, "\(label) summary.total")
        XCTAssertEqual(outcome.summary.failed, scenario.summary.failed, "\(label) summary.failed")
        XCTAssertEqual(outcome.summary.review, scenario.summary.review, "\(label) summary.review")
        XCTAssertEqual(outcome.summary.skipped, scenario.summary.skipped, "\(label) summary.skipped")
        XCTAssertEqual(Set(outcome.outputs.keys), Set(scenario.outputs.keys), "\(label) 输出节点集合")
        for (id, expected) in scenario.outputs {
            guard let actual = outcome.outputs[id] else {
                XCTFail("\(label)/\(id) 缺输出")
                continue
            }
            XCTAssertEqual(actual.status.rawValue, expected.status, "\(label)/\(id) status")
            // notes：上游含模拟数据时调度器按 docs/19 §3.7-3 追加诚实注记（网页版信封没有这一步），
            // 其余情况逐字一致。
            if actual.notes != expected.notes {
                XCTAssertEqual(actual.notes, (expected.notes ?? "") + "（上游含模拟数据，输出按模拟标记。）",
                               "\(label)/\(id) notes（允许模拟传染注记）")
                XCTAssertTrue(actual.mock, "\(label)/\(id) 被传染的输出必须标 mock")
            }
            // mock：engine.js 的信封没有 mock 字段（导出恒 false）；原生按契约（docs/19 §3.2
            // 「任何没有真实执行的结果 mock = true」）标注，改为断言契约本身。
            if actual.result?["placeholder"]?.boolValue == true {
                XCTAssertTrue(actual.mock, "\(label)/\(id) 模拟占位必须标 mock")
            }
            XCTAssertEqual(actual.resultType?.rawValue, expected.portType, "\(label)/\(id) portType")
            XCTAssertEqual(actual.result ?? .null, expected.value ?? .null, "\(label)/\(id) value")
        }
    }
}
