import Foundation
import CoreGraphics

// docs/19 §3 契约（PC00）。修改须先在 docs/19 提修订并通知集成负责人。
// 文档模型与网页版草稿 `sea-flow-canvas-v2:<项目 id>` 同构；未识别字段放进 `extra` 原样写回。

// MARK: 3.1 文档模型

public struct GraphDocument: JSONObjectCodable, Equatable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var nodes: [GraphNode]
    public var edges: [GraphEdge]
    public var viewport: Viewport?
    public var extra: [String: JSONValue]

    public init(schemaVersion: Int = GraphDocument.currentSchemaVersion, nodes: [GraphNode] = [], edges: [GraphEdge] = [],
                viewport: Viewport? = nil, extra: [String: JSONValue] = [:]) {
        self.schemaVersion = schemaVersion; self.nodes = nodes; self.edges = edges; self.viewport = viewport; self.extra = extra
    }

    public init(object: [String: JSONValue]) throws {
        // 网页版草稿没有 schemaVersion，视为 1。
        let version = object["schemaVersion"]?.doubleValue.map(Int.init) ?? 1
        guard version <= GraphDocument.currentSchemaVersion else {
            throw GraphDecodingError("草稿版本 \(version) 高于当前支持的 \(GraphDocument.currentSchemaVersion)")
        }
        guard let nodes = object["nodes"]?.arrayValue else { throw GraphDecodingError("草稿缺少 nodes 数组") }
        schemaVersion = version
        self.nodes = try nodes.map { try GraphNode(value: $0) }
        edges = try (object["edges"]?.arrayValue ?? []).map { try GraphEdge(value: $0) }
        viewport = try object["viewport"].flatMap { $0.isNull ? nil : try Viewport(value: $0) }
        extra = object.removing(["schemaVersion", "nodes", "edges", "viewport"])
    }

    public var object: [String: JSONValue] {
        var result = extra
        result["schemaVersion"] = .number(Double(schemaVersion))
        result["nodes"] = .array(nodes.map { .object($0.object) })
        result["edges"] = .array(edges.map { .object($0.object) })
        if let viewport { result["viewport"] = .object(viewport.object) }
        return result
    }
}

public struct GraphNode: JSONObjectCodable, Equatable, Identifiable {
    public var id: String                    // 形如 iobrief_lx3k9a2，见 nodeFactory.nextId
    public var type: String                  // React Flow 组件名：sea / lab / refine，原样保留
    public var position: CGPoint
    public var style: NodeStyle?
    public var width: Double?                // NodeResizer 调整后的尺寸
    public var height: Double?
    public var data: NodeData
    public var extra: [String: JSONValue]

    public init(id: String, type: String = "sea", position: CGPoint, style: NodeStyle? = nil,
                width: Double? = nil, height: Double? = nil, data: NodeData, extra: [String: JSONValue] = [:]) {
        self.id = id; self.type = type; self.position = position; self.style = style
        self.width = width; self.height = height; self.data = data; self.extra = extra
    }

    init(value: JSONValue) throws {
        guard let object = value.objectValue else { throw GraphDecodingError("节点应为对象") }
        try self.init(object: object)
    }

    public init(object: [String: JSONValue]) throws {
        id = try object.requiredString("id", in: "节点")
        type = object["type"]?.stringValue ?? "sea"
        let point = object["position"]?.objectValue
        position = CGPoint(x: point?["x"]?.doubleValue ?? 0, y: point?["y"]?.doubleValue ?? 0)
        style = try object["style"].flatMap { $0.isNull ? nil : try NodeStyle(value: $0) }
        width = object["width"]?.doubleValue      // 与网页版一致：非数字视为未设置
        height = object["height"]?.doubleValue
        guard let data = object["data"]?.objectValue else { throw GraphDecodingError("节点 \(id) 缺少 data") }
        self.data = try NodeData(object: data)
        extra = object.removing(["id", "type", "position", "style", "width", "height", "data"])
    }

    public var object: [String: JSONValue] {
        var result = extra
        result["id"] = .string(id)
        result["type"] = .string(type)
        result["position"] = ["x": .number(position.x), "y": .number(position.y)]
        if let style { result["style"] = .object(style.object) }
        if let width { result["width"] = .number(width) }
        if let height { result["height"] = .number(height) }
        result["data"] = .object(data.object)
        return result
    }
}

public struct NodeStyle: JSONObjectCodable, Equatable {
    public var width: Double?
    public var height: Double?
    public var extra: [String: JSONValue]

    public init(width: Double? = nil, height: Double? = nil, extra: [String: JSONValue] = [:]) {
        self.width = width; self.height = height; self.extra = extra
    }

    init(value: JSONValue) throws {
        guard let object = value.objectValue else { throw GraphDecodingError("style 应为对象") }
        try self.init(object: object)
    }

    public init(object: [String: JSONValue]) throws {
        width = object["width"]?.doubleValue
        height = object["height"]?.doubleValue
        extra = object.removing(["width", "height"])
    }

