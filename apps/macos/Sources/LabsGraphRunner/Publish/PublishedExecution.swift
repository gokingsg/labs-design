import Foundation
import LabsGraphCore

/// Published jobs use the saved order and port contract, not the canvas scheduler (which
/// can parallelize, reuse canvas caches and push tentative outputs into downstream nodes).
/// This adapter supplies the existing executors with isolated, already-resolved inputs.
struct PublishedExecution {
    let definition: CompiledGraph
    let inputs: [String: JSONValue]
    let context: RunContext
    let executors: [String: NodeExecutor]
    let workflowID: String
    private(set) var outputs: [String: NodeOutput] = [:]
    private(set) var result: JSONValue?
    private var originalBriefs: [String: JSONValue] = [:]

    init(definition: CompiledGraph, inputs: [String: JSONValue], context: RunContext,
         executors: [String: NodeExecutor], workflowID: String) {
        self.definition = definition; self.inputs = inputs; self.context = context
        self.executors = executors; self.workflowID = workflowID
    }

    private static let resultModules = Set(["M1", "M2", "M2.finish", "image.fusion", "image.separate", "image.vectorize"])
    private static let missing: [String: String] = [
        "generate": "主视觉生成", "refine": "主视觉精修", "vectorize": "PNG 转 SVG", "separation": "前景背景分离",
        "fusion": "图像融合", "creative": "创意", "illustration": "人物参考", "style": "风格",
    ]

