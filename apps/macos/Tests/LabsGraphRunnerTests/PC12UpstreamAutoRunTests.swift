import Foundation
import XCTest
import LabsAlpha
import LabsGraphCore
import LabsGraphRunner

/// 用户实测（2026-12-09）：单独运行节点时提示「上游未运行」，应先自动补跑缺结果的上游。
final class PC12UpstreamAutoRunTests: XCTestCase {
    private static func node(_ id: String, _ defId: String, _ params: [String: JSONValue] = [:],
                             bypass: Bool = false) -> GraphNode {
        GraphNode(id: id, position: .zero, data: NodeData(defId: defId, params: params, bypass: bypass))
    }

    private static func edge(_ id: String, _ from: String, _ fromPort: String, _ to: String, _ toPort: String) -> GraphEdge {
        GraphEdge(id: id, source: from, sourceHandle: fromPort, target: to, targetHandle: toPort)
    }

    private let context = RunContext(projectId: "4076", historyDirectory: FileManager.default.temporaryDirectory,
                                     alpha: MockAlphaTransport(fixtures: [:]), credentials: InMemoryCredentialStore([:]))

    private func document(brief: String, m1: [String: JSONValue] = [:], m1Bypass: Bool = false) -> GraphDocument {
        GraphDocument(nodes: [
            Self.node("b1", "io.brief", ["value": .string(brief)]),
            Self.node("m1", "M1", m1, bypass: m1Bypass),
            Self.node("m2", "M2"),
        ], edges: [
            Self.edge("e1", "b1", "text", "m1", "brief"),
            Self.edge("e2", "m1", "candidates", "m2", "image"),
        ])
    }

    func testMissingUpstreamIsRunFirstInOrder() {
        let runner = WorkflowRunner(executors: ImageSupport.imageExecutors())
        XCTAssertEqual(runner.upstreamNeedingRun("m2", document: document(brief: "年会主视觉"), context: context), ["m1"],
                       "Brief 有文字可直接取用；M1 没有结果，要先补跑")
        XCTAssertEqual(runner.upstreamNeedingRun("m2", document: document(brief: ""), context: context), ["b1", "m1"],
                       "整条链都缺结果时按拓扑序补跑")
    }

    func testUpstreamWithResultIsNotRerun() {
        let runner = WorkflowRunner(executors: ImageSupport.imageExecutors())
        let saved = document(brief: "年会主视觉", m1: ["value": .string(#"{"real":true,"candidates":[]}"#)])
        XCTAssertEqual(runner.upstreamNeedingRun("m2", document: saved, context: context), [],
                       "M1 已有真实结果（参数里存着）就不重复调用")
        XCTAssertEqual(runner.upstreamNeedingRun("m1", document: saved, context: context), [])
    }

    func testBypassedUpstreamIsNotRun() {
        let runner = WorkflowRunner(executors: ImageSupport.imageExecutors())
        let doc = document(brief: "年会主视觉", m1Bypass: true)
        XCTAssertFalse(runner.upstreamNeedingRun("m2", document: doc, context: context).contains("m1"), "跳过的节点不补跑")
    }
}
