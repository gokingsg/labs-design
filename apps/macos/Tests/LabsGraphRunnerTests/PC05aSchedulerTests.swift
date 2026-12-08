import Foundation
import XCTest
import LabsAlpha
import LabsGraphCore
import LabsGraphRunner

/// PC05a 调度器行为测试：拓扑/环/旁路阻断/mock 传染/取消/重试/直达推送/执行器注入/并发上限。
final class PC05aSchedulerTests: XCTestCase {
    private var root: URL {
        (0..<5).reduce(URL(fileURLWithPath: #filePath)) { u, _ in u.deletingLastPathComponent() }
    }

    private static func node(_ id: String, _ defId: String, _ params: [String: JSONValue] = [:],
                             bypass: Bool = false) -> GraphNode {
        GraphNode(id: id, position: .zero, data: NodeData(defId: defId, params: params, bypass: bypass))
    }

    private static func edge(_ id: String, _ from: String, _ fromPort: String, _ to: String, _ toPort: String) -> GraphEdge {
        GraphEdge(id: id, source: from, sourceHandle: fromPort, target: to, targetHandle: toPort)
    }

    private func makeContext(transport: MockAlphaTransport) -> RunContext {
        RunContext(projectId: "4076", historyDirectory: FileManager.default.temporaryDirectory,
                   alpha: transport, credentials: InMemoryCredentialStore([:]))
    }

    private final class Recorder: RunObserver {
        var statuses: [(String, RunStatus)] = []
        var outputs: [(String, NodeOutput)] = []
        var logs: [String] = []
        func runner(_ id: String, status: RunStatus) { statuses.append((id, status)) }
        func runner(_ id: String, output: NodeOutput) { outputs.append((id, output)) }
        func runnerLog(_ line: String) { logs.append(line) }
    }

    // MARK: - 拓扑序与整次失败

    func testTopologicalOrderIsDeterministic() async throws {
        let document = GraphDocument(nodes: [
            Self.node("b1", "io.brief", ["value": "需求"]),
            Self.node("m1", "M1"),
            Self.node("out", "io.output"),
        ], edges: [
            Self.edge("e1", "b1", "text", "m1", "brief"),
            Self.edge("e2", "m1", "candidates", "out", "result"),
        ])
        let runner = WorkflowRunner(configuration: .init(mockDelays: false))
        let recorder = Recorder()
        let outcome = await runner.run(document: document, mode: .simulate,
                                       context: makeContext(transport: MockAlphaTransport(fixtures: [:])),
                                       observer: recorder)
        XCTAssertTrue(outcome.summary.ok)
        // 记录的第一个 done 必然是 b1，最后一个必然是 out（并发 1 串行）。
        XCTAssertEqual(recorder.outputs.first?.0, "b1")
        XCTAssertEqual(recorder.outputs.last?.0, "out")
        XCTAssertEqual(outcome.outputs["out"]?.status, .done)
    }

    func testCycleFailsWholeRun() async throws {
        let document = GraphDocument(nodes: [Self.node("a", "M9"), Self.node("b", "M9")],
                                     edges: [Self.edge("e1", "a", "answer", "b", "query"),
                                             Self.edge("e2", "b", "answer", "a", "query")])
        let runner = WorkflowRunner(configuration: .init(mockDelays: false))
        let recorder = Recorder()
        let outcome = await runner.run(document: document, mode: .simulate,
                                       context: makeContext(transport: MockAlphaTransport(fixtures: [:])),
                                       observer: recorder)
        XCTAssertFalse(outcome.summary.ok)
        XCTAssertEqual(outcome.summary.error, "图中存在环,无法执行。请检查连线。")
        XCTAssertTrue(outcome.outputs.isEmpty)
        XCTAssertFalse(recorder.logs.isEmpty, "整次失败要写日志")
    }

    func testBlockedUpstreamMessage() async throws {
        let document = GraphDocument(nodes: [
            Self.node("b1", "io.brief", ["value": "被跳过"], bypass: true),
            Self.node("m1", "M1"),
        ], edges: [Self.edge("e1", "b1", "text", "m1", "brief")])
        let runner = WorkflowRunner(configuration: .init(mockDelays: false))
        let outcome = await runner.run(document: document, mode: .simulate,
                                       context: makeContext(transport: MockAlphaTransport(fixtures: [:])))
        XCTAssertEqual(outcome.outputs["m1"]?.status, .error)
        XCTAssertEqual(outcome.outputs["m1"]?.notes, "已连接的上游没有可用数据，请检查跳过状态或先运行上游节点。")
        XCTAssertEqual(outcome.summary.failures.first?.nodeId, "m1", "失败定位到节点")
    }

    // MARK: - mock 传染（真实运行回放）

    func testMockContagionInLiveRun() async throws {
        let transport = try MockAlphaTransport(directory: root.appendingPathComponent("tests/fixtures/alpha/image"))
        var entries: [String: (workflowId: String, credential: AlphaCredential)] = [:]
        entries[InMemoryCredentialStore.key(role: "generate", project: "4076")] = ("wf-gen-1", .token("tok"))
        let history = FileManager.default.temporaryDirectory
            .appendingPathComponent("pc05a-scheduler-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: history, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: history) }
        let context = RunContext(projectId: "4076", historyDirectory: history,
                                 alpha: transport, credentials: InMemoryCredentialStore(entries))
        let document = GraphDocument(nodes: [
            Self.node("b1", "io.brief", ["value": "年会主视觉"]),
            Self.node("m1", "M1"),
            Self.node("out", "io.output"),
        ], edges: [
            Self.edge("e1", "b1", "text", "m1", "brief"),
            Self.edge("e2", "m1", "candidates", "out", "result"),
        ])
        let runner = WorkflowRunner(executors: ImageSupport.imageExecutors())
        let outcome = await runner.run(document: document, mode: .live, context: context)
        XCTAssertEqual(outcome.outputs["m1"]?.status, .review)
        XCTAssertEqual(outcome.outputs["m1"]?.mock, true, "回放结果标模拟")
        let out = outcome.outputs["out"]
        XCTAssertEqual(out?.mock, true, "下游继承模拟标记")
        XCTAssertEqual(out?.notes, "最终结果(来源:m1)。（上游含模拟数据，输出按模拟标记。）")
        XCTAssertEqual(out?.status, .done, "io.output 本地执行状态为 done（§3.7-4）")
    }

    // MARK: - 取消

    func testCancellationStopsRun() async throws {
        let document = GraphDocument(nodes: [
            Self.node("b1", "io.brief", ["value": "需求"]),
            Self.node("m1", "M1"),
        ], edges: [Self.edge("e1", "b1", "text", "m1", "brief")])
        let token = CancellationToken()
        token.cancel()
        let context = RunContext(projectId: "4076", historyDirectory: FileManager.default.temporaryDirectory,
                                 alpha: MockAlphaTransport(fixtures: [:]),
                                 cancellation: token, credentials: InMemoryCredentialStore([:]))
        let runner = WorkflowRunner(configuration: .init(mockDelays: false))
        let outcome = await runner.run(document: document, mode: .simulate, context: context)
        XCTAssertTrue(outcome.summary.cancelled)
        XCTAssertFalse(outcome.summary.ok)
        XCTAssertEqual(outcome.outputs["b1"]?.notes, "运行已取消。")
    }

    // MARK: - 重试（失败节点 + 下游）

    func testRetryRerunsFailedAndDownstream() async throws {
        let document = GraphDocument(nodes: [
            Self.node("b1", "io.brief", ["value": "需求"]),
            Self.node("b2", "io.brief", ["value": "另一条"]),
            Self.node("m1", "M1"),
            Self.node("out", "io.output"),
        ], edges: [
            Self.edge("e1", "b1", "text", "m1", "brief"),
            Self.edge("e2", "m1", "candidates", "out", "result"),
        ])
        let runner = WorkflowRunner(configuration: .init(mockDelays: false))
        let recorder = Recorder()
        let context = makeContext(transport: MockAlphaTransport(fixtures: [:]))
        _ = await runner.run(document: document, mode: .simulate, context: context, observer: recorder)
        XCTAssertEqual(recorder.outputs.count, 4)

        // b1 未失败；人为指定从 m1 重试：应只重跑 m1 与 out。
        recorder.outputs.removeAll()
        let retry = await runner.retry(failedNodeID: "m1", document: document, mode: .simulate, context: context, observer: recorder)
        XCTAssertEqual(Set(retry.outputs.keys), ["m1", "out"], "重试只覆盖失败节点与下游")
    }

    // MARK: - 单节点真实运行的直达推送

    func testSingleNodeDirectPushToOutput() async throws {
        let transport = try MockAlphaTransport(directory: root.appendingPathComponent("tests/fixtures/alpha/image"))
        var entries: [String: (workflowId: String, credential: AlphaCredential)] = [:]
        entries[InMemoryCredentialStore.key(role: "generate", project: "4076")] = ("wf-gen-1", .token("tok"))
        let history = FileManager.default.temporaryDirectory
            .appendingPathComponent("pc05a-scheduler-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: history, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: history) }
        let context = RunContext(projectId: "4076", historyDirectory: history,
                                 alpha: transport, credentials: InMemoryCredentialStore(entries))
        let document = GraphDocument(nodes: [
            Self.node("b1", "io.brief", ["value": "年会主视觉"]),
            Self.node("m1", "M1"),
            Self.node("out", "io.output"),
        ], edges: [
            Self.edge("e1", "b1", "text", "m1", "brief"),
            Self.edge("e2", "m1", "candidates", "out", "result"),
        ])
        let runner = WorkflowRunner(executors: ImageSupport.imageExecutors())
        let result = await runner.runNode("m1", document: document, context: context)
        XCTAssertEqual(result.output.status, .review)
        let pushed = try XCTUnwrap(result.pushedOutputs["out"])
        XCTAssertEqual(pushed.status, .review, "真实结果直达 io.output 标 review（§3.7-4）")
        XCTAssertTrue(pushed.mock)
        XCTAssertEqual(pushed.notes, "结果来自 M1 真实执行（直达显示；链路上的中间模块本次未真实运行）。")
        // 直达结果进入跨运行存储，下游真实运行可用。
        XCTAssertEqual(runner.storedOutput(for: "out")?.status, .review)
    }

    func testSeparationLivePushSlicesByPort() async throws {
        let transport = try MockAlphaTransport(directory: root.appendingPathComponent("tests/fixtures/alpha/image"))
        var entries: [String: (workflowId: String, credential: AlphaCredential)] = [:]
        entries[InMemoryCredentialStore.key(role: "separation", project: "4076")] = ("wf-sep-1", .token("tok"))
        let history = FileManager.default.temporaryDirectory
            .appendingPathComponent("pc05a-scheduler-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: history, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: history) }
        let context = RunContext(projectId: "4076", historyDirectory: history,
                                 alpha: transport, credentials: InMemoryCredentialStore(entries))
        let png = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAAEklEQVR4nGNQcGj4j4wZSBcAAONpHfG/AzBtAAAAAElFTkSuQmCC"
        let document = GraphDocument(nodes: [
            Self.node("s1", "image.separate", ["image": .string(png)]),
            Self.node("out", "io.output"),
        ], edges: [Self.edge("e1", "s1", "background", "out", "result")])
        let runner = WorkflowRunner(executors: ImageSupport.imageExecutors())
        let result = await runner.runNode("s1", document: document, context: context)
        XCTAssertEqual(result.output.status, .review)
        // 直达推送按 sourceHandle 切片（shared/separation.js separationPortValue）。
        let pushed = try XCTUnwrap(result.pushedOutputs["out"]?.result)
        XCTAssertEqual(pushed["module"]?.stringValue, "image.layer")
        XCTAssertEqual(pushed["candidates"]?.arrayValue?.first?["role"]?.stringValue, "background")
        XCTAssertEqual(pushed["titles"]?.arrayValue?.first?.stringValue, "补全背景")
        XCTAssertEqual(pushed["real"]?.boolValue, true, "切片保留原信封其余键")
    }

    // MARK: - 执行器注入与未接入

    func testUnregisteredRoleIsUnavailableInLiveRun() async throws {
        let document = GraphDocument(nodes: [
            Self.node("b1", "io.brief", ["value": "需求"]),
            Self.node("m1", "M1"),
        ], edges: [Self.edge("e1", "b1", "text", "m1", "brief")])
        // 不注册任何执行器：M1 在真实运行下不可用，被投影剔除。
        let runner = WorkflowRunner()
        let outcome = await runner.run(document: document, mode: .live,
                                       context: makeContext(transport: MockAlphaTransport(fixtures: [:])))
        XCTAssertNil(outcome.outputs["m1"], "未注册角色的节点不进入执行投影")
        XCTAssertEqual(outcome.outputs["b1"]?.status, .done, "本地节点照常运行")
    }

    func testRunNodeRejectsBypassedAndUnavailable() async throws {
        let document = GraphDocument(nodes: [
            Self.node("m1", "M1", [:], bypass: true),
            Self.node("x1", "concept.unknown"),
        ], edges: [])
        let runner = WorkflowRunner(executors: ImageSupport.imageExecutors())
        let context = makeContext(transport: MockAlphaTransport(fixtures: [:]))
        let bypassed = await runner.runNode("m1", document: document, context: context)
        XCTAssertEqual(bypassed.output.notes, "节点已跳过，请先恢复节点再运行。")
        let unknown = await runner.runNode("x1", document: document, context: context)
        XCTAssertEqual(unknown.output.notes, "未知节点类型:concept.unknown")
    }

    // MARK: - 并发上限

    private final class Probe: NodeExecutor, @unchecked Sendable {
        let lock = NSLock()
        var started: [String: Date] = [:]
        var ended: [String: Date] = [:]
        // 同步函数里加锁，避免在异步上下文直接调用 NSLock（Swift 6 报错，现阶段是警告）。
        private func mark(_ table: inout [String: Date], _ id: String) {
            lock.withLock { table[id] = Date() }
        }
        func run(node: GraphNode, inputs: [String: [PortInput]], context: RunContext) async throws -> NodeOutput {
            mark(&started, node.id)
            try? await Task.sleep(nanoseconds: 150_000_000)
            mark(&ended, node.id)
            return NodeOutput(status: .done, ports: ["candidates": "ok"], mock: false)
        }
    }

    func testConcurrencyTwoOverlapsIndependentNodes() async throws {
        let probe = Probe()
        let document = GraphDocument(nodes: [Self.node("m1", "M1"), Self.node("m2", "M1")], edges: [])
        let runner = WorkflowRunner(executors: ["generate": probe],
                                    configuration: .init(concurrency: 2, mockDelays: false))
        let outcome = await runner.run(document: document, mode: .live,
                                       context: makeContext(transport: MockAlphaTransport(fixtures: [:])))
        XCTAssertEqual(outcome.summary.total, 2)
        let started1 = try XCTUnwrap(probe.started["m1"])
        let ended1 = try XCTUnwrap(probe.ended["m1"])
        let started2 = try XCTUnwrap(probe.started["m2"])
        let ended2 = try XCTUnwrap(probe.ended["m2"])
        XCTAssertTrue(started1 < ended2 && started2 < ended1, "并发 2 时两个独立节点应有执行重叠窗口")
    }

    func testConcurrencyOneIsSequential() async throws {
        let probe = Probe()
        let document = GraphDocument(nodes: [Self.node("m1", "M1"), Self.node("m2", "M1")], edges: [])
        let runner = WorkflowRunner(executors: ["generate": probe],
                                    configuration: .init(concurrency: 1, mockDelays: false))
        _ = await runner.run(document: document, mode: .live,
                             context: makeContext(transport: MockAlphaTransport(fixtures: [:])))
        let ordered = probe.ended.sorted { $0.value < $1.value }
        let firstEnd = try XCTUnwrap(ordered.first?.value)
        let second = try XCTUnwrap(ordered.last?.key)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(probe.started[second]), firstEnd,
                                    "并发 1（默认，与网页版串行一致）时后一个节点不得提前开始")
    }
}
