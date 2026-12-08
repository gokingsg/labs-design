import Foundation
import LabsAlpha
import LabsGraphCore
import LabsGraphRunner
import XCTest

final class PublishStoreTests: XCTestCase {
    static let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    static let scratch = repo.appendingPathComponent("apps/macos/.build/pc10-tmp", isDirectory: true)
    static let fixtures = repo.appendingPathComponent("tests/fixtures/publish", isDirectory: true)
    static let png: JSONValue = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAAEklEQVR4nGNQcGj4j4wZSBcAAONpHfG/AzBtAAAAAElFTkSuQmCC"

    private func workspace(copyWeb: Bool = false) throws -> URL {
        let root = Self.scratch.appendingPathComponent("store-\(UUID().uuidString)", isDirectory: true)
        let apps = root.appendingPathComponent("apps", isDirectory: true)
        try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
        if copyWeb { try FileManager.default.copyItem(at: Self.fixtures.appendingPathComponent("workflows.json"), to: apps.appendingPathComponent("workflows.json")) }
        return root
    }

    private func context(_ root: URL, project: String = "4076") -> RunContext {
        RunContext(projectId: project, historyDirectory: root.appendingPathComponent("history"), alpha: MockAlphaTransport(fixtures: [:]))
    }

    private func fixture(_ filename: String) throws -> JSONValue { try JSONValue.parse(Data(contentsOf: Self.fixtures.appendingPathComponent(filename))) }

