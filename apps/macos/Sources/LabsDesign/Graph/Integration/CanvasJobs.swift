import Foundation
import LabsGraphCore
import LabsGraphRunner

struct CanvasJob: Identifiable, Codable {
    /// 早期记录里的 "review"（待复核）读作 done：产品不设待复核状态（用户决定 2026-12-09）。
    enum Status: String, Codable {
        case running, done, error, interrupted

        init(from decoder: Decoder) throws {
            let raw = try decoder.singleValueContainer().decode(String.self)
            guard let value = raw == "review" ? .done : Status(rawValue: raw) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "未知任务状态 \(raw)"))
            }
            self = value
        }

        var label: String {
            switch self {
            case .running: "运行中"
            case .done: "完成"
            case .error: "失败"
            case .interrupted: "中断"
            }
        }
    }

    /// `simulate` 只用于读出早期的模拟试跑记录，新记录不再使用（app 不再提供模拟试跑，2026-12-09）。
    enum Mode: String, Codable { case node, live, simulate }
    struct App: Codable, Equatable {
        let id: String
        let name: String
        let version: Int
        var label: String { "应用 · \(name) v\(version)" }
    }
    struct Node: Codable { let id: String; let title: String }
    struct Candidate: Codable { let url: String; let title: String }
    struct Output: Codable {
        let status: RunStatus
        let mock: Bool
        let notes: String?
        let durationMs: Int
        let ports: [String: JSONValue]
        let result: JSONValue?
        let resultType: PortType?

        init(_ output: NodeOutput) {
            status = output.status; mock = output.mock; notes = output.notes; durationMs = output.durationMs
            ports = output.ports; result = output.result; resultType = output.resultType
        }

        var value: NodeOutput {
            NodeOutput(status: status, ports: ports, notes: notes, mock: mock, durationMs: durationMs,
                       result: result, resultType: resultType)
        }
    }

    let id: String
    let name: String
    let projectId: String
    /// 运行所在的工作流（一个项目可有多份，2026-12-09 起记录）；早期记录没有，读作主工作流。
    let workflow: String?
    var workflowName: String { workflow ?? CanvasProjectFolderBridge.defaultWorkflow }
    // Optional JSONValue 经合成 Codable；.null 会写出显式 null，与浏览器任务同构。
    private(set) var version: JSONValue? = .null
    private(set) var source = "canvas"
    var status: Status = .running
    var inputs: [String: JSONValue] = [:]
    let nodes: [Node]
    var currentNode: String?
    var completed: [String] = []
    let createdAt: Date
    let mode: Mode
    var finishedAt: Date?
    var durationMs: Int?
    var error: String?
    var mock: Bool
    let alphaProjectId: String
    var historyIds: [String] = []
    var candidates: [Candidate] = []
    var outputs: [String: Output] = [:]
    let draft: CanvasDraftSnapshot
    let app: App?

    init(project: String?, workflow: String? = nil, mode: Mode, nodeID: String?, document: GraphDocument,
         alphaProject: String, now: Date, app: App? = nil, id: String? = nil, mock: Bool = false) {
        self.id = id ?? UUID().uuidString.lowercased()
        self.app = app
        projectId = project ?? "unassigned"
        self.workflow = app == nil ? workflow : nil
        self.mode = mode
        nodes = document.nodes.filter { mode != .node || $0.id == nodeID }.map {
            Node(id: $0.id, title: NodeCatalog.standard.definition($0.data.defId)?.title ?? $0.data.defId)
        }
        name = switch mode {
        case .node: nodes.first?.title ?? "运行本节点"
        case .live: app?.label ?? "运行整图"
        case .simulate: "运行整图"
        }
        currentNode = nodes.first?.id
        createdAt = now
        self.mock = mock || mode == .simulate
        alphaProjectId = alphaProject
        draft = CanvasDraftSnapshot(document)
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, projectId, workflow, version, source, status, inputs, nodes, currentNode, completed, createdAt
        case mode, finishedAt, durationMs, error, mock, alphaProjectId, historyIds, candidates, outputs, draft, app
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(projectId, forKey: .projectId)
        try values.encodeIfPresent(workflow, forKey: .workflow)
        try values.encodeNil(forKey: .version)
        try values.encode("canvas", forKey: .source)
        try values.encode(status, forKey: .status)
        try values.encode(inputs, forKey: .inputs)
        try values.encode(nodes, forKey: .nodes)
        try values.encode(currentNode, forKey: .currentNode)
        try values.encode(completed, forKey: .completed)
        try values.encode(createdAt, forKey: .createdAt)
        try values.encode(mode, forKey: .mode)
        try values.encode(finishedAt, forKey: .finishedAt)
        try values.encode(durationMs, forKey: .durationMs)
        try values.encode(error, forKey: .error)
        try values.encode(mock, forKey: .mock)
        try values.encode(alphaProjectId, forKey: .alphaProjectId)
        try values.encode(historyIds, forKey: .historyIds)
        try values.encode(candidates, forKey: .candidates)
        try values.encode(outputs, forKey: .outputs)
        try values.encode(draft, forKey: .draft)
        try values.encodeIfPresent(app, forKey: .app)
    }

    var labsProject: String? { projectId == "unassigned" ? nil : projectId }
    var focusNode: String? { currentNode ?? nodes.first?.id }

    mutating func stop(at end: Date) {
        finishedAt = end
        durationMs = Int(max(0, end.timeIntervalSince(createdAt) * 1_000))
    }
}

