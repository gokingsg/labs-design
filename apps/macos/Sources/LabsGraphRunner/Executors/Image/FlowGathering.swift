import Foundation
import LabsAlpha
import LabsGraphCore

/// 网页版真实运行前的图遍历收集逻辑（src/flow/illustrations.js、styles.js、creative.js、m1Run.js）。
/// 真实运行（单节点或整图）时由执行器在图快照上重放；与网页版一样只跟踪参考类节点，
/// 不静默消费未执行设计模块的输出。
enum FlowGathering {

    // MARK: creative.js creativeBrief

    /// 创意节点的原始需求：连入的 io.brief 优先，否则节点自身 brief。
    static func creativeBrief(_ node: GraphNode, graph: ExecutorGraph) throws -> String {
        let incoming = graph.edgesInto(node.id, port: "brief")
        if incoming.count > 1 { throw RunnerError("创意节点只能接入一份原始需求。") }
        if let edge = incoming.first, let sourceId = edge.source {
            let source = graph.node(sourceId)
            if source?.data.defId != "io.brief" { throw RunnerError("请将 Brief 文本接入创意节点。") }
            return source?.data.params["value"]?.stringValue ?? ""
        }
        return node.data.params["brief"]?.stringValue ?? ""
    }

    // MARK: illustrations.js sceneFor / styleBrief

    /// 人物/风格节点的场景文本：上游 brief + 节点自身 brief（fallback 为目标节点的需求）。
    static func sceneFor(_ node: GraphNode, graph: ExecutorGraph, fallback: String) -> String {
        let source = graph.edgesInto(node.id, port: "brief").first?.source.flatMap { graph.node($0) }
        let parts = [source?.data.params["value"]?.stringValue, node.data.params["brief"]?.stringValue]
            .compactMap { $0 }.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return parts.isEmpty ? fallback : parts.joined(separator: "\n\n")
    }

    /// styles.js styleBrief：上游 brief、节点 brief、fallback 按段落去重拼接。
    static func styleBrief(_ node: GraphNode, graph: ExecutorGraph, fallback: String) -> String {
        let wired = graph.edgesInto(node.id, port: "brief").first?.source
            .flatMap { graph.node($0) }?.data.params["value"]?.stringValue
        var paragraphs: [String] = []
        for source in [wired, node.data.params["brief"]?.stringValue, fallback] {
            guard let source else { continue }
            for paragraph in source.components(separatedBy: "\n\n") {
                let trimmed = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, !paragraphs.contains(paragraph) { paragraphs.append(paragraph) }
            }
        }
        // 源按 /\n\s*\n/ 切分；上面用 "\n\n" 近似（对照表记录）。
        return paragraphs.joined(separator: "\n\n")
    }

    // MARK: illustrations.js referenceSignature / runCharacterReference 的缓存判定

    static func referenceSignature(_ params: [String: JSONValue], scene: String, projectId: String) -> String {
        JSStringify.stringify(.object([
            "projectId": .string(projectId),
            "referenceSource": .string(params["referenceMode"]?.stringValue == "auto" ? "sample-poseboard-v1" : "sample-v1"),
            "selectionMode": .string(params["selectionMode"]?.stringValue ?? "single"),
            "characterIds": params["characterIds"] ?? .array([]),
            "randomCount": params["randomCount"] ?? .number(1),
            "referenceMode": .string(params["referenceMode"]?.stringValue ?? "sheet"),
            "action": .string(params["action"]?.stringValue ?? ""),
            "view": .string(params["view"]?.stringValue ?? ""),
            "brief": .string(params["brief"]?.stringValue ?? scene),
        ]))
    }

    /// 人物参考：命中缓存返回 referenceResult，否则调选择服务（等同 runCharacterReference）。
    /// 返回 (referenceResult, 是否新调用了平台)。
    static func characterReference(node: GraphNode, graph: ExecutorGraph, fallbackBrief: String,
                                   context: RunContext) async throws -> JSONValue {
        let params = node.data.params
        let scene = sceneFor(node, graph: graph, fallback: fallbackBrief)
        let signature = referenceSignature(params, scene: scene, projectId: context.projectId)
        if params["referenceResult"]?["signature"]?.stringValue == signature,
           let cached = params["referenceResult"] {
            return cached
        }
        return try await IllustrationExecutor.select(params: params, scene: scene, signature: signature, context: context)
    }