    public var object: [String: JSONValue] {
        var result = extra
        if let width { result["width"] = .number(width) }
        if let height { result["height"] = .number(height) }
        return result
    }
}

/// 节点数据。运行态（status、output）不入盘：解码时丢弃，编码时不写。
public struct NodeData: JSONObjectCodable, Equatable {
    public static let runtimeKeys = ["status", "output", "unavailable"]

    public var defId: String
    public var params: [String: JSONValue]
    public var bypass: Bool
    public var extra: [String: JSONValue]

    public init(defId: String, params: [String: JSONValue] = [:], bypass: Bool = false, extra: [String: JSONValue] = [:]) {
        self.defId = defId; self.params = params; self.bypass = bypass; self.extra = extra
    }

    public init(object: [String: JSONValue]) throws {
        defId = try object.requiredString("defId", in: "节点数据")
        params = object["params"]?.objectValue ?? [:]
        bypass = object["bypass"]?.boolValue ?? false
        extra = object.removing(["defId", "params", "bypass"] + NodeData.runtimeKeys)
    }

    public var object: [String: JSONValue] {
        var result = extra
        result["defId"] = .string(defId)
        result["params"] = .object(params)
        result["bypass"] = .bool(bypass)
        return result
    }
}

public struct GraphEdge: JSONObjectCodable, Equatable, Identifiable {
    public var id: String
    public var source: String
    public var sourceHandle: String?         // 输出端口名；React Flow 允许为空
    public var target: String
    public var targetHandle: String?         // 输入端口名
    public var extra: [String: JSONValue]    // 网页版原样保存 React Flow 连线对象，常见 type: "default"

    public init(id: String, source: String, sourceHandle: String?, target: String, targetHandle: String?,
                extra: [String: JSONValue] = ["type": "default"]) {
        self.id = id; self.source = source; self.sourceHandle = sourceHandle
        self.target = target; self.targetHandle = targetHandle; self.extra = extra
    }

    init(value: JSONValue) throws {
        guard let object = value.objectValue else { throw GraphDecodingError("连线应为对象") }
        try self.init(object: object)
    }

    public init(object: [String: JSONValue]) throws {
        id = try object.requiredString("id", in: "连线")
        source = try object.requiredString("source", in: "连线")
        target = try object.requiredString("target", in: "连线")
        sourceHandle = object["sourceHandle"]?.stringValue
        targetHandle = object["targetHandle"]?.stringValue
        // 选中态属于界面状态，不入盘。
        extra = object.removing(["id", "source", "sourceHandle", "target", "targetHandle", "selected"])
    }

    public var object: [String: JSONValue] {
        var result = extra
        result["id"] = .string(id)
        result["source"] = .string(source)
        result["target"] = .string(target)
        if let sourceHandle { result["sourceHandle"] = .string(sourceHandle) }
        if let targetHandle { result["targetHandle"] = .string(targetHandle) }
        return result
    }
}

/// 视口：屏幕坐标 = 画布坐标 × zoom + (x, y)，与 React Flow 一致。
public struct Viewport: JSONObjectCodable, Equatable {
    public var x: Double
    public var y: Double
    public var zoom: Double

    public init(x: Double = 0, y: Double = 0, zoom: Double = 1) { self.x = x; self.y = y; self.zoom = zoom }

    init(value: JSONValue) throws {
        guard let object = value.objectValue else { throw GraphDecodingError("viewport 应为对象") }
        try self.init(object: object)
    }

    public init(object: [String: JSONValue]) throws {
        x = object["x"]?.doubleValue ?? 0
        y = object["y"]?.doubleValue ?? 0
        zoom = object["zoom"]?.doubleValue ?? 1
    }

    public var object: [String: JSONValue] { ["x": .number(x), "y": .number(y), "zoom": .number(zoom)] }
}

// MARK: 3.2 节点定义与端口

/// `palette` 自 2026-12-10 起只作色板节点的结果类型（节点内展示），不再用作端口：
/// 色板以图片和文字两个端口输出，可接到任何图片或文字输入（负责人决定）。
public enum PortType: String, Codable, CaseIterable, Sendable {
    case brief, text, image, layers, mask, regions, report, assets, config, file, any, palette, presentation, slideStyle
    /// 附加端口（ExtraPorts）：只收文字和图片。
    case extra
}

public struct PortSpec: Codable, Equatable, Sendable {
    public var name: String
    public var type: PortType
    public var optional: Bool
    public var multi: Bool

    public init(name: String, type: PortType, optional: Bool = false, multi: Bool = false) {
        self.name = name; self.type = type; self.optional = optional; self.multi = multi
    }
}

/// 节点的主参数（registry.js 的 `param`）。常用字段显式列出，其余放 `extra`。
public struct ParamSpec: Equatable, Sendable {
    public var key: String
    public var label: String
    public var kind: String                  // textarea / text / file / select …
    public var placeholder: String?
    public var accept: String?
    public var multi: Bool
    public var extra: [String: JSONValue]

