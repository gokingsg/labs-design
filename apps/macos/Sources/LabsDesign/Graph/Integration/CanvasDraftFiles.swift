import Foundation
import LabsGraphCore

struct CanvasFileError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum CanvasDataDirectory {
    static var isTesting: Bool { NSClassFromString("XCTestCase") != nil }
    static var testScratch: URL {
        (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
            .appendingPathComponent(".build/pc08-tmp", isDirectory: true)
    }
    static var live: URL? {
        guard !isTesting else { return nil }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Labs Design", isDirectory: true)
    }

    static func canvas(in root: URL) -> URL {
        root.appendingPathComponent("canvas", isDirectory: true)
    }

    // 不跟随草稿目录或文件上的符号链接。
    static func check(_ file: URL, in root: URL) throws {
        let expected = root.resolvingSymlinksInPath().appendingPathComponent("canvas").appendingPathComponent(file.lastPathComponent)
        let parent = file.deletingLastPathComponent().resolvingSymlinksInPath()
        guard parent.path == expected.deletingLastPathComponent().path,
              (try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)) == nil else {
            throw CanvasFileError("画布文件不在数据目录内。")
        }
    }
}

/// 草稿、导出及任务中的快照共用同一编解码器。
struct CanvasDraftSnapshot: Codable {
    let document: GraphDocument
    init(_ document: GraphDocument) { self.document = document }
    init(from decoder: Decoder) throws { self.document = try Self.decode(JSONValue(from: decoder)) }
    func encode(to encoder: Encoder) throws { try Self.value(document).encode(to: encoder) }

    static func read(_ data: Data) throws -> GraphDocument {
        let value: JSONValue
        do { value = try JSONValue.parse(data) }
        catch { throw CanvasFileError("不是有效的 JSON。") }
        return try decode(value)
    }

    static func write(_ document: GraphDocument) throws -> Data {
        try encoder.encode(CanvasDraftSnapshot(document))
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    struct NewerVersion: LocalizedError {
        let version: Double
        var errorDescription: String? {
            "草稿版本 \(version.formatted(.number.grouping(.never))) 高于当前支持的 \(GraphDocument.currentSchemaVersion)，请使用较新版本的应用。"
        }
    }

    private static func decode(_ value: JSONValue) throws -> GraphDocument {
        guard let object = value.objectValue else { throw CanvasFileError("草稿应为 JSON 对象。") }
        if let schema = object["schemaVersion"] {
            guard let number = schema.doubleValue, number.isFinite, number.rounded(.towardZero) == number, number >= 1 else {
                throw CanvasFileError("草稿版本必须为正整数。")
            }
            if number > Double(GraphDocument.currentSchemaVersion) { throw NewerVersion(version: number) }
        }
        guard let nodes = object["nodes"]?.arrayValue else { throw CanvasFileError("草稿缺少节点数组（nodes）。") }
        if let edges = object["edges"], edges.arrayValue == nil { throw CanvasFileError("连线（edges）必须为数组。") }
        var nodeIDs = Set<String>()
        for node in nodes {
            guard let id = node["id"]?.stringValue, !id.isEmpty, nodeIDs.insert(id).inserted else {
                throw CanvasFileError("节点 ID 为空或重复。")
            }
            guard let x = node["position"]?["x"]?.doubleValue, x.isFinite,
                  let y = node["position"]?["y"]?.doubleValue, y.isFinite else {
                throw CanvasFileError("节点 \(id) 的坐标无效。")
            }
            if let params = node["data"]?["params"], !params.isNull, params.objectValue == nil {
                throw CanvasFileError("节点 \(id) 的参数必须为对象。")
            }
        }
        var edgeIDs = Set<String>()
        for edge in object["edges"]?.arrayValue ?? [] {
            guard let id = edge["id"]?.stringValue, !id.isEmpty, edgeIDs.insert(id).inserted else {
                throw CanvasFileError("连线 ID 为空或重复。")
            }
            guard let from = edge["source"]?.stringValue, let to = edge["target"]?.stringValue,
                  nodeIDs.contains(from), nodeIDs.contains(to) else {
                throw CanvasFileError("连线 \(id) 引用的节点不存在。")
            }
        }
        if let viewport = object["viewport"], !viewport.isNull {
            guard let x = viewport["x"]?.doubleValue, x.isFinite, let y = viewport["y"]?.doubleValue, y.isFinite,
                  let zoom = viewport["zoom"]?.doubleValue, zoom.isFinite, zoom > 0 else {
                throw CanvasFileError("草稿视口无效。")
            }
        }
        var document: GraphDocument
        do { document = try GraphDocument(object: object) }
        catch { throw CanvasFileError(String(describing: error)) }
        // GraphCore 的坐标与视口没有 extra；借用父对象的同名键存扩展，写出时再合并。
        if let viewport = object["viewport"] {
            let fields = viewport.objectValue?.filter { !["x", "y", "zoom"].contains($0.key) } ?? [:]
            if viewport.isNull { document.extra["viewport"] = .null }
            else if !fields.isEmpty { document.extra["viewport"] = .object(fields) }
        }
        for (index, node) in nodes.enumerated() {
            let fields = node["position"]?.objectValue?.filter { !["x", "y"].contains($0.key) } ?? [:]
            if !fields.isEmpty { document.nodes[index].extra["position"] = .object(fields) }
            document.nodes[index].extra.removeValue(forKey: "selected")
        }
        for (index, edge) in (object["edges"]?.arrayValue ?? []).enumerated() {
            for key in ["sourceHandle", "targetHandle"] where edge[key] == .null { document.edges[index].extra[key] = .null }
        }
        return document
    }

    private static func value(_ document: GraphDocument) -> JSONValue {
        var root = document.object
        if let viewport = document.viewport {
            root["viewport"] = .object((document.extra["viewport"]?.objectValue ?? [:]).merging(viewport.object) { _, known in known })
        }
        root["nodes"] = .array(document.nodes.map { node in
            var object = node.object
            object.removeValue(forKey: "selected")
            object["data"] = .object(node.data.object.filter { !NodeData.runtimeKeys.contains($0.key) })
            object["position"] = .object((node.extra["position"]?.objectValue ?? [:]).merging(["x": .number(node.position.x), "y": .number(node.position.y)]) { _, known in known })
            return .object(object)
        })
        root["edges"] = .array(document.edges.map { edge in
            var object = edge.object
            object.removeValue(forKey: "selected")
            return .object(object)
        })
        return .object(root)
    }
}

struct CanvasDraftFiles {
    struct Loaded {
        var document = GraphDocument()
        var savedAt: Date?
        var notice: String?
    }