    func testReadsWebAndWritesNativeVersionsWithoutLosingUnknownData() async throws {
        let root = try workspace(copyWeb: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let time = Date(timeIntervalSince1970: 1_797_000_000)
        let store = try PublishedWorkflowStore(root: root, clock: { time })
        let list = try await store.list()
        XCTAssertEqual(list.count, 6)
        XCTAssertEqual(list.prefix(5).map(\.id), ["visual-generate", "visual-refine", "visual-fusion", "visual-separate", "visual-vectorize"])
        let legacy = try await store.workflow("legacy")
        XCTAssertEqual(legacy.name, "旧版主视觉")
        XCTAssertEqual(legacy.versions.map(\.version), [1, 2])
        XCTAssertEqual(legacy.versions.map { $0.definition.fields.first?.key }, ["main.brief", "main.image"])
        for id in ["queued", "running"] {
            let job = try await store.job(id)
            XCTAssertEqual(job.status, .failed)
            XCTAssertEqual(job.error, "后台重启中断了任务，请重新提交。") // workflows.js:112
            XCTAssertEqual(job.finishedAt, time.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        let succeeded = try await store.job("succeeded")
        XCTAssertEqual(succeeded.status, .succeeded)
        let first = try await store.draft(name: " 原生往返 ", description: " 原生说明 ", graph: legacy.draft)
        XCTAssertEqual(first.name, "原生往返")
        XCTAssertEqual(first.versions.count, 0)
        let version1 = try await store.publish(first.id)
        _ = try await store.draft(id: first.id, name: first.name, graph: legacy.versions[0].document.asPublishGraph)
        let version2 = try await store.publish(first.id)
        XCTAssertEqual([version1.version, version2.version], [1, 2])
        XCTAssertEqual(version1.definition, legacy.versions[1].definition)
        XCTAssertEqual(version2.definition, legacy.versions[0].definition)
        let raw = try JSONValue.parse(Data(contentsOf: store.file))
        XCTAssertEqual(Set(raw.objectValue?.keys.map { $0 } ?? []), ["workflows", "jobs", "creativeHistory", "futureTopLevel"])
        XCTAssertEqual(raw["workflows"]?["legacy"]?["futureField"]?["keep"], true)
        XCTAssertEqual(raw["jobs"]?["running"]?["webExtra"], true)
        XCTAssertEqual(raw["creativeHistory"], try fixture("workflows.json")["creativeHistory"])
        let reopened = try PublishedWorkflowStore(root: root)
        let native = try await reopened.workflow(first.id)
        XCTAssertEqual(native.versions.map(\.version), [1, 2])
        XCTAssertEqual(native.description, "原生说明")
        if ProcessInfo.processInfo.environment["PC10_ROUNDTRIP"] == "1" {
            try Data(contentsOf: store.file).write(to: Self.scratch.appendingPathComponent("native-workflows.json"), options: .atomic)
        }
    }

    func testValidationMatchesWebMessagesAndUTF16Limits() async throws {
        let root = try workspace(copyWeb: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try PublishedWorkflowStore(root: root)
        let golden = try fixture("validation.json")
        let graph = PublishedGraph(GraphDocument())
        await check(golden["empty"]) { _ = try await store.draft(name: "应用", graph: graph) }
        await check(golden["name"]) { _ = try await store.draft(name: " ", graph: graph) }
        for (key, version, inputs) in [("version", 3, JSONValue.object([:])), ("inputs", 1, []), ("required", 1, [:]),
                                      ("text", 1, ["main.brief": " "]), ("image", 2, ["main.image": "x"])] {
            await check(golden[key]) { _ = try await store.submit(workflow: "legacy", version: version, inputs: inputs, context: context(root)) }
        }
        let app = try await store.workflow("legacy")
        let first = app.versions[0].definition.fields
        let second = app.versions[1].definition.fields
        XCTAssertEqual(try PublishInputs.validate(["main.image": ["historyId": "old", "file": "a.png"], "main.instruction": .null, "extra": true], fields: second),
                       ["main.image": ["historyId": "old", "file": "a.png"], "main.instruction": "柔化色彩"])
        XCTAssertThrowsError(try PublishInputs.validate(["main.brief": .string(String(repeating: "𠀀", count: 2001))], fields: first)) {
            XCTAssertEqual($0.localizedDescription, golden["text"]?.stringValue)
        }
        XCTAssertThrowsError(try PublishInputs.validate(["main.image": Self.png, "main.instruction": .string(String(repeating: "字", count: 2001))], fields: second)) {
            XCTAssertEqual($0.localizedDescription, "修改说明长度或格式不正确。")
        }
    }

    func testQueueLimitIdempotenceAndSerialFIFO() async throws {
        let root = try workspace()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try PublishedWorkflowStore(root: root)
        let gate = PublishGate()
        defer { Task { await gate.release() } }
        let executor = PublishRecorder(gate: gate)
        let context = context(root)
        let base: JSONValue = ["main.brief": "编号 0"]
        let first = try await store.submit(workflow: "visual-generate", version: 1, inputs: base, requestId: "same", context: context, executors: ["generate": executor])
        XCTAssertEqual(first.status, .queued)
        let same = try await store.submit(workflow: "visual-generate", version: 1, inputs: ["extra": true, "main.brief": "编号 0"], requestId: "same", context: context)
        XCTAssertEqual(same.id, first.id)
        await check("同一请求标识不能用于不同输入。") { // workflows.js:221
            _ = try await store.submit(workflow: "visual-generate", version: 1, inputs: ["main.brief": "不同"], requestId: "same", context: context)
        }
        var all = [first.id]
        for index in 1..<20 {
            let job = try await store.submit(workflow: "visual-generate", version: 1, inputs: ["main.brief": .string("编号 \(index)")],
                                             context: context, executors: ["generate": executor])
            all.append(job.id)
        }
        await check("任务队列已满，请稍后再试。") { // workflows.js:223
            _ = try await store.submit(workflow: "visual-generate", version: 1, inputs: base, context: context)
        }
        try await wait { await gate.calls.count == 1 }
        let during = try await store.jobs(projectId: "4076")
        XCTAssertEqual(during.filter { $0.status == .running }.map(\.id), [first.id])
        XCTAssertEqual(during.filter { $0.status == .queued }.count, 19)
        await gate.release()
        try await wait { try await store.jobs().allSatisfy { $0.status == .succeeded } }
        let calls = await gate.calls
        XCTAssertEqual(calls, (0..<20).map { "编号 \($0)" })
        let completion = try await store.job(all.last!)
        XCTAssertEqual(completion.completedNodes, ["main"])
        let other = try await store.submit(workflow: "visual-generate", version: 1, inputs: base, requestId: "same", context: self.context(root, project: "4336"), executors: [:])
        XCTAssertNotEqual(other.id, first.id)
        try await wait { try await store.job(other.id).status == .failed }
        let failure = try await store.job(other.id)
        XCTAssertEqual(failure.error, "主视觉生成服务尚未接通。")
        XCTAssertEqual(failure.completedNodes, [])
    }

    func testInvalidCandidateDoesNotSilentlyFallback() async throws {
        let root = try workspace()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try PublishedWorkflowStore(root: root)
        var doc = try XCTUnwrap(GraphTemplates.template("labs-kv")).makeDocument()
        let genIndex = try XCTUnwrap(doc.nodes.firstIndex { $0.data.defId == "M1" })
        doc.nodes[genIndex].data.params["selectedCand"] = 20
        let app = try await store.draft(name: "候选越界", graph: PublishedGraph(doc))
        let version = try await store.publish(app.id)
        let values = Dictionary(uniqueKeysWithValues: version.definition.fields.filter(\.required).map { ($0.key, JSONValue.string("蓝色主视觉")) })
        let gate = PublishGate()
        await gate.release()
        let stub = PublishRecorder(gate: gate)
        let job = try await store.submit(workflow: app.id, version: 1, inputs: .object(values), context: context(root), executors: ["generate": stub, "refine": stub])
        try await wait { try await store.job(job.id).status == .failed }
        let failed = try await store.job(job.id)
        XCTAssertEqual(failed.error, "所选候选图不存在。") // workflows.js:135
        XCTAssertEqual(failed.completedNodes, Array(version.definition.order.prefix(2)))
    }

    func testStandalonePublishFormsAcceptImagesAndUseExistingExecutors() async throws {
        let root = try workspace()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try PublishedWorkflowStore(root: root)
        let (runner, transport) = try replay(root)
        let cases: [(String, String, JSONValue)] = [
            ("visual-refine", "wf-ref-1", ["main.image": ["fileId": "plat-cand-1", "workflowId": "wf-gen-1"], "main.instruction": "修改标题"]),
            ("visual-fusion", "wf-fus-1", ["main.background": Self.png, "main.foreground": Self.png, "main.instruction": "融合光影"]),
            ("visual-separate", "wf-sep-1", ["main.image": Self.png, "main.subjects": "人物"]),
            ("visual-vectorize", "wf-vec-1", ["main.image": Self.png]),
        ]
        for (workflow, id, inputs) in cases {
            let job = try await store.submit(workflow: workflow, version: 1, inputs: inputs, context: runner)
            try await wait { try await [.succeeded, .failed].contains(store.job(job.id).status) }
            let completed = try await store.job(job.id)
            XCTAssertEqual(completed.status, .succeeded, completed.error ?? workflow)
            XCTAssertTrue(completed.mock == true)
            XCTAssertFalse(completed.result?["candidates"]?.arrayValue?.isEmpty ?? true)
            XCTAssertTrue(transport.calls.contains { $0.operation == "run" && $0.workflowId == id })
        }
    }

    func testCreativeAndStyleAreSharedWithGenerateWithoutReexecutingCreative() async throws {
        let root = try workspace()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try PublishedWorkflowStore(root: root)
        let (runner, transport) = try replay(root)
        func node(_ id: String, _ defId: String) -> GraphNode { GraphNode(id: id, position: .zero, data: NodeData(defId: defId)) }
        func edge(_ from: String, _ sourcePort: String, _ to: String, _ targetPort: String) -> GraphEdge {
            GraphEdge(id: from + ":" + to, source: from, sourceHandle: sourcePort, target: to, targetHandle: targetPort)
        }
        let graph = PublishedGraph(GraphDocument(nodes: [node("main", "M1"), node("brief", "io.brief"), node("creative", "prompt.creative"), node("style", "io.style")],
            edges: [edge("brief", "text", "creative", "brief"), edge("brief", "text", "style", "brief"),
                    edge("creative", "prompt", "main", "brief"), edge("style", "style", "main", "style")]))
        let app = try await store.draft(name: "创意与风格", graph: graph)
        let version = try await store.publish(app.id)
        let job = try await store.submit(workflow: app.id, version: version.version, inputs: ["brief": "年会主视觉需要气球与彩旗。"], context: runner)
        try await wait { try await [.succeeded, .failed].contains(store.job(job.id).status) }
        let finished = try await store.job(job.id)
        XCTAssertEqual(finished.status, .succeeded, finished.error ?? "")
        XCTAssertEqual(finished.completedNodes, ["brief", "creative", "style", "main"])
        let calls = transport.calls.filter { $0.operation == "run" }
        XCTAssertEqual(calls.map(\.workflowId), ["wf-cre-1", "wf-sty-1", "wf-gen-1"])
        XCTAssertTrue(calls.last?.input["brief"]?.stringValue?.hasPrefix("整理后的 M1 提示词") == true)
        let raw = try JSONValue.parse(Data(contentsOf: store.file))
        let key = "refined-brief-v1:4076:\(app.id):creative"
        XCTAssertEqual(raw["creativeHistory"]?[key]?.arrayValue?.first?["brief"], "年会主视觉需要气球与彩旗。")
    }

    private func replay(_ root: URL) throws -> (RunContext, MockAlphaTransport) {
        let transport = try MockAlphaTransport(directory: Self.repo.appendingPathComponent("tests/fixtures/alpha/image"))
        let roles = ["generate": "wf-gen-1", "refine": "wf-ref-1", "fusion": "wf-fus-1", "separation": "wf-sep-1",
                     "vectorize": "wf-vec-1", "creative": "wf-cre-1", "style": "wf-sty-1"]
        var entries: [String: (workflowId: String, credential: AlphaCredential)] = [:]
        for (role, id) in roles { entries[InMemoryCredentialStore.key(role: role, project: "4076")] = (id, .token("test")) }
        return (RunContext(projectId: "4076", historyDirectory: root.appendingPathComponent("history"), alpha: transport,
                           credentials: InMemoryCredentialStore(entries)), transport)
    }

    func testAlphaExportMatchesThreeSourceKitsAndExcludesOldContent() throws {
        let gold = try fixture("alpha.json")
        let graph = try JSONDecoder().decode(PublishedGraph.self, from: JSONEncoder().encode(gold["graph"]))
        let project = AlphaPublishDraft.Project(id: "4076", name: "Sea AI Design", workflows: ["creative": "28174", "slideStyle": "29723", "deck": "29769"])
        let date = try Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse("2026-12-08T00:00:00.000Z")
        for scope in AlphaPublishDraft.Scope.allCases {
            let expected = try XCTUnwrap(gold["scopes"]?[scope.rawValue])
            let scoped = try AlphaPublishDraft.scoped(graph, scope: scope, selectedID: "deck")
            XCTAssertEqual(try JSONValue.parse(JSONEncoder().encode(scoped)), expected["scoped"])
            let kit = try AlphaPublishDraft.prepare(graph, name: " 离线设计 ", requirements: " 桌面优先 ", project: project,
                                                   scope: scope, selectedID: "deck", now: date)
            XCTAssertEqual(kit, expected["kit"], scope.rawValue)
            XCTAssertFalse(String(decoding: try JSONEncoder().encode(kit), as: UTF8.self).contains("不应导出"))
            XCTAssertEqual(AlphaPublishDraft.filename, expected["filename"]?.stringValue)
        }
    }

    private func check(_ message: JSONValue?, _ work: () async throws -> Void, file: StaticString = #filePath, line: UInt = #line) async {
        do { try await work(); XCTFail("预期失败", file: file, line: line) }
        catch { XCTAssertEqual(error.localizedDescription, message?.stringValue, file: file, line: line) }
    }

    private func wait(_ predicate: () async throws -> Bool) async throws {
        for _ in 0..<400 {
            if try await predicate() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw GraphRuleError("未观察到预期任务状态")
    }
}

private extension GraphDocument { var asPublishGraph: PublishedGraph { PublishedGraph(self) } }

private actor PublishGate {
    private(set) var calls: [String] = []
    private var open = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func enter(_ text: String) async {
        calls.append(text)
        if !open { await withCheckedContinuation { waiters.append($0) } }
    }
    func release() {
        open = true
        for waiter in waiters { waiter.resume() }
        waiters = []
    }
}

private struct PublishRecorder: NodeExecutor {
    let gate: PublishGate
    func run(node: GraphNode, inputs: [String: [PortInput]], context: RunContext) async throws -> NodeOutput {
        await gate.enter(inputs["brief"]?.first?.value.stringValue ?? "")
        return NodeOutput(status: .done, mock: true, result: ["candidates": [["id": "fake", "url": PublishStoreTests.png]]], resultType: .image)
    }
}
