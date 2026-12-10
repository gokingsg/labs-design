import Foundation

/// 执行用连线，不写回草稿。source 为空表示上游无数据但仍有连线，不能回退到本地上传。
public struct ExecutionEdge: Equatable, Identifiable {
    public let id: String
    public let source: String?
    public let sourceHandle: String?
    public let target: String
    public let targetHandle: String?
    public let extra: [String: JSONValue]

    fileprivate init(_ edge: GraphEdge, id: String? = nil, source: String?, sourceHandle: String?) {
        self.id = id ?? edge.id; self.source = source; self.sourceHandle = sourceHandle
        target = edge.target; targetHandle = edge.targetHandle; extra = edge.extra
    }

    fileprivate init(_ edge: GraphEdge) { self.init(edge, source: edge.source, sourceHandle: edge.sourceHandle) }
}

public struct GraphRuleError: Error, Equatable, LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public enum GraphRules {
    /// 从拟连目标搜索是否能回到源节点；自连也属于环。
    public static func wouldCycle(edges: [GraphEdge], from: String, to: String) -> Bool {
        var adjacency: [String: [String]] = [:]
        for edge in edges { adjacency[edge.source, default: []].append(edge.target) }
        var seen: Set<String> = []
        var stack = [to]
        while let current = stack.popLast() {
            if current == from { return true }
            if seen.insert(current).inserted { stack.append(contentsOf: adjacency[current, default: []]) }
        }
        return false
    }

    public static func topoSort(nodes: [GraphNode], edges: [GraphEdge]) throws -> [String] {
        try topoSort(ids: nodes.map(\.id), edges: edges.map { ($0.source, $0.target) })
    }

    public static func topoSort(nodes: [GraphNode], executionEdges: [ExecutionEdge]) throws -> [String] {
        try topoSort(ids: nodes.map(\.id), edges: executionEdges.compactMap { edge in edge.source.map { ($0, edge.target) } })
    }

    private static func topoSort(ids: [String], edges: [(String, String)]) throws -> [String] {
        var indegree = Dictionary(ids.map { ($0, 0) }, uniquingKeysWith: { first, _ in first })
        var adjacency: [String: [String]] = [:]
        for (from, to) in edges where indegree[from] != nil && indegree[to] != nil {
            adjacency[from, default: []].append(to)
            indegree[to, default: 0] += 1
        }
        // 初始队列按节点顺序；其后按原始出边顺序入队，保持 FIFO。
        var queue = ids.filter { indegree[$0] == 0 }
        var cursor = 0
        while cursor < queue.count {
            let id = queue[cursor]
            cursor += 1
            for next in adjacency[id, default: []] {
                indegree[next, default: 0] -= 1
                if indegree[next] == 0 { queue.append(next) }
            }
        }
        guard queue.count == ids.count else { throw GraphRuleError("图中存在环,无法执行。请检查连线。") }
        return queue
    }

    /// 生成执行副本。调度器应保留阻断连线，避免将无可用数据当作未接线。
    public static func executionGraph(_ document: GraphDocument, registry: NodeRegistry = NodeCatalog.standard,
                                      unavailableNodeIDs: Set<String> = [], keepBlocked: Bool = false)
        -> (nodes: [GraphNode], edges: [ExecutionEdge]) {
        let nodes = document.nodes.filter { !$0.data.bypass && !unavailableNodeIDs.contains($0.id) }
        let edges = executionEdges(nodes: document.nodes, edges: document.edges, registry: registry,
                                   unavailableNodeIDs: unavailableNodeIDs)
        return (nodes, keepBlocked ? edges : edges.filter { $0.source != nil })
    }

    /// unavailableNodeIDs 由调用方按当前项目提供，与旁路标记一样不会改动文档。
    public static func executionEdges(nodes: [GraphNode], edges: [GraphEdge],
                                      registry: NodeRegistry = NodeCatalog.standard,
                                      unavailableNodeIDs: Set<String> = []) -> [ExecutionEdge] {
        let bypassed = Set(nodes.lazy.filter { $0.data.bypass }.map(\.id))
        guard !bypassed.isEmpty || !unavailableNodeIDs.isEmpty else { return edges.map(ExecutionEdge.init) }
        let byID = Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let byTarget = Dictionary(grouping: edges, by: \.target)
        func definition(_ id: String) -> NodeDefinition? { byID[id].flatMap { registry.definition(for: $0, edges: edges) } }
        func sources(_ id: String, _ handle: String?, seen: Set<String>) -> [(String, String?)] {
            if unavailableNodeIDs.contains(id) { return [] }
            if !bypassed.contains(id) { return [(id, handle)] }
            guard !seen.contains(id), let def = definition(id),
                  let output = def.outputs.first(where: { $0.name == handle }) else { return [] }
            let incoming = byTarget[id] ?? []
            let candidates = def.inputs.filter { port in
                registry.compatible(port.type, output.type) && incoming.contains { $0.targetHandle == port.name }
            }
            guard let input = candidates.first(where: { $0.name == handle })
                    ?? candidates.first(where: { $0.type == output.type }) ?? candidates.first else { return [] }
            let next = seen.union([id])
            return incoming.filter { $0.targetHandle == input.name }.flatMap { sources($0.source, $0.sourceHandle, seen: next) }
        }
        return edges.flatMap { edge -> [ExecutionEdge] in
            guard !bypassed.contains(edge.target), !unavailableNodeIDs.contains(edge.target) else { return [] }
            let blocked = ExecutionEdge(edge, source: nil, sourceHandle: nil)
            if unavailableNodeIDs.contains(edge.source) { return [blocked] }
            if !bypassed.contains(edge.source) { return [ExecutionEdge(edge)] }
            guard let input = definition(edge.target)?.inputs.first(where: { $0.name == edge.targetHandle }) else { return [blocked] }
            let resolved = sources(edge.source, edge.sourceHandle, seen: []).filter { id, handle in
                guard let output = definition(id)?.outputs.first(where: { $0.name == handle }) else { return false }
                return registry.compatible(output.type, input.type)
            }
            if resolved.isEmpty { return [blocked] }
            return (input.multi ? resolved[...] : resolved.prefix(1)).enumerated().map { i, source in
                ExecutionEdge(edge, id: i == 0 ? edge.id : "\(edge.id):bypass:\(i)", source: source.0, sourceHandle: source.1)
            }
        }
    }
}
