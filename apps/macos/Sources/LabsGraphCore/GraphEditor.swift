import Foundation
import CoreGraphics

public struct GraphClipboard: Equatable {
    public let nodes: [GraphNode]
    public let edges: [GraphEdge]

    fileprivate init(nodes: [GraphNode], edges: [GraphEdge]) { self.nodes = nodes; self.edges = edges }
}

/// 值类型编辑器。失败的命令（包括 batch 的任一子命令）不会提交或消耗历史。
public struct GraphEditor {
    public static let historyLimit = 100
    public private(set) var document: GraphDocument
    private let registry: NodeRegistry
    private let ids: GraphIDGenerator
    private var undoStack: [Content] = []
    private var redoStack: [Content] = []

    private struct Content: Equatable {
        var nodes: [GraphNode]
        var edges: [GraphEdge]

        init(_ document: GraphDocument) { nodes = document.nodes; edges = document.edges }
    }

    public init(document: GraphDocument = GraphDocument(), registry: NodeRegistry = NodeCatalog.standard,
                ids: GraphIDGenerator = .shared) {
        self.document = document; self.registry = registry; self.ids = ids
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    /// 视口单独写回草稿，不改变撤销栈，也不被撤销或重做回拨。
    public mutating func setViewport(_ viewport: Viewport?) { document.viewport = viewport }

    @discardableResult
    public mutating func apply(_ command: GraphCommand) throws -> Bool {
        var next = Content(document)
        try execute(command, in: &next)
        return commit(next)
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        redoStack.append(Content(document))
        restore(previous)
        return true
    }

    @discardableResult
    public mutating func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        recordUndo(Content(document))
        restore(next)
        return true
    }

    public func copy(_ nodeIDs: Set<String>) -> GraphClipboard {
        let nodes = document.nodes.filter { nodeIDs.contains($0.id) }
        let actual = Set(nodes.map(\.id))
        return GraphClipboard(nodes: nodes, edges: document.edges.filter { actual.contains($0.source) && actual.contains($0.target) })
    }

    /// 复制已有子图，不重新校验草稿里的旧连线；仅连接选区内部的新 ID。
    @discardableResult
    public mutating func paste(_ clipboard: GraphClipboard, offset: CGPoint = CGPoint(x: 32, y: 32)) -> [String] {
        var next = Content(document)
        var used = Set(next.nodes.map(\.id) + next.edges.map(\.id))
        func fresh(_ prefix: String) -> String {
            while true {
                let candidate = ids.nextId(prefix)
                if used.insert(candidate).inserted { return candidate }
            }
        }
        var remap: [String: String] = [:]
        var added: [String] = []
        for var node in clipboard.nodes {
            guard remap[node.id] == nil else { continue }
            let id = fresh(NodeCatalog.idPrefix(for: node.data.defId))
            remap[node.id] = id
            node.id = id
            node.position.x += offset.x
            node.position.y += offset.y
            added.append(id)
            next.nodes.append(node)
        }
        for var edge in clipboard.edges {
            guard let from = remap[edge.source], let to = remap[edge.target] else { continue }
            edge.id = fresh("e"); edge.source = from; edge.target = to
            next.edges.append(edge)
        }
        commit(next)
        return added
    }

    private mutating func restore(_ content: Content) {
        document.nodes = content.nodes; document.edges = content.edges
    }

    private mutating func recordUndo(_ content: Content) {
        if undoStack.count == Self.historyLimit { undoStack.removeFirst() }
        undoStack.append(content)
    }

    @discardableResult
    private mutating func commit(_ next: Content) -> Bool {
        let before = Content(document)
        guard before != next else { return false }
        recordUndo(before)
        redoStack.removeAll()
        restore(next)
        return true
    }

    private func execute(_ command: GraphCommand, in content: inout Content) throws {
        switch command {
        case .addNodes(let nodes):
            var used = Set(content.nodes.map(\.id))
            for node in nodes where !used.insert(node.id).inserted { throw GraphRuleError("节点 ID 重复。") }
            content.nodes.append(contentsOf: nodes)
        case .removeNodes(let ids):
            content.nodes.removeAll { ids.contains($0.id) }
            content.edges.removeAll { ids.contains($0.source) || ids.contains($0.target) }
        case .moveNodes(let positions):
            for i in content.nodes.indices {
                if let position = positions[content.nodes[i].id] { content.nodes[i].position = position }
            }
        case .resizeNode(let id, let size):
            if let i = content.nodes.firstIndex(where: { $0.id == id }) {
                content.nodes[i].width = size.width
                content.nodes[i].height = size.height
            }
        case .connect(let edge):
            try validate(edge, in: content)
            content.edges.append(edge)
        case .disconnect(let ids):
            content.edges.removeAll { ids.contains($0.id) }
        case .setParams(let id, let params):
            // 整体替换，支持删除参数；只更新某个键时调用方可先合并。
            if let i = content.nodes.firstIndex(where: { $0.id == id }) { content.nodes[i].data.params = params }
        case .setBypass(let ids, let bypass):
            for i in content.nodes.indices where ids.contains(content.nodes[i].id) { content.nodes[i].data.bypass = bypass }
        case .batch(let commands):
            for nested in commands { try execute(nested, in: &content) }
        }
    }

    private func validate(_ edge: GraphEdge, in content: Content) throws {
        guard let source = content.nodes.first(where: { $0.id == edge.source }),
              let target = content.nodes.first(where: { $0.id == edge.target }) else { throw GraphRuleError("连线节点不存在。") }
        let inputs = registry.definition(for: target, edges: content.edges + [edge])?.inputs ?? []
        guard registry.definition(source.data.defId)?.outputs.contains(where: { $0.name == edge.sourceHandle }) == true,
              let input = inputs.first(where: { $0.name == edge.targetHandle }) else {
            throw GraphRuleError("连线端口不存在。")
        }
        // 类型不匹配是草稿中的可修复状态；运行与发布各自负责拦截。
        let incoming = content.edges.filter { $0.target == edge.target && ($0.targetHandle ?? inputs.first?.name) == input.name }
        let defaultOutput = registry.definition(source.data.defId)?.outputs.first?.name
        guard !content.edges.contains(where: { $0.id == edge.id }),
              !incoming.contains(where: { $0.source == edge.source && ($0.sourceHandle ?? defaultOutput) == edge.sourceHandle }) else {
            throw GraphRuleError("连线重复。")
        }
        guard !GraphRules.wouldCycle(edges: content.edges, from: edge.source, to: edge.target) else { throw GraphRuleError("连线会形成环。") }
        guard input.multi || incoming.isEmpty else { throw GraphRuleError("输入端口已有连线。") }
    }
}