    // MARK: illustrations.js gatherReferenceInputs（M1 refs 口）

    struct GatheredReferences {
        var images: [String] = []          // data URL
        var illustrationIds: [String] = []
    }

    static func gatherReferences(target node: GraphNode, graph: ExecutorGraph, brief: String,
                                 context: RunContext) async throws -> GatheredReferences {
        var gathered = GatheredReferences()
        var seen: Set<String> = []
        for edge in graph.edgesInto(node.id, port: "refs") {
            guard let source = edge.source else { continue }
            try await visitReference(source, graph: graph, brief: brief, context: context,
                                     gathered: &gathered, seen: &seen)
        }
        gathered.illustrationIds = gathered.illustrationIds.removingDuplicates
        if gathered.images.count + gathered.illustrationIds.count > 6 {
            throw RunnerError("参考图合计最多 6 张，请减少人物或其他参考图。")
        }
        return gathered
    }

    private static func visitReference(_ id: String, graph: ExecutorGraph, brief: String, context: RunContext,
                                       gathered: inout GatheredReferences, seen: inout Set<String>) async throws {
        if seen.contains(id) { return }
        seen.insert(id)
        guard let node = graph.node(id) else { return }
        let params = node.data.params
        switch node.data.defId {
        case "io.character":
            // 本次运行已经跑过该节点时直接用它的输出；否则按缓存签名判定或重新选择。
            if let output = graph.outputs[id], output.status != .error,
               let assets = output.result?["illustrationAssets"]?.arrayValue {
                gathered.illustrationIds += assets.compactMap { $0["id"]?.stringValue }
                return
            }
            let referenceResult = try await characterReference(node: node, graph: graph, fallbackBrief: brief, context: context)
            gathered.illustrationIds += referenceResult["assets"]?.arrayValue?.compactMap { $0["id"]?.stringValue } ?? []
        case "io.image":
            if let images = params["images"]?.arrayValue {
                gathered.images += images.compactMap { $0.stringValue }
            } else if let value = params["value"]?.stringValue, value.hasPrefix("data:") {
                gathered.images.append(value)
            }
            for edge in graph.edgesInto(id, port: "image") {
                guard let source = edge.source else { continue }
                try await visitReference(source, graph: graph, brief: brief, context: context,
                                         gathered: &gathered, seen: &seen)
            }
        default:
            break
        }
    }

    // MARK: styles.js styleSource / prepareStyleInput

    /// M1/M2 的 style 口：找到连入的 io.style（多个报错），返回 stylePayload（无连接返回 nil）。
    static func styleInput(target node: GraphNode, graph: ExecutorGraph, brief: String, budget: Int,
                           context: RunContext) async throws -> JSONValue? {
        let edges = graph.edgesInto(node.id, port: "style")
        if edges.count > 1 { throw RunnerError("每次生成只能接入一个风格节点。") }
        guard let source = edges.first?.source, let styleNode = graph.node(source),
              styleNode.data.defId == "io.style" else { return nil }
        let params = styleNode.data.params
        let scene = styleBrief(styleNode, graph: graph, fallback: brief)
        let budget = max(0, budget)
        // 本次运行已经跑过 io.style 时直接用它的输出。
        if let output = graph.outputs[source], output.status != .error,
           let result = output.result {
            return Self.stylePayload(from: result)
        }
        let result = try await StyleExecutor.cachedOrSelect(params: params, scene: scene, budget: budget, context: context)
        return Self.stylePayload(from: result)
    }