    mutating func step(_ id: String, history: inout [String: JSONValue]) async throws {
        guard let spec = definition.nodes.first(where: { $0.id == id }), outputs[id] == nil else {
            throw RunnerError("发布定义的节点顺序无效。")
        }
        try context.cancellation.throwIfCancelled()
        let incoming = definition.edges.filter { $0.to == id }
        var ports: [String: [PortInput]] = [:]
        for edge in incoming {
            guard let up = outputs[edge.from] else { throw RunnerError("发布定义的节点顺序无效。") }
            if let value = RunnerInputs.portValue(up, sourceHandle: edge.fromPort) {
                ports[edge.toPort] = [PortInput(value: value, sourceNode: edge.from, sourcePort: edge.fromPort, mock: up.mock)]
            }
        }
        let prefix = id + "."
        for (key, value) in inputs where key.hasPrefix(prefix) {
            let port = String(key.dropFirst(prefix.count))
            if !incoming.contains(where: { $0.toPort == port }) {
                ports[port] = [PortInput(value: value, sourceNode: id, sourcePort: nil, mock: false)]
            }
        }
        func value(_ port: String) -> JSONValue? { ports[port]?.first?.value }
        func text(_ port: String) -> String { value(port)?.stringValue ?? "" }
        func fn(_ role: String) throws -> NodeExecutor {
            guard let executor = executors[role] else { throw RunnerError("\(Self.missing[role] ?? role)服务尚未接通。") }
            return executor
        }
        func brief(_ parts: [String?]) -> String {
            parts.compactMap { $0 }.filter { !JSStringify.trim($0).isEmpty }.joined(separator: "\n\n")
        }
        var node = GraphNode(id: id, position: .zero, data: NodeData(defId: spec.defId, params: spec.params))
        var output: NodeOutput
        let local = LocalNodeExecutor()
        switch spec.defId {
        case "io.brief":
            node.data.params["value"] = inputs[id]
            output = try await local.run(node: node, inputs: ports, context: context)
        case "io.image":
            node.data.params = ["value": inputs[id] ?? .null]
            output = try await local.run(node: node, inputs: ports, context: context)
        case "io.output":
            output = try await local.run(node: node, inputs: ports, context: context)
            if output.result?["candidates"]?.arrayValue != nil { result = output.result }
        case "io.style":
            // workflows.js prepares style only at its consumer, where the reference budget is known.
            node.data.params["brief"] = .string(brief([value("brief")?.stringValue, spec.params["brief"]?.stringValue]))
            output = NodeOutput(status: .done, mock: false, result: .object(node.data.params), resultType: .config)
        case "io.character":
            let executor = try fn("illustration")
            let scene = brief([value("brief")?.stringValue, spec.params["brief"]?.stringValue])
            node.data.params["brief"] = .string(scene)
            node.data.params["referenceResult"] = nil
            output = try await executor.run(node: node, inputs: ports, context: context)
            if let assets = output.result?["illustrationAssets"]?.arrayValue {
                var payload = output.result?.objectValue ?? [:]
                payload["illustrationIds"] = .array(assets.compactMap { $0["id"] })
                output.result = .object(payload)
            }
        case "prompt.creative":
            let executor = try fn("creative")
            let original = text("brief")
            if executor is CreativeExecutor {
                let mode = try CreativeContract.normalizeDesignMode(spec.params["designMode"]?.stringValue)
                let key = "\(CreativeContract.contract(mode)):\(context.projectId):\(workflowID):\(id)"
                var refs = CreativeExecutor.References()
                refs.images = spec.params["images"]?.arrayValue?.compactMap(\.stringValue) ?? []
                if let ref = try imageInput(ports["refs"]?.first) {
                    if let image = ref.stringValue { refs.images.append(image) }
                    else if let ids = ref["illustrationIds"]?.arrayValue { refs.sources += ids.map { ["assetId": $0] } }
                    else { refs.sources.append(Self.safeReference(ref)) }
                }
                let identity = JSStringify.object([("images", .array(refs.images.map(JSONValue.string))), ("sources", .array(refs.sources))])
                refs.key = identity
                let entries = (history[key]?.arrayValue ?? []).filter { $0["brief"] == .string(original) && $0["references"] == .string(identity) }.suffix(10)
                node.data.params["creativeHistory"] = .array(entries.map { item in
                    var fields = item.objectValue ?? [:]
                    fields["contract"] = .string(CreativeContract.contract(mode)); fields["designMode"] = .string(mode)
                    fields["projectId"] = .string(context.projectId)
                    return .object(fields)
                })
                let response = try await CreativeExecutor.explore(brief: original, params: node.data.params, references: refs, context: context)
                history[key] = .array(Array((Array(entries) + [["brief": .string(original), "references": .string(identity),
                                                               "memory": response["concept_memory"] ?? .null]]).suffix(10)))
                output = NodeOutput(status: .done, notes: response["creative_directive"]?.stringValue,
                                    mock: response["mock"] == true, result: response["m1_prompt"], resultType: .text)
            } else {
                output = try await executor.run(node: node, inputs: ports, context: context)
            }
            originalBriefs[id] = .string(original)
        default:
            guard Self.resultModules.contains(spec.defId), case .alpha(let role) = NodeCatalog.standard.definition(spec.defId)?.executor else {
                throw RunnerError("\(spec.defId) 尚未接通真实执行，不能发布。")
            }
            let executor = try fn(role)
            var graph = ExecutorProjection(target: id)
            if spec.defId == "M1" {
                let prompt = text("brief")
                if let source = ports["brief"]?.first?.sourceNode, let original = originalBriefs[source]?.stringValue {
                    graph.creativeBrief(prompt: prompt, original: original, project: context.projectId)
                } else { graph.attach("brief", defId: "io.brief", params: ["value": .string(prompt)], source: "text") }
            }
            if let instruction = value("instruction") { node.data.params["instruction"] = instruction }
            else if spec.defId != "M2.finish" { node.data.params["instruction"] = nil }
            if spec.defId == "image.separate" {
                node.data.params["subjects"] = value("subjects") ?? NodeCatalog.standard.definition(spec.defId)?.defaultParams["subjects"]
            }
            let imagePorts = ["M1": ["refs"], "M2": ["image"], "M2.finish": ["image"], "image.fusion": ["background", "foreground"],
                              "image.separate": ["image"], "image.vectorize": ["image"]][spec.defId] ?? []
            var referenceCount = 0
            var referenceBrief: String?
            for port in imagePorts {
                guard let reference = try imageInput(ports[port]?.first) else { continue }
                if let ids = reference["illustrationIds"]?.arrayValue {
                    let creative = spec.defId == "M2" && (spec.params["referenceBehavior"] != "refine")
                    referenceCount += ids.count
                    referenceBrief = reference["referenceContext"]?["brief"]?.stringValue
                    if spec.defId == "M1" || creative {
                        graph.characters(port, value: reference, project: context.projectId)
                    } else {
                        if ids.count > 1 { throw RunnerError("保留原图精修只能使用一张底图；多人请使用参考人物创作。") }
                        if let first = ids.first { try await graph.image(port, value: ["assetId": first], context: context) }
                    }
                } else {
                    referenceCount += 1
                    try await graph.image(port, value: Self.safeReference(reference), context: context)
                }
            }
            var styleMock = false
            if let style = value("style")?.objectValue {
                _ = try fn("style")
                let prompt = spec.defId == "M1" ? text("brief") : brief([referenceBrief, node.data.params["instruction"]?.stringValue])
                let merged = Self.styleScene([style["brief"]?.stringValue, prompt])
                let selected = try await StyleExecutor.select(params: style, scene: merged, budget: max(0, 6 - referenceCount), context: context)
                styleMock = selected["mock"] == true
                graph.attach("style", defId: "io.style", params: ["brief": .string(merged)], source: "style",
                             output: NodeOutput(status: .done, mock: styleMock, result: selected, resultType: .config))
            }
            if let graphExecutor = executor as? GraphNodeExecutor {
                output = try await graphExecutor.run(node: node, inputs: ports, graph: graph.graph(including: node), context: context).output
            } else {
                output = try await executor.run(node: node, inputs: ports, context: context)
            }
            output.mock = output.mock || styleMock || context.alpha.producesMockResults
            result = output.result
        }
        if ![.done, .review].contains(output.status) { throw RunnerError(output.notes ?? "节点执行失败。") }
        output.mock = output.mock || ports.values.flatMap { $0 }.contains(where: \.mock)
        outputs[id] = output
    }