    public init(key: String, label: String, kind: String, placeholder: String? = nil, accept: String? = nil,
                multi: Bool = false, extra: [String: JSONValue] = [:]) {
        self.key = key; self.label = label; self.kind = kind; self.placeholder = placeholder
        self.accept = accept; self.multi = multi; self.extra = extra
    }
}

public enum Executor: Equatable, Sendable {
    case alpha(role: String)                 // registry.js WORKFLOW_ROLES
    case local
    case unavailable
}

public struct NodeDefinition: Equatable, Sendable {
    public var id: String
    public var title: String
    public var group: String
    public var kind: String
    public var summary: String
    public var boundary: String?
    public var inputs: [PortSpec]
    public var outputs: [PortSpec]
    public var defaultParams: [String: JSONValue]
    public var param: ParamSpec?
    public var executor: Executor
    public var defaultWidth: Double          // nodeFactory.defaultWidth

    public init(id: String, title: String, group: String, kind: String = "sea", summary: String = "", boundary: String? = nil,
                inputs: [PortSpec] = [], outputs: [PortSpec] = [], defaultParams: [String: JSONValue] = [:],
                param: ParamSpec? = nil, executor: Executor = .unavailable, defaultWidth: Double = 208) {
        self.id = id; self.title = title; self.group = group; self.kind = kind; self.summary = summary; self.boundary = boundary
        self.inputs = inputs; self.outputs = outputs; self.defaultParams = defaultParams; self.param = param
        self.executor = executor; self.defaultWidth = defaultWidth
    }
}

public protocol NodeRegistry {
    func definition(_ id: String) -> NodeDefinition?
    var all: [NodeDefinition] { get }
    func compatible(_ from: PortType, _ to: PortType) -> Bool
}

extension NodeRegistry {
    /// registry.js `compatible`：类型相同，或任一端为 any。
    /// 附加端口另有规则：只收文字和图片（ExtraPorts，2026-12-10）。
    public func compatible(_ from: PortType, _ to: PortType) -> Bool {
        if to == .extra { return [.text, .brief, .image].contains(from) }
        if from == .extra { return false }
        return from == to || from == .any || to == .any
    }
}

/// 以定义列表构成的注册表。PC01 用迁移后的完整节点表实例化它。
public struct StaticNodeRegistry: NodeRegistry {
    public let all: [NodeDefinition]
    private let index: [String: NodeDefinition]

    public init(_ definitions: [NodeDefinition]) {
        all = definitions
        index = Dictionary(definitions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func definition(_ id: String) -> NodeDefinition? { index[id] }
}

// MARK: 3.3 执行结果（执行协议在 LabsGraphRunner）

/// 执行状态只表达执行结果：成功（done）、失败（error）、跳过（skipped）。
/// 早期版本（沿用网页版）还有 `review`「待复核」；产品不设这个状态（用户决定 2026-12-09），
/// 旧草稿、任务记录、存档里的 "review" 读取时按 `done` 处理。
public enum RunStatus: String, Codable, Sendable {
    case idle, queued, running, done, error, skipped

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let value = RunStatus(legacy: raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "未知执行状态 \(raw)"))
        }
        self = value
    }

    public init?(legacy raw: String) {
        if raw == "review" { self = .done } else if let value = RunStatus(rawValue: raw) { self = value } else { return nil }
    }
}

public struct NodeOutput: Equatable, Sendable {
    public var status: RunStatus
    public var ports: [String: JSONValue]
    public var notes: String?
    /// 没有真实执行的结果必须为 true 并在 notes 写明原因，界面显示「模拟」（AGENTS 硬规则 4）。
    public var mock: Bool
    public var durationMs: Int
    /// 节点自身展示的结果，对应网页版执行信封 `data: {portType, value}`。
    /// 有输出端口的节点通常等于主输出端口的值；没有输出端口的终端节点（io.output）只填这里。
    public var result: JSONValue?
    public var resultType: PortType?

    public init(status: RunStatus, ports: [String: JSONValue] = [:], notes: String? = nil, mock: Bool, durationMs: Int = 0,
                result: JSONValue? = nil, resultType: PortType? = nil) {
        self.status = status; self.ports = ports; self.notes = notes; self.mock = mock; self.durationMs = durationMs
        self.result = result; self.resultType = resultType
    }
}

// MARK: 3.5 编辑命令（画布只发命令，GraphEditor 应用并维护撤销栈，PC01）

public indirect enum GraphCommand: Equatable {
    case addNodes([GraphNode])
    case removeNodes(Set<String>)
    case moveNodes([String: CGPoint])
    case resizeNode(String, CGSize)
    case connect(GraphEdge)
    case disconnect(Set<String>)
    case setParams(String, [String: JSONValue])
    case setBypass(Set<String>, Bool)
    case batch([GraphCommand])
}