    /// runStyleReference 的返回 → prepareStyleInput 的 {styleId, elementIds, brief, reason}。
    static func stylePayload(from result: JSONValue) -> JSONValue {
        .object([
            "styleId": result["styleId"] ?? .null,
            "elementIds": result["elementIds"] ?? .array([]),
            "brief": result["brief"] ?? .string(""),
            "reason": result["reason"] ?? .string(""),
        ])
    }

    // MARK: realRun.js resolveUpstreamImage（M2/融合/分离/矢量化的底图）

    struct UpstreamImage {
        /// data URL 字符串，或素材引用（{assetId}/{kind:"file"}）。
        var value: JSONValue
        var isDataURL: Bool { value.stringValue?.hasPrefix("data:") ?? false }
    }

    /// realRun.js resolveUpstreamImage：单张人物模板可作底图；否则 resolveNodeOutputImage。
    static func upstreamImage(target node: GraphNode, port: String, graph: ExecutorGraph) -> UpstreamImage? {
        guard let edge = graph.edgesInto(node.id, port: port).first, let sourceId = edge.source,
          let source = graph.node(sourceId) else { return nil }
        let assets = visibleCharacterAssets(from: sourceId, graph: graph)
        if assets.count == 1, let asset = assets.first {
            return UpstreamImage(value: .object(["assetId": .string(asset["id"]?.stringValue ?? "")]))
        }
        if assets.count > 1 { return nil }
        return resolveNodeOutputImage(source, sourceHandle: edge.sourceHandle, graph: graph)
    }

    /// realRun.js resolveNodeOutputImage：选用候选（selectedCand）优先，否则第一张。
    static func resolveNodeOutputImage(_ node: GraphNode, sourceHandle: String?, graph: ExecutorGraph) -> UpstreamImage? {
        if node.data.bypass { return nil }
        let params = node.data.params
        if node.data.defId == "io.image" {
            if let images = params["images"]?.arrayValue, let first = images.first?.stringValue, !first.isEmpty {
                return UpstreamImage(value: .string(first))
            }
            if let value = params["value"]?.stringValue, value.hasPrefix("data:") {
                return UpstreamImage(value: .string(value))
            }
            return nil
        }
        var value = graph.outputs[node.id]?.result
        if value == nil, let raw = params["value"]?.stringValue,
           let parsed = try? JSONDecoder().decode(JSONValue.self, from: Data(raw.utf8)) {
            value = parsed
        }
        if node.data.defId == "image.separate" {
            value = value.flatMap { separationPortValue($0, sourceHandle ?? "foreground") }
        }
        guard let value, value["real"]?.boolValue == true,
              let candidates = value["candidates"]?.arrayValue, !candidates.isEmpty else { return nil }
        var index = 0
        if let raw = params["selectedCand"]?.doubleValue, raw == raw.rounded(), !raw.isNaN {
            index = Int(raw)
        }
        if index < 0 || index >= candidates.count { index = 0 }
        let candidate = candidates[index]
        guard let url = candidate["url"]?.stringValue else { return nil }
        if url.hasPrefix("data:image/") { return UpstreamImage(value: .string(url)) }
        return UpstreamImage(value: RunnerInputs.candidateSource(candidate))
    }

    /// illustrations.js visibleCharacterAssets：沿 io.image 中继收集可见人物素材。
    static func visibleCharacterAssets(from id: String, graph: ExecutorGraph, seen: Set<String> = []) -> [JSONValue] {
        var seen = seen
        if seen.contains(id) { return [] }
        seen.insert(id)
        guard let node = graph.node(id), !node.data.bypass else { return [] }
        switch node.data.defId {
        case "io.character":
            if let assets = graph.outputs[id]?.result?["illustrationAssets"]?.arrayValue { return assets }
            return node.data.params["referenceResult"]?["assets"]?.arrayValue ?? []
        case "io.image":
            return graph.edgesInto(id, port: "image").flatMap { edge in
                edge.source.map { visibleCharacterAssets(from: $0, graph: graph, seen: seen) } ?? []
            }
        default:
            return []
        }
    }
}

private extension Array where Element: Hashable {
    var removingDuplicates: [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}
