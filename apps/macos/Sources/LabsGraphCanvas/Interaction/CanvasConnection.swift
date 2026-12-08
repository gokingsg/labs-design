import AppKit
import LabsGraphCore

/// 按固定端口建立一次索引，不在每次移动时对所有候选分别遍历图。
struct CanvasConnection {
    enum Rejection: String, Error {
        // 与 GraphEditor 的原因保持一致；方向和项目可用性是画布独有的门禁。
        case node = "连线节点不存在。"
        case port = "连线端口不存在。"
        case unavailable = "连线节点未接入。"
        case direction = "请连接一个输出端口和一个输入端口。"
        case type = "连线端口类型不匹配。"
        case duplicate = "连线重复。"
        case cycle = "连线会形成环。"
        case occupied = "输入端口已有连线。"
    }

    private struct Address: Hashable {
        let node: String
        let name: String?
    }

    let origin: GraphCanvasPort
    private let definitions: [String: NodeDefinition]
    private let nodeIDs: Set<String>
    private let incoming: [Address: Set<Address>]
    private let cyclic: Set<String>
    private let unavailable: Set<String>
    private let registry: NodeRegistry

    init(origin: GraphCanvasPort, document: GraphDocument, registry: NodeRegistry, isAvailable: (GraphNode) -> Bool) {
        self.origin = origin
        self.registry = registry
        nodeIDs = Set(document.nodes.map(\.id))
        var definitions: [String: NodeDefinition] = [:], unavailable: Set<String> = []
        for node in document.nodes {
            definitions[node.id] = registry.definition(node.data.defId)
            if definitions[node.id]?.executor == .unavailable || !isAvailable(node) { unavailable.insert(node.id) }
        }
        self.definitions = definitions
        self.unavailable = unavailable
        var incoming: [Address: Set<Address>] = [:]
        var links: [String: [String]] = [:]
        for edge in document.edges {
            incoming[Address(node: edge.target, name: edge.targetHandle), default: []]
                .insert(Address(node: edge.source, name: edge.sourceHandle))
            if origin.direction == .output { links[edge.target, default: []].append(edge.source) }
            else { links[edge.source, default: []].append(edge.target) }
        }
        self.incoming = incoming
        var seen: Set<String> = [], pending = [origin.nodeID]
        while let id = pending.popLast() {
            if seen.insert(id).inserted { pending.append(contentsOf: links[id, default: []]) }
        }
        cyclic = seen
    }

    func endpoints(with port: GraphCanvasPort) -> (output: GraphCanvasPort, input: GraphCanvasPort) {
        origin.direction == .output ? (origin, port) : (port, origin)
    }

    func rejection(for port: GraphCanvasPort) -> Rejection? {
        let (from, to) = endpoints(with: port)
        guard from.direction == .output, to.direction == .input else { return .direction }
        guard nodeIDs.contains(from.nodeID), nodeIDs.contains(to.nodeID) else { return .node }
        guard from.nodeID != to.nodeID else { return .cycle }
        guard !unavailable.contains(from.nodeID), !unavailable.contains(to.nodeID) else { return .unavailable }
        guard let output = definitions[from.nodeID]?.outputs.first(where: { $0.name == from.name }),
              let input = definitions[to.nodeID]?.inputs.first(where: { $0.name == to.name }) else { return .port }
        guard registry.compatible(output.type, input.type) else { return .type }
        let edges = incoming[Address(node: to.nodeID, name: to.name), default: []]
        if edges.contains(Address(node: from.nodeID, name: from.name)) { return .duplicate }
        if cyclic.contains(port.nodeID) { return .cycle }
        if !input.multi && !edges.isEmpty { return .occupied }
        return nil
    }
}

struct CanvasWireDrag {
    let connection: CanvasConnection
    let start: CGPoint
    var end: CGPoint
    /// 每个节点的可连端口只在开始拖线时求一次。
    let eligible: [String: Set<String>]

    func highlights(_ port: GraphCanvasPort) -> Bool {
        port.direction != connection.origin.direction && eligible[port.nodeID]?.contains(port.name) == true
    }

    var path: CGPath {
        let forward = connection.origin.direction == .output
        return CanvasEdgeLayout(id: "", start: forward ? start : end, end: forward ? end : start).path
    }
}
