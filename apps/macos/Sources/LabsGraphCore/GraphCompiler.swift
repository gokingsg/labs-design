/// 网页版 compileGraph 的发布产物，不包含画布布局、运行态或旁路标记。
public struct CompiledGraph: Codable, Equatable {
    public struct Node: Codable, Equatable {
        public let id: String
        public let defId: String
        public let params: [String: JSONValue]
    }

    public struct Edge: Codable, Equatable {
        public let from: String
        public let fromPort: String
        public let to: String
        public let toPort: String
    }

    public struct Field: Codable, Equatable {
        public let key: String
        public let label: String
        public let type: PortType
        public let required: Bool
        public let defaultValue: JSONValue?

        enum CodingKeys: String, CodingKey { case key, label, type, required; case defaultValue = "default" }
    }

    public struct Output: Codable, Equatable {
        public let type: String
        public let reviewRequired: Bool
    }

    public let nodes: [Node]
    public let edges: [Edge]
    public let order: [String]
    public let fields: [Field]
    public let output: Output
}

public enum GraphCompiler {
    private struct Ports {
        let inputs: [PortSpec]
        let outputs: [String: PortType]

        init(_ inputs: [(String, PortType)], _ outputs: [String: PortType]) {
            self.inputs = inputs.map { PortSpec(name: $0.0, type: $0.1) }
            self.outputs = outputs
        }
    }

    // 发布能力以 server/workflows.js 为准，不等于注册表的实时执行能力。
    // 输入声明顺序同时决定表单字段顺序。
    private static let ports: [String: Ports] = [
        "image.vectorize": .init([("image", .image)], ["image": .image]),
        "image.separate": .init([("image", .image)], ["foreground": .image, "background": .image]),
        "image.fusion": .init([("background", .image), ("foreground", .image)], ["image": .image]),
        "prompt.creative": .init([("brief", .text), ("refs", .image)], ["prompt": .text]),
        "M2.finish": .init([("image", .image), ("style", .config)], ["image": .image]),
        "io.brief": .init([], ["text": .text]),
        "io.image": .init([("image", .image)], ["image": .image]),
        "io.style": .init([("brief", .text)], ["style": .config]),
        "io.character": .init([("brief", .text)], ["image": .image]),
        "io.output": .init([("result", .any)], [:]),
        "M1": .init([("brief", .text), ("refs", .image), ("style", .config)], ["candidates": .image]),
        "M2": .init([("image", .image), ("instruction", .text), ("style", .config)], ["image": .image]),
    ]
    private static let resultModules: Set<String> = ["M1", "M2", "M2.finish", "image.fusion", "image.separate", "image.vectorize"]
    private static let inputLabels = ["brief": "活动需求", "refs": "参考图片", "image": "需要修改的图片", "instruction": "修改说明"]

