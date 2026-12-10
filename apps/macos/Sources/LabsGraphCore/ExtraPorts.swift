import Foundation

/// 附加端口（负责人决定 2026-12-10）：会执行的节点末尾自动多一个「附加」输入，接上后再多一个，最多 5 个。
/// 附加端口只收文字和图片：文字并入节点自己的提示，图片并入参考图（由各执行器合并）。
/// 端口不写进节点目录，按当前连线即时算出；草稿里只存连线（targetHandle = extra1…extra5）。
public enum ExtraPorts {
    public static let limit = 5
    public static let prefix = "extra"
    /// 生成、编辑、品牌演示类可执行节点；输入节点、测试节点和本机取色的色板不加。
    public static let nodes: Set<String> = [
        "M1", "M2", "M2.finish", "image.separate", "image.fusion", "image.vectorize",
        "design.rationale", "design.presentation", "design.slideStyle", "design.slideStyleAuto",
    ]

    public static func supports(_ definitionID: String) -> Bool { nodes.contains(definitionID) }
    public static func name(_ index: Int) -> String { prefix + String(index) }

    /// extra1…extra5 → 1…5；其它端口名返回 nil。
    public static func index(_ name: String?) -> Int? {
        guard let name, name.hasPrefix(prefix), let index = Int(name.dropFirst(prefix.count)),
              (1...limit).contains(index) else { return nil }
        return index
    }

    /// 当前应显示的附加端口数：已接的最高序号 + 1（留一个空的），最多 5 个。
    public static func count(for nodeID: String, definitionID: String, edges: [GraphEdge]) -> Int {
        guard supports(definitionID) else { return 0 }
        let highest = edges.lazy.filter { $0.target == nodeID }.compactMap { index($0.targetHandle) }.max() ?? 0
        return min(limit, highest + 1)
    }

    public static func specs(count: Int) -> [PortSpec] {
        (0..<max(0, min(count, limit))).map { PortSpec(name: name($0 + 1), type: .extra, optional: true) }
    }
}

extension NodeRegistry {
    /// 某个节点按当前连线生效的定义：目录定义 + 附加端口。画布、连线规则与运行都用它。
    public func definition(for node: GraphNode, edges: [GraphEdge]) -> NodeDefinition? {
        guard var definition = definition(node.data.defId) else { return nil }
        let count = ExtraPorts.count(for: node.id, definitionID: node.data.defId, edges: edges)
        if count > 0 { definition.inputs += ExtraPorts.specs(count: count) }
        return definition
    }

    /// 读草稿时去掉指向已不存在端口的连线（如 2026-12-10 删除的 PPT 色板输入），返回去掉的条数。
    public func droppingDanglingEdges(_ document: inout GraphDocument) -> Int {
        let nodes = Dictionary(document.nodes.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let before = document.edges.count
        let edges = document.edges
        document.edges.removeAll { edge in
            guard let source = nodes[edge.source], let target = nodes[edge.target],
                  let from = definition(source.data.defId), let to = definition(for: target, edges: edges) else { return false }
            let outputOK = edge.sourceHandle == nil || from.outputs.contains { $0.name == edge.sourceHandle }
            let inputOK = edge.targetHandle == nil || to.inputs.contains { $0.name == edge.targetHandle }
            return !(outputOK && inputOK)
        }
        return before - document.edges.count
    }
}