struct CanvasRunStart {
    let mode: CanvasJob.Mode
    let nodeID: String?
    let document: GraphDocument
    let alphaProject: String
}

struct CanvasRunFinish {
    let outputs: [String: NodeOutput]
    let summary: RunSummary
}

/// 与原生 app 生命周期一致。工作区只读；X04 可按任务 UUID 幂等迁入。
@MainActor
final class CanvasJobs: ObservableObject {
    private static let shared = CanvasJobs(root: CanvasDataDirectory.live)
    static func appDefault() -> CanvasJobs { CanvasDataDirectory.isTesting ? CanvasJobs(root: nil) : shared }

    @Published private(set) var records: [CanvasJob] = []
    @Published private(set) var issue: String?
    private let root: URL?
    private var readable = true
    private let now: () -> Date
    // Retain fields from newer versions when known fields (e.g. status at restart) are rewritten.
    private var importedRecords: [String: JSONValue] = [:]
    private struct ArchiveBaseline { let directory: URL; let ids: Set<String> }
    private var activeArchives: [String: ArchiveBaseline] = [:]
    private var file: URL? { root.map { CanvasDataDirectory.canvas(in: $0).appendingPathComponent("jobs.json") } }

    init(root: URL?, now: @escaping () -> Date = Date.init) {
        self.root = root; self.now = now
        guard let file, let root else { return }
        do {
            try CanvasDataDirectory.check(file, in: root)
            let data = try Data(contentsOf: file)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .custom { decoder in
                let container = try decoder.singleValueContainer()
                let text = try container.decode(String.self)
                if let value = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text) { return value }
                return try Date.ISO8601FormatStyle().parse(text)
            }
            let decoded = try decoder.decode([CanvasJob].self, from: data)
            if let raw = try JSONValue.parse(data).arrayValue {
                for item in raw {
                    if let id = item["id"]?.stringValue { importedRecords[id] = item }
                }
            }
            records = Array(decoded.sorted { $0.createdAt > $1.createdAt }.prefix(500))
            var changed = decoded.count != records.count
            for index in records.indices {
                if records[index].status == .running {
                    records[index].status = .interrupted
                    records[index].error = "应用退出时运行未完成"
                    // 崩溃时刻未知，不能用下次启动时间冒充运行耗时。
                    changed = true
                }
            }
            if changed { persist() }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // 首次运行，无需建文件。
        } catch {
            readable = false
            issue = "无法读取画布运行记录；已保留原文件。\(error.localizedDescription)"
        }
    }

    @discardableResult
    func start(_ event: CanvasRunStart, project: String?, workflow: String? = nil, history: URL, app: CanvasJob.App? = nil,
               runID: String? = nil, mock: Bool = false, captureArchive: Bool = true) -> String {
        if let runID, record(runID) != nil {
            if captureArchive, activeArchives[runID] == nil { captureBaseline(runID, in: history) }
            return runID
        }
        let job = CanvasJob(project: project, workflow: workflow, mode: event.mode, nodeID: event.nodeID, document: event.document,
                            alphaProject: event.alphaProject, now: now(), app: app, id: runID, mock: mock)
        if captureArchive { captureBaseline(job.id, in: history) }
        records.insert(job, at: 0)
        if records.count > 500 { records.removeLast(records.count - 500) }
        persist()
        return job.id
    }

    func finish(_ id: String, _ event: CanvasRunFinish) {
        let baseline = activeArchives.removeValue(forKey: id)
        guard let index = records.firstIndex(where: { $0.id == id && $0.status == .running }) else { return }
        var job = records[index]
        let summary = event.summary
        job.stop(at: now())
        job.status = summary.cancelled ? .interrupted : (!summary.ok || summary.failed > 0 ? .error : .done)
        job.error = summary.cancelled ? "运行已取消。" : (summary.error ?? summary.failures.first?.reason)
        job.currentNode = job.mode == .node ? job.nodes.first?.id : (summary.failures.first?.nodeId
            ?? job.nodes.first?.id)
        job.completed = job.nodes.map(\.id).filter { id in
            event.outputs[id].map { $0.status == .done } ?? false
        }
        job.mock = job.mock || event.outputs.values.contains(where: \.mock)
        job.outputs = event.outputs.mapValues(CanvasJob.Output.init)
        let refs = CanvasArchiveReference.collect(from: job.outputs)
        job.candidates = refs.images.map { .init(url: $0.url, title: $0.title ?? job.name) }
        if let baseline {
            job.historyIds = refs.ids.filter { id in
                !baseline.ids.contains(id) && FileManager.default.fileExists(atPath: baseline.directory.appendingPathComponent(id).path)
            }.sorted()
        }
        records[index] = job
        persist()
    }

    private func captureBaseline(_ id: String, in history: URL) {
        let existing = (try? FileManager.default.contentsOfDirectory(atPath: history.path)) ?? []
        activeArchives[id] = ArchiveBaseline(directory: history, ids: Set(existing))
    }

    func record(_ id: String) -> CanvasJob? { records.first { $0.id == id } }

    /// 与 sea flow 画板一致：画布保留整条工作流每个节点的最近结果，而不只是某一次运行的节点。
    /// 按节点取本项目记录里最新的一份输出（节点 ID 与类型都要与当前文档一致；记录已按时间倒序）。
    func latestOutputs(project: String?, workflow: String = CanvasProjectFolderBridge.defaultWorkflow,
                       matching document: GraphDocument) -> [String: NodeOutput] {
        let key = project ?? "unassigned"
        let wanted = Dictionary(document.nodes.map { ($0.id, $0.data.defId) }, uniquingKeysWith: { first, _ in first })
        var result: [String: NodeOutput] = [:]
        for job in records where job.projectId == key && job.app == nil && job.workflowName == workflow {
            let types = Dictionary(job.draft.document.nodes.map { ($0.id, $0.data.defId) }, uniquingKeysWith: { first, _ in first })
            for (id, output) in job.outputs where result[id] == nil && wanted[id] != nil && types[id] == wanted[id] {
                result[id] = output.value
            }
            if result.count == wanted.count { break }
        }
        return result
    }

    /// 与 jobs.json 相同的编码（项目文件夹的 runs.json 复用，A2）。
    static var recordEncoder: JSONEncoder {
        let encoder = CanvasDraftSnapshot.encoder
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        return encoder
    }
    static func encode(_ job: CanvasJob) throws -> Data { try recordEncoder.encode(job) }

    private func persist() {
        guard let root, let file, readable else { return }
        do {
            try CanvasDataDirectory.check(file, in: root)
            let encoded = try Self.recordEncoder.encode(records)
            let data: Data
            if !importedRecords.isEmpty, let array = try JSONValue.parse(encoded).arrayValue {
                let merged = array.map { value in
                    guard let id = value["id"]?.stringValue, let old = importedRecords[id] else { return value }
                    return Self.mergingRecord(old, with: value)
                }
                data = try CanvasDraftSnapshot.encoder.encode(JSONValue.array(merged))
            } else { data = encoded }
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            issue = nil
        } catch {
            issue = "保存画布运行记录失败：\(error.localizedDescription)"
        }
    }

    private static func mergingRecord(_ old: JSONValue, with value: JSONValue) -> JSONValue {
        if let previous = old.objectValue, let next = value.objectValue {
            return .object(previous.merging(next) { mergingRecord($0, with: $1) })
        }
        if let previous = old.arrayValue, let next = value.arrayValue, previous.count == next.count {
            return .array(zip(previous, next).map { mergingRecord($0.0, with: $0.1) })
        }
        return value
    }
}