    /// workflows.js:128–137. Candidate selection belongs to the node at the incoming
    /// edge, not the new job's inputs. A bad configured index is an error, not a fallback.
    private func imageInput(_ input: PortInput?) throws -> JSONValue? {
        guard let input else { return nil }
        guard let candidates = input.value["candidates"]?.arrayValue else { return input.value }
        let owner = definition.nodes.first { $0.id == input.sourceNode }
        let selected = owner?.defId == "image.separate" ? 0 : owner?.params["selectedCand"]?.doubleValue.flatMap(Int.init(exactly:)) ?? 0
        guard candidates.indices.contains(selected) else { throw RunnerError("所选候选图不存在。") }
        let candidate = candidates[selected]
        if let url = candidate["url"]?.stringValue, url.hasPrefix("data:image/") { return .string(url) }
        return RunnerInputs.candidateSource(candidate)
    }

    private static func safeReference(_ value: JSONValue) -> JSONValue {
        guard let object = value.objectValue else { return value }
        // The web form accepts reference IDs, never arbitrary client filesystem paths.
        return .object(object.filter { ["fileId", "workflowId", "historyId", "file", "assetId", "provenance"].contains($0.key) })
    }

    private static func styleScene(_ parts: [String?]) -> String {
        var seen: Set<String> = []
        let pattern = try? NSRegularExpression(pattern: #"\n\s*\n"#)
        return parts.compactMap { $0 }.filter { !$0.isEmpty }.flatMap { text -> [String] in
            var items: [String] = [], start = text.startIndex
            for match in pattern?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? [] {
                guard let range = Range(match.range, in: text) else { continue }
                items.append(String(text[start..<range.lowerBound])); start = range.upperBound
            }
            return items + [String(text[start...])]
        }.filter { seen.insert($0).inserted }.joined(separator: "\n\n")
    }
}

/// Leaf nodes exist only in the adapter, never in the definition, progress or history.
private struct ExecutorProjection {
    let target: String
    private var nodes: [String: GraphNode] = [:]
    private var edges: [GraphEdge] = []
    private var outputs: [String: NodeOutput] = [:]

    init(target: String) { self.target = target }

    @discardableResult mutating func attach(_ port: String, defId: String, params: [String: JSONValue] = [:],
                                            source: String, to: String? = nil, output: NodeOutput? = nil) -> String {
        let id = "publish.input.\(nodes.count)"
        nodes[id] = GraphNode(id: id, position: .zero, data: NodeData(defId: defId, params: params))
        edges.append(GraphEdge(id: id, source: id, sourceHandle: source, target: to ?? target, targetHandle: port))
        outputs[id] = output
        return id
    }

    mutating func creativeBrief(prompt: String, original: String, project: String) {
        var params: [String: JSONValue] = [:]
        let key = JSStringify.referenceKey(JSStringify.stringify(["images": [], "sources": []]))
        params["creativeResult"] = ["m1_prompt": .string(prompt), "signature": .string(CreativeExecutor.signature(
            brief: original, params: params, refsKey: key, projectId: project))]
        let id = attach("brief", defId: "prompt.creative", params: params, source: "prompt")
        attach("brief", defId: "io.brief", params: ["value": .string(original)], source: "text", to: id)
    }

    mutating func characters(_ port: String, value: JSONValue, project: String) {
        let scene = value["referenceContext"]?["brief"]?.stringValue ?? ""
        var params: [String: JSONValue] = ["brief": .string(scene)]
        params["referenceResult"] = ["assets": value["illustrationAssets"] ?? [],
                                     "reason": value["referenceContext"]?["selectionReason"] ?? "",
                                     "signature": .string(FlowGathering.referenceSignature(params, scene: scene, projectId: project))]
        attach(port, defId: "io.character", params: params, source: "image",
               output: NodeOutput(status: .done, mock: false, result: value, resultType: .image))
    }

    mutating func image(_ port: String, value: JSONValue, context: RunContext) async throws {
        if let data = value.stringValue, data.hasPrefix("data:image/") {
            attach(port, defId: "io.image", params: ["value": .string(data)], source: "image")
        } else if port == "refs" || value["assetId"] != nil {
            let bytes = try await ImageSupport.imageData(value, context: context)
            let data = "data:\(bytes.mime);base64," + bytes.data.base64EncodedString()
            attach(port, defId: "io.image", params: ["value": .string(data)], source: "image")
        } else {
            // Keep platform/history references and provenance intact for the destination executor.
            var candidate = value.objectValue ?? [:]
            candidate["id"] = candidate.removeValue(forKey: "fileId") ?? ""
            candidate["url"] = ""
            let output = NodeOutput(status: .done, mock: false, result: ["real": true, "candidates": .array([.object(candidate)])], resultType: .image)
            attach(port, defId: "M1", source: "candidates", output: output)
        }
    }

    func graph(including node: GraphNode) -> ExecutorGraph {
        var all = nodes
        all[node.id] = node
        return ExecutorGraph(nodes: all, edges: GraphRules.executionEdges(nodes: Array(all.values), edges: edges), outputs: outputs)
    }
}