    let root: URL
    private var directory: URL { CanvasDataDirectory.canvas(in: root) }

    /// 一个项目可有多份工作流（用户决定 2026-12-09）：主工作流沿用旧文件 `<项目>.json`，
    /// 其它工作流存为同目录的 `<项目>@<工作流>.json`（仍在 canvas/ 内，不建子目录）。
    func file(for project: String?, workflow: String = CanvasProjectFolderBridge.defaultWorkflow) throws -> URL {
        let key = project ?? "unassigned"
        guard Self.safe(key), !key.contains("@"),
              key.lowercased() != "jobs", project == nil || key.lowercased() != "unassigned" else {
            throw CanvasFileError("项目 ID 无法用作草稿文件名。")
        }
        if workflow == CanvasProjectFolderBridge.defaultWorkflow { return directory.appendingPathComponent(key + ".json") }
        guard Self.safe(workflow) else { throw CanvasFileError("工作流名称无法用作草稿文件名。") }
        return directory.appendingPathComponent(key + "@" + workflow + ".json")
    }

    private static func safe(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.hasPrefix(".") && !name.contains("/") && !name.contains(":")
            && name.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
    }

    /// 本项目已保存的工作流名称（按修改时间从新到旧）；一份都没有时为空。
    func workflows(for project: String?) -> [(name: String, modifiedAt: Date?)] {
        let key = project ?? "unassigned"
        let names = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return names.compactMap { url -> (String, Date?)? in
            guard url.pathExtension == "json" else { return nil }
            let stem = url.deletingPathExtension().lastPathComponent
            let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if stem == key { return (CanvasProjectFolderBridge.defaultWorkflow, date) }
            guard stem.hasPrefix(key + "@") else { return nil }
            let name = String(stem.dropFirst(key.count + 1))
            return name.isEmpty ? nil : (name, date)
        }.sorted { ($0.1 ?? .distantPast) > ($1.1 ?? .distantPast) }
    }

    /// 改名：连同备份一起移动；目标已存在时报错。
    func rename(_ project: String?, from old: String, to new: String) throws {
        let source = try file(for: project, workflow: old), target = try file(for: project, workflow: new)
        try CanvasDataDirectory.check(source, in: root)
        try CanvasDataDirectory.check(target, in: root)
        guard !FileManager.default.fileExists(atPath: target.path) else { throw CanvasFileError("已有同名工作流「\(new)」。") }
        try FileManager.default.moveItem(at: source, to: target)
        let backup = source.appendingPathExtension("bak")
        if FileManager.default.fileExists(atPath: backup.path) {
            try? FileManager.default.moveItem(at: backup, to: target.appendingPathExtension("bak"))
        }
    }

    func load(_ project: String?, workflow: String = CanvasProjectFolderBridge.defaultWorkflow) throws -> Loaded {
        let main = try file(for: project, workflow: workflow), backup = main.appendingPathExtension("bak")
        try CanvasDataDirectory.check(main, in: root)
        try CanvasDataDirectory.check(backup, in: root)
        var damaged = [URL]()
        for file in [main, backup] {
            let data: Data
            do { data = try Data(contentsOf: file) }
            catch let error as CocoaError where error.code == .fileReadNoSuchFile { continue }
            do {
                let document = try CanvasDraftSnapshot.read(data)
                try preserve(damaged)
                let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                return Loaded(document: document, savedAt: date,
                              notice: file == backup ? "已从上一版草稿恢复；损坏文件如有已保留。" : nil)
            } catch let error as CanvasDraftSnapshot.NewerVersion { throw error }
            catch is CanvasFileError { damaged.append(file) }
        }
        try preserve(damaged)
        return Loaded(notice: damaged.isEmpty ? nil : "没有可用的草稿，已打开空画布并保留损坏文件。")
    }

    func save(_ document: GraphDocument, for project: String?, workflow: String = CanvasProjectFolderBridge.defaultWorkflow) throws {
        let data = try CanvasDraftSnapshot.write(document)
        let main = try file(for: project, workflow: workflow), backup = main.appendingPathExtension("bak")
        try CanvasDataDirectory.check(main, in: root)
        try CanvasDataDirectory.check(backup, in: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // 先保存上一版完整的主文件；若主文件不存在（例如从备份恢复），留住已知可用的备份。
        let previous: Data?
        do { previous = try Data(contentsOf: main) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { previous = nil }
        if let previous {
            do {
                _ = try CanvasDraftSnapshot.read(previous)
                try previous.write(to: backup, options: .atomic)
            } catch is CanvasFileError { try preserve([main]) }
        }
        try data.write(to: main, options: .atomic)
    }

    private func preserve(_ damaged: [URL]) throws {
        for file in damaged {
            try FileManager.default.moveItem(at: file, to: file.appendingPathExtension("corrupt-" + UUID().uuidString.lowercased()))
        }
    }
}