    public static func compileGraph(_ graph: GraphDocument) throws -> CompiledGraph {
        guard (1...30).contains(graph.nodes.count) else { throw GraphRuleError("工作流需要 1–30 个节点及连线。") }
        var byID: [String: CompiledGraph.Node] = [:]
        var nodes: [CompiledGraph.Node] = []
        for graphNode in graph.nodes {
            let id = graphNode.id
            let defId = graphNode.data.defId
            var params = graphNode.data.params
            if defId == "M2.finish" { params["instruction"] = NodeCatalog.standard.definition(defId)?.defaultParams["instruction"] }
            guard !id.isEmpty, id.utf8.allSatisfy(isIDByte), byID[id] == nil else { throw GraphRuleError("节点 ID 无效或重复。") }
            if defId == "prompt.creative", let mode = params["designMode"], mode != "general", mode != "logo" {
                throw GraphRuleError("创意设计模式无效，请选择 general 或 logo。")
            }
            guard ports[defId] != nil else {
                throw GraphRuleError("\(defId) 尚未接通真实执行，不能发布。当前支持 M1、M2、PNG 转 SVG、前景背景分离、前景背景融合、终稿细节强化与输入 / 输出节点。")
            }
            let node = CompiledGraph.Node(id: id, defId: defId, params: params)
            nodes.append(node)
            byID[id] = node
        }
        guard nodes.contains(where: { resultModules.contains($0.defId) }) else { throw GraphRuleError("请包含生成、精修或前景背景融合模块。") }

        var edges: [CompiledGraph.Edge] = []
        var occupied: [String: Set<String>] = [:]
        for edge in graph.edges {
            if ExtraPorts.index(edge.targetHandle) != nil {
                throw GraphRuleError("发布版暂不支持附加端口，请先断开接到「附加」端口的连线。")
            }
            guard let from = byID[edge.source], let to = byID[edge.target], let fromPort = edge.sourceHandle, let toPort = edge.targetHandle,
                  let output = ports[from.defId]?.outputs[fromPort],
                  let input = ports[to.defId]?.inputs.first(where: { $0.name == toPort }),
                  input.type == .any || output == input.type else { throw GraphRuleError("连线端口不存在或类型不匹配。") }
            guard occupied[to.id, default: []].insert(toPort).inserted else { throw GraphRuleError("发布版每个输入端口只支持一条连线。") }
            edges.append(.init(from: from.id, fromPort: fromPort, to: to.id, toPort: toPort))
        }
        let incoming = Dictionary(grouping: edges, by: \.to)
        let outgoing = Dictionary(grouping: edges, by: \.from)
        var order: [String] = []
        var ordered: Set<String> = []
        // 发布编译每步从节点数组首项重新扫描，和执行用 FIFO 不同。
        while order.count < nodes.count {
            guard let next = nodes.first(where: { node in
                !ordered.contains(node.id) && (incoming[node.id] ?? []).allSatisfy { ordered.contains($0.from) }
            }) else { throw GraphRuleError("工作流存在循环连线。") }
            order.append(next.id)
            ordered.insert(next.id)
        }
        let terminals = nodes.filter { outgoing[$0.id] == nil }
        guard terminals.count == 1, let terminal = terminals.first,
              terminal.defId == "io.output" || resultModules.contains(terminal.defId) else {
            throw GraphRuleError("发布版需要一个最终结果；请连接或移除未使用的节点。")
        }
        if terminal.defId == "io.output" {
            guard let edge = incoming[terminal.id]?.first, let source = byID[edge.from],
                  ports[source.defId]?.outputs[edge.fromPort] == .image else { throw GraphRuleError("最终输出必须连接图像结果。") }
        }

        func hasCharacterSource(_ id: String) -> Bool {
            if byID[id]?.defId == "io.character" { return true }
            guard byID[id]?.defId == "io.image" else { return false }
            // 已确认无环，发布版每个输入只允许一条线。
            return (incoming[id] ?? []).contains { $0.toPort == "image" && hasCharacterSource($0.from) }
        }
        var fields: [CompiledGraph.Field] = []
        func add(_ key: String, _ label: String, _ type: PortType, _ required: Bool = true, _ value: JSONValue? = nil) {
            fields.append(.init(key: key, label: label, type: type, required: required, defaultValue: value))
        }
        for node in nodes {
            let id = node.id, def = node.defId, params = node.params
            let wired = occupied[id] ?? []
            if def == "io.brief" {
                let edits = (outgoing[id] ?? []).contains { $0.toPort == "instruction" }
                add(id, edits ? "修改说明" : "活动需求", .text, true, truthy(params["value"]) ?? "")
            }
            if def == "io.image", !wired.contains("image") { add(id, "参考图片", .image) }
            if def == "image.separate" {
                add("\(id).subjects", "前景元素", .text, false,
                    truthy(params["subjects"]) ?? NodeCatalog.standard.definition(def)?.defaultParams["subjects"])
            }
            if def == "image.fusion" { add("\(id).instruction", "融合要求", .text, false, truthy(params["instruction"]) ?? "") }
            for port in ports[def]!.inputs where !wired.contains(port.name) && port.name != "style" && def != "io.image" {
                let name = port.name
                let key = "\(id).\(name)"
                switch def {
                case "prompt.creative":
                    if name == "brief" { add(key, "创意原始需求", .text, true, truthy(params["brief"]) ?? "") }
                    else { add(key, "创意参考图片", .image, false) }
                case "io.style", "io.character":
                    if truthy(params["brief"]) == nil { add(key, def == "io.style" ? "风格场景描述" : "人物场景描述", .text, false, "") }
                case "io.output": throw GraphRuleError("结果输出节点必须连接上游。")
                case "image.vectorize": add(key, "PNG 原图", port.type, true, truthy(params["image"]))
                case "image.separate": add(key, "原图", port.type, true, truthy(params["image"]))
                case "image.fusion": add(key, name == "background" ? "背景图" : "前景图", port.type, true, truthy(params[name]))
                default:
                    let characterCreative = def == "M2" && params["referenceBehavior"] != "refine" &&
                        (wired.contains("style") || (incoming[id] ?? []).contains { $0.toPort == "image" && hasCharacterSource($0.from) })
                    let required = name != "refs" && !(characterCreative && (name == "image" || name == "instruction"))
                    let value: JSONValue? = name == "instruction" ? (truthy(params[name]) ?? "") : .none
                    add(key, inputLabels[name]!, port.type, required, value)
                }
            }
        }
        return CompiledGraph(nodes: nodes, edges: edges, order: order, fields: fields,
                             output: .init(type: "image_candidates", reviewRequired: true))
    }

    private static func isIDByte(_ byte: UInt8) -> Bool {
        (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte) || byte == 95 || byte == 45
    }

    /// JS `value || fallback` 保留真值原样（包括空数组、空对象）。
    private static func truthy(_ value: JSONValue?) -> JSONValue? {
        switch value {
        case nil, .null, .bool(false), .number(0), .string(""): return nil
        default: return value
        }
    }
}
