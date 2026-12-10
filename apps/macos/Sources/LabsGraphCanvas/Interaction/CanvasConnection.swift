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
        case duplicate = "连线重复。"
        case cycle = "连线会形成环。"
        case occupied = "没有空闲的输入端口。"
    }

    private struct Address: Hashable {
        let node: String
        let name: String?
    }

    let origin: GraphCanvasPort
    private let definitions: [String: NodeDefinition]
    private let nodeIDs: Set<String>
    private let incoming: [Address: [GraphEdge]]
    private let cyclic: Set<String>
    private let unavailable: Set<String>

    init(origin: GraphCanvasPort, document: GraphDocument, registry: NodeRegistry, isAvailable: (GraphNode) -> Bool) {
        self.origin = origin
        nodeIDs = Set(document.nodes.map(\.id))
        var definitions: [String: NodeDefinition] = [:], unavailable: Set<String> = []
        for node in document.nodes {
            definitions[node.id] = registry.definition(for: node, edges: document.edges)
            if definitions[node.id]?.executor == .unavailable || !isAvailable(node) { unavailable.insert(node.id) }
        }
        self.definitions = definitions
        self.unavailable = unavailable
        var incoming: [Address: [GraphEdge]] = [:]
        var links: [String: [String]] = [:]
        for edge in document.edges {
            let target = edge.targetHandle ?? definitions[edge.target]?.inputs.first?.name
            incoming[Address(node: edge.target, name: target), default: []].append(edge)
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
        let outputs = definitions[from.nodeID]?.outputs ?? []
        guard outputs.contains(where: { $0.name == from.name }),
              definitions[to.nodeID]?.inputs.contains(where: { $0.name == to.name }) == true else { return .port }
        let edges = incoming[Address(node: to.nodeID, name: to.name), default: []]
        if edges.contains(where: { $0.source == from.nodeID && ($0.sourceHandle ?? outputs.first?.name) == from.name }) { return .duplicate }
        // 清除目标入线不会改变「目标到源」的可达性。
        if cyclic.contains(port.nodeID) { return .cycle }
        return nil
    }

    /// 节点松手不覆盖已有的单入线；显式端口松手仍沿用替换语义。
    func firstFreePort(on node: CanvasNodeLayout) -> Result<GraphCanvasPort, Rejection> {
        var reason: Rejection = .port
        let candidates = node.ports.lazy.map(\.id).filter { $0.direction != origin.direction }
        if candidates.isEmpty, !node.ports.isEmpty { reason = .direction }
        for port in candidates {
            if let rejected = rejection(for: port) {
                if reason != .occupied { reason = rejected }
                continue
            }
            if port.direction == .input,
               definitions[port.nodeID]?.inputs.first(where: { $0.name == port.name })?.multi == false,
               incoming[Address(node: port.nodeID, name: port.name)]?.isEmpty == false {
                reason = .occupied
                continue
            }
            return .success(port)
        }
        return .failure(reason)
    }

    func command(for edge: GraphEdge) -> GraphCommand {
        guard definitions[edge.target]?.inputs.first(where: { $0.name == edge.targetHandle })?.multi == false else {
            return .connect(edge)
        }
        let old = Set(incoming[Address(node: edge.target, name: edge.targetHandle), default: []].map(\.id))
        return old.isEmpty ? .connect(edge) : .batch([.disconnect(old), .connect(edge)])
    }
}

struct CanvasWireDrag {
    let connection: CanvasConnection
    let start: CGPoint
    var end: CGPoint
    var snappedPort: GraphCanvasPort?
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
