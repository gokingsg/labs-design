import Foundation
import LabsAlpha
import LabsGraphCore

/// 运行模式（docs/19 §4 PC05a）：模拟试跑不调 Alpha（engine.js `run`）；真实运行按执行器表分派。
public enum RunMode: String, Sendable {
    case simulate
    case live
}

/// 失败节点定位：id 与原因（原生新增，网页版靠逐节点查看）。
public struct RunFailure: Equatable, Sendable {
    public var nodeId: String
    public var reason: String
    public init(nodeId: String, reason: String) { self.nodeId = nodeId; self.reason = reason }
}

/// 汇总，字段与 engine.js `run` 的 `{ok, total, failed, review, skipped}` 一致；
/// `failures` 与 `cancelled` 为原生新增（失败定位与取消）。
public struct RunSummary: Equatable, Sendable {
    public var ok: Bool
    public var total: Int
    public var failed: Int
    public var review: Int
    public var skipped: Int
    public var cancelled: Bool
    public var failures: [RunFailure]
    /// 整次失败的原因（如成环）；逐节点失败在 failures。
    public var error: String?

    public init(ok: Bool, total: Int, failed: Int, review: Int, skipped: Int,
                cancelled: Bool = false, failures: [RunFailure] = [], error: String? = nil) {
        self.ok = ok; self.total = total; self.failed = failed; self.review = review
        self.skipped = skipped; self.cancelled = cancelled; self.failures = failures
        self.error = error
    }
}

/// 一次整图/局部运行的完整结果。`paramPatch` 为需要写回草稿的参数合并补丁：
/// 值为 `nil` 时表示删除该键（对应网页版 `selectedCand: undefined`），集成层按
/// 「当前 params 合并补丁后 setParams」应用（PC01 的 setParams 是整体替换）。
public struct RunOutcome: Sendable {
    public var summary: RunSummary
    /// 本次运行新产生的节点输出（含真实运行的直达推送），键为节点 id。
    public var outputs: [String: NodeOutput]
    /// 真实运行需要写回草稿的参数（节点 id → 合并补丁）。
    public var paramPatches: [String: [String: JSONValue?]]

    public init(summary: RunSummary, outputs: [String: NodeOutput], paramPatches: [String: [String: JSONValue?]]) {
        self.summary = summary; self.outputs = outputs; self.paramPatches = paramPatches
    }

    /// 合并参数补丁：值为 nil 表示删除该键。
    public static func applying(patch: [String: JSONValue?], to params: [String: JSONValue]) -> [String: JSONValue] {
        var result = params
        for (key, value) in patch {
            if let value { result[key] = value } else { result.removeValue(forKey: key) }
        }
        return result
    }
}

/// 执行器除输出外还需写回节点参数（params.value、creativeResult 等，网页版在真实运行里
/// 直接 `updateNodeData(..., params:)`）时实现本协议；调度器优先调用 `runWithPatch`。
public protocol PatchingNodeExecutor: NodeExecutor {
    func runWithPatch(node: GraphNode, inputs: [String: [PortInput]], context: RunContext) async throws
        -> (output: NodeOutput, paramPatch: [String: JSONValue?])
}

extension PatchingNodeExecutor {
    public func run(node: GraphNode, inputs: [String: [PortInput]], context: RunContext) async throws -> NodeOutput {
        try await runWithPatch(node: node, inputs: inputs, context: context).output
    }
}

/// 执行器可见的图快照：文档节点（含 params）+ 执行投影连线 + 已完成输出。
/// M1/M2 等执行器照搬网页版的图遍历逻辑（gatherReferenceInputs、characterInputs 等）。
public struct ExecutorGraph {
    public var nodes: [String: GraphNode]
    public var edges: [ExecutionEdge]
    public var outputs: [String: NodeOutput]

    public init(nodes: [String: GraphNode], edges: [ExecutionEdge], outputs: [String: NodeOutput]) {
        self.nodes = nodes; self.edges = edges; self.outputs = outputs
    }

    public func node(_ id: String) -> GraphNode? { nodes[id] }

    /// 某节点某输入口的执行连线（保持文档顺序）。
    public func edgesInto(_ id: String, port: String) -> [ExecutionEdge] {
        edges.filter { $0.target == id && $0.targetHandle == port }
    }
}

/// 需要图上下文的执行器（同时返回参数补丁）。
public protocol GraphNodeExecutor: NodeExecutor {
    func run(node: GraphNode, inputs: [String: [PortInput]], graph: ExecutorGraph, context: RunContext) async throws
        -> (output: NodeOutput, paramPatch: [String: JSONValue?])
}

extension GraphNodeExecutor {
    public func run(node: GraphNode, inputs: [String: [PortInput]], context: RunContext) async throws -> NodeOutput {
        try await run(node: node, inputs: inputs, graph: ExecutorGraph(nodes: [:], edges: [], outputs: [:]), context: context).output
    }
}

/// 执行器与调度器的中文运行错误。`message` 与网页版对应报错文案逐字一致。
public struct RunnerError: Error, Equatable, CustomStringConvertible {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
}

/// 从任意错误取中文文案：RunnerError 与 AlphaTransportError 都有可读描述。
func runnerMessage(_ error: Error) -> String {
    if let error = error as? RunnerError { return error.message }
    if let error = error as? AlphaTransportError { return error.description }
    if let error = error as? AlphaError { return error.description }
    return error.localizedDescription
}