struct CanvasArchiveReference {
    let url: String
    let title: String?
    let id: String

    static func validID(_ value: String) -> Bool {
        value.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil
    }

    static func parse(_ url: String, title: String? = nil) -> Self? {
        let prefix = "/api/history/"
        guard url.hasPrefix(prefix) else { return nil }
        let parts = url.dropFirst(prefix.count).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, validID(String(parts[0])), let file = parts[1].removingPercentEncoding,
              !file.isEmpty, file != ".", file != "..", !file.contains("/"), !file.contains("\\"), !file.contains("?") else { return nil }
        return Self(url: url, title: title, id: String(parts[0]))
    }

    static func collect(from outputs: [String: CanvasJob.Output]) -> (files: [Self], images: [Self], ids: Set<String>) {
        var files: [Self] = [], images: [Self] = [], ids = Set<String>()
        var seen = Set<String>(), seenImages = Set<String>()
        func add(_ url: String, title: String?, resultImage: Bool) {
            guard let ref = parse(url, title: title) else { return }
            ids.insert(ref.id)
            if seen.insert(url).inserted { files.append(ref) }
            if resultImage, ["png", "jpg", "jpeg", "webp", "gif", "svg"].contains((url as NSString).pathExtension.lowercased()),
               seenImages.insert(url).inserted { images.append(ref) }
        }
        let referenceKeys: Set<String> = ["refs", "references", "provenance", "input", "inputs", "source", "style"]
        func walk(_ value: JSONValue, title: String? = nil, resultImage: Bool = true) {
            switch value {
            case .string(let url): add(url, title: title, resultImage: resultImage)
            case .array(let values): for child in values { walk(child, title: title, resultImage: resultImage) }
            case .object(let object):
                let label = object["title"]?.stringValue ?? object["label"]?.stringValue ?? title
                if let id = object["historyId"]?.stringValue, validID(id) {
                    ids.insert(id)
                    if object["url"]?.stringValue == nil, let file = object["file"]?.stringValue {
                        add("/api/history/\(id)/\(file)", title: label, resultImage: resultImage)
                    }
                }
                for key in object.keys.sorted() {
                    if let child = object[key] { walk(child, title: label, resultImage: resultImage && !referenceKeys.contains(key)) }
                }
            default: break
            }
        }
        for id in outputs.keys.sorted() {
            guard let output = outputs[id] else { continue }
            if let result = output.result { walk(result) }
            walk(.object(output.ports))
        }
        return (files, images, ids)
    }

    static func missing(in job: CanvasJob, history: URL) -> Bool {
        let refs = collect(from: job.outputs)
        return job.historyIds.contains { id in
            !validID(id) || !FileManager.default.fileExists(atPath: history.appendingPathComponent(id).path)
        } || (refs.files.map(\.url) + job.candidates.map(\.url)).contains { url in
            guard parse(url) != nil, let file = CanvasBodyImageLoader.historyFile(url, history: history) else { return true }
            return !FileManager.default.fileExists(atPath: file.path)
        }
    }
}

/// X04 提供实际写入者；PC08 不生成占位 ID，也不修改 workspace.json。
protocol CanvasProjectAssetWriting {
    /// 返回实际登记的素材 ID；未接入实现只报错，不返回占位值。
    func save(projectID: String, candidate: CanvasJob.Candidate) async throws -> String
}

struct UnavailableCanvasProjectAssetWriter: CanvasProjectAssetWriting {
    static let reason = "项目素材写入待接入（依赖 X04）"
    func save(projectID: String, candidate: CanvasJob.Candidate) async throws -> String { throw CanvasFileError(Self.reason) }
}
