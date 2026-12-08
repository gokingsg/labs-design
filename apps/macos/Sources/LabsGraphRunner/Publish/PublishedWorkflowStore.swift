import Foundation
import LabsGraphCore

/// `server/workflows.js` draft/publish/submit/pump. One owner per data directory;
/// the web service and native application may exchange the file, not write it concurrently.
public actor PublishedWorkflowStore {
    public nonisolated let file: URL
    private let root: URL
    private let clock: @Sendable () -> Date
    private var state: [String: JSONValue]

    public enum Event: Sendable {
        case started(PublishedJob)
        case progress(PublishedJob)
        case finished(PublishedJob, [String: NodeOutput])
    }
    private struct Work {
        let id: String
        let definition: CompiledGraph
        let context: RunContext
        let executors: [String: NodeExecutor]
        let event: @Sendable (Event) async -> Void
    }
    private var pending: [Work] = []
    private var pumping = false

    public init(root: URL, clock: @escaping @Sendable () -> Date = { Date() }) throws {
        self.root = root
        self.file = root.appendingPathComponent("apps", isDirectory: true).appendingPathComponent("workflows.json")
        self.clock = clock
        try Self.check(file, root: root)
        var initial: [String: JSONValue]
        do {
            guard let existing = try JSONValue.parse(Data(contentsOf: file)).objectValue,
                  existing["workflows"]?.objectValue != nil, existing["jobs"]?.objectValue != nil else {
                throw GraphRuleError("工作流存档格式不正确，已保留原文件。")
            }
            initial = existing
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            initial = ["workflows": [:], "jobs": [:]]
        }
        let original = initial
        if initial["creativeHistory"] == nil || initial["creativeHistory"] == .null { initial["creativeHistory"] = [:] }
        var jobs = initial["jobs"]?.objectValue ?? [:]
        let time = Self.timestamp(clock())
        for id in jobs.keys {
            guard var job = jobs[id]?.objectValue, Self.active(job["status"]) else { continue }
            job["status"] = "failed"
            job["error"] = "后台重启中断了任务，请重新提交。"
            job["finishedAt"] = .string(time)
            jobs[id] = .object(job)
        }
        initial["jobs"] = .object(jobs)
        var workflows = initial["workflows"]?.objectValue ?? [:]
        for (id, name, defId) in Self.builtins where workflows[id] == nil || workflows[id] == .null {
            let graph = PublishedGraph(GraphDocument(nodes: [GraphNode(id: "main", position: .zero, data: NodeData(defId: defId))]))
            let version = try Self.version(1, graph: graph, time: time)
            workflows[id] = .object(["id": .string(id), "name": .string(name), "draft": try Self.json(graph), "versions": .array([version])])
        }
        initial["workflows"] = .object(workflows)
        if initial != original { try Self.write(initial, to: file, root: root) }
        self.state = initial
    }

    public static let builtins = [
        ("visual-generate", "生成主视觉方案", "M1"), ("visual-refine", "修改主视觉", "M2"),
        ("visual-fusion", "前景背景融合", "image.fusion"), ("visual-separate", "前景背景分离", "image.separate"),
        ("visual-vectorize", "PNG 转 SVG", "image.vectorize"),
    ]

    public func list() throws -> [PublishedWorkflow] {
        let table = state["workflows"]?.objectValue ?? [:]
        let builtinIDs = Self.builtins.map { $0.0 }
        let keys = builtinIDs + table.keys.filter { !builtinIDs.contains($0) }.sorted()
        return try keys.compactMap { id in try table[id].map { try Self.decode(PublishedWorkflow.self, $0) } }
    }

    public func workflow(_ id: String) throws -> PublishedWorkflow { try Self.decode(PublishedWorkflow.self, .object(rawWorkflow(id))) }

    @discardableResult public func draft(id: String? = nil, name: String, description: String? = nil,
                                         graph: PublishedGraph) throws -> PublishedWorkflow {
        let trimmed = JSStringify.trim(name)
        guard !trimmed.isEmpty, name.utf16.count <= 100 else { throw GraphRuleError("请输入 1–100 字的功能名称。") }
        _ = try GraphCompiler.compileGraph(graph.document)
        let key = id.flatMap { $0.isEmpty ? nil : $0 }
        var raw = try key.map(rawWorkflow) ?? ["id": .string(UUID().uuidString.lowercased()), "versions": []]
        raw["name"] = .string(trimmed)
        if let description { raw["description"] = .string(JSStringify.trim(description)) }
        raw["draft"] = try Self.json(graph)
        let value = try Self.decode(PublishedWorkflow.self, .object(raw))
        try replace("workflows", key: value.id, with: .object(raw))
        return value
    }

    @discardableResult public func publish(_ id: String) throws -> PublishedVersion {
        var raw = try rawWorkflow(id)
        let workflow = try Self.decode(PublishedWorkflow.self, .object(raw))
        let version = try Self.version(workflow.versions.count + 1, graph: workflow.draft, time: Self.timestamp(clock()))
        raw["versions"] = .array((raw["versions"]?.arrayValue ?? []) + [version])
        try replace("workflows", key: id, with: .object(raw))
        return try Self.decode(PublishedVersion.self, version)
    }

    public func jobs(projectId: String? = nil) throws -> [PublishedJob] {
        try (state["jobs"]?.objectValue ?? [:]).values.map { try Self.decode(PublishedJob.self, $0) }
            .filter { projectId == nil || ($0.projectId ?? "4076") == projectId }
            .sorted { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
    }

    public func job(_ id: String) throws -> PublishedJob {
        guard let raw = state["jobs"]?[id] else { throw GraphRuleError("任务不存在。") }
        return try Self.decode(PublishedJob.self, raw)
    }

    @discardableResult public func submit(workflow id: String, version: Int, inputs: JSONValue, requestId: String? = nil,
                                          context: RunContext, executors: [String: NodeExecutor] = StandardExecutors.all(),
                                          event: @escaping @Sendable (Event) async -> Void = { _ in }) throws -> PublishedJob {
        let workflow = try workflow(id)
        guard let release = workflow.versions.first(where: { $0.version == version }) else {
            throw GraphRuleError("必须指定已发布的版本号。")
        }
        let checked = JSONValue.object(try PublishInputs.validate(inputs, fields: release.definition.fields))
        let all = state["jobs"]?.objectValue ?? [:]
        if let requestId, !requestId.isEmpty,
           let old = all.values.first(where: {
               $0["workflowId"] == .string(id) && $0["requestId"] == .string(requestId)
                   && ($0["projectId"]?.stringValue ?? "4076") == context.projectId
           }) {
            guard old["version"] == .number(Double(version)), let oldInputs = old["inputs"],
                  JSStringify.stringify(oldInputs).utf8.elementsEqual(JSStringify.stringify(checked).utf8) else {
                throw GraphRuleError("同一请求标识不能用于不同输入。")
            }
            return try Self.decode(PublishedJob.self, old)
        }
        guard all.values.filter({ Self.active($0["status"]) }).count < 20 else {
            throw GraphRuleError("任务队列已满，请稍后再试。")
        }
        let jobID = UUID().uuidString.lowercased()
        var raw: [String: JSONValue] = [
            "id": .string(jobID), "projectId": .string(context.projectId), "workflowId": .string(id), "version": .number(Double(version)),
            "inputs": checked, "status": "queued", "createdAt": .string(Self.timestamp(clock())),
            "completedNodes": [], "totalNodes": .number(Double(release.definition.nodes.count)),
        ]
        if let requestId { raw["requestId"] = .string(requestId) }
        if context.alpha.producesMockResults { raw["mock"] = true }
        try replace("jobs", key: jobID, with: .object(raw))
        pending.append(Work(id: jobID, definition: release.definition, context: context, executors: executors, event: event))
        if !pumping {
            pumping = true
            Task { await pump() }
        }
        return try Self.decode(PublishedJob.self, .object(raw))
    }

    private func pump() async {
        // Actor reentrancy allows submit/list while a platform request is awaiting. Only this pump consumes the FIFO.
        while !pending.isEmpty {
            let work = pending.removeFirst()
            guard var raw = state["jobs"]?[work.id]?.objectValue, let inputs = raw["inputs"]?.objectValue else { continue }
            var runner = PublishedExecution(definition: work.definition, inputs: inputs, context: work.context,
                                            executors: work.executors, workflowID: raw["workflowId"]?.stringValue ?? "")
            do {
                raw["status"] = "running"
                raw["startedAt"] = .string(Self.timestamp(clock()))
                try replace("jobs", key: work.id, with: .object(raw))
                await work.event(.started(try Self.decode(PublishedJob.self, .object(raw))))
                for id in work.definition.order {
                    raw["currentNode"] = .string(id)
                    try replace("jobs", key: work.id, with: .object(raw))
                    await work.event(.progress(try Self.decode(PublishedJob.self, .object(raw))))
                    var history = state["creativeHistory"]?.objectValue ?? [:]
                    try await runner.step(id, history: &history)
                    raw["completedNodes"] = .array((raw["completedNodes"]?.arrayValue ?? []) + [.string(id)])
                    raw["result"] = runner.result
                    raw["mock"] = .bool(work.context.alpha.producesMockResults || runner.outputs.values.contains(where: \.mock))
                    var next = state
                    Self.set(&next, "jobs", key: work.id, value: .object(raw))
                    next["creativeHistory"] = .object(history)
                    try save(next)
                    await work.event(.progress(try Self.decode(PublishedJob.self, .object(raw))))
                }
                raw["status"] = "succeeded"
            } catch {
                raw["status"] = "failed"
                raw["error"] = .string(runnerMessage(error))
            }
            raw["finishedAt"] = .string(Self.timestamp(clock()))
            do { try replace("jobs", key: work.id, with: .object(raw)) }
            catch {
                raw["status"] = "failed"
                raw["error"] = .string("保存任务失败：" + error.localizedDescription)
                Self.set(&state, "jobs", key: work.id, value: .object(raw))
            }
            if let job = try? Self.decode(PublishedJob.self, .object(raw)) { await work.event(.finished(job, runner.outputs)) }
        }
        pumping = false
    }

    private func rawWorkflow(_ id: String) throws -> [String: JSONValue] {
        guard let raw = state["workflows"]?[id]?.objectValue else { throw GraphRuleError("工作流不存在。") }
        return raw
    }

    private func save(_ next: [String: JSONValue]) throws {
        try Self.write(next, to: file, root: root)
        state = next
    }

    private func replace(_ table: String, key: String, with value: JSONValue) throws {
        var next = state
        Self.set(&next, table, key: key, value: value)
        try save(next)
    }

    private static func set(_ state: inout [String: JSONValue], _ table: String, key: String, value: JSONValue) {
        var contents = state[table]?.objectValue ?? [:]
        contents[key] = value
        state[table] = .object(contents)
    }

    private static func active(_ status: JSONValue?) -> Bool { status == "queued" || status == "running" }

    private static func version(_ number: Int, graph: PublishedGraph, time: String) throws -> JSONValue {
        .object(["version": .number(Double(number)), "publishedAt": .string(time),
                 "definition": try json(GraphCompiler.compileGraph(graph.document))])
    }

    private static func timestamp(_ date: Date) -> String { date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }

    private static func json(_ value: some Encodable) throws -> JSONValue {
        try JSONValue.parse(JSONEncoder().encode(value))
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ value: JSONValue) throws -> T {
        try JSONDecoder().decode(type, from: JSONEncoder().encode(value))
    }

    private static func check(_ file: URL, root: URL) throws {
        let parent = file.deletingLastPathComponent()
        guard parent.resolvingSymlinksInPath().path == root.resolvingSymlinksInPath().appendingPathComponent("apps").path,
              (try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)) == nil else {
            throw GraphRuleError("工作流文件不在数据目录内。")
        }
    }

    private static func write(_ state: [String: JSONValue], to file: URL, root: URL) throws {
        try check(file, root: root)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(JSONValue.object(state)).write(to: file, options: .atomic)
    }
}
