import Foundation
import LabsAlpha
import LabsGraphCore

/// Prompt 创意（`src/flow/creative.js runCreative` + `server/creative.js` + index.js 的 creative 接线）。
/// 探索结果写回 params.creativeResult（带签名）与 params.creativeHistory。
public struct CreativeExecutor: GraphNodeExecutor {

    /// creativeReferences 的收集结果。
    public struct References {
        public var images: [String] = []        // data URL
        public var sources: [JSONValue] = []    // {assetId} / {kind:"file",...}
        public var key: String = ""
    }

    public init() {}

    public func run(node: GraphNode, inputs: [String: [PortInput]], graph: ExecutorGraph,
                    context: RunContext) async throws -> (output: NodeOutput, paramPatch: [String: JSONValue?]) {
        let params = node.data.params
        let brief = try FlowGathering.creativeBrief(node, graph: graph)
        // flow/creative.js runCreative 的前置校验。
        if JSStringify.trim(brief).isEmpty || brief.utf16.count > 2800 {
            throw RunnerError("请连接或填写 1–2800 字符的原始需求。")
        }
        let references = try Self.gatherReferences(node: node, graph: graph)
        let result = try await Self.explore(brief: brief, params: params, references: references, context: context)
        let signature = Self.signature(brief: brief, params: params, refsKey: references.key, projectId: context.projectId)
        var creativeResult = result.objectValue ?? [:]
        creativeResult["signature"] = .string(signature)
        // creativeHistory：去掉同键旧项，保留最近 90 条 + 匹配的最近 10 条 + 新条目，封顶 100。
        let mode = (try? CreativeContract.normalizeDesignMode(params["designMode"]?.stringValue)) ?? "general"
        let old = params["creativeHistory"]?.arrayValue ?? []
        let matched = old.filter { Self.matchesHistory($0, mode: mode, projectId: context.projectId, brief: brief, references: references.key) }
        let kept = old.filter { !Self.matchesHistory($0, mode: mode, projectId: context.projectId, brief: brief, references: references.key) }
        let entry: JSONValue = .object([
            "contract": .string(CreativeContract.contract(mode)),
            "designMode": .string(mode),
            "projectId": .string(context.projectId),
            "brief": .string(brief),
            "references": .string(references.key),
            "memory": result["concept_memory"] ?? .null,
        ])
        let history = Array((Array(kept.suffix(90)) + matched + [entry]).suffix(100))
        let prompt = result["m1_prompt"]?.stringValue ?? ""
        let output = NodeOutput(status: .done,
                                notes: result["creative_directive"]?.stringValue,
                                mock: result["mock"]?.boolValue == true,
                                durationMs: Int(result["elapsedMs"]?.doubleValue ?? 0),
                                result: .string(prompt), resultType: .text)
        return (output, [
            "creativeResult": .object(creativeResult),
            "creativeHistory": .array(history),
        ])
    }

    // MARK: creativeReferences.js

    /// 图遍历收集创意参考（等同 creativeReferences）；返回的 key 参与签名。
    public static func gatherReferences(node: GraphNode, graph: ExecutorGraph) throws -> References {
        var references = References()
        var seen: Set<String> = []
        references.images = node.data.params["images"]?.arrayValue?.compactMap { $0.stringValue } ?? []
        for edge in graph.edgesInto(node.id, port: "refs") {
            guard let source = edge.source else { continue }
            try visit(source, graph: graph, references: &references, seen: &seen)
        }
        if references.images.count + references.sources.count > 6 {
            throw RunnerError("创意参考图合计最多 6 张，请移除多余图片。")
        }
        references.key = JSStringify.referenceKey(JSStringify.stringify(.object([
            "images": .array(references.images.map(JSONValue.string)),
            "sources": .array(references.sources),
        ])))
        return references
    }

    private static func visit(_ id: String, graph: ExecutorGraph,
                              references: inout References, seen: inout Set<String>) throws {
        if seen.contains(id) { return }
        seen.insert(id)
        guard let node = graph.node(id) else { throw RunnerError("参考图片节点不存在。") }
        let params = node.data.params
        switch node.data.defId {
        case "io.image":
            var own = params["images"]?.arrayValue?.compactMap { $0.stringValue } ?? []
            if own.isEmpty, let value = params["value"]?.stringValue, value.hasPrefix("data:") { own = [value] }
            references.images += own
            let relays = graph.edgesInto(id, port: "image")
            if own.isEmpty, relays.isEmpty { throw RunnerError("已连接的参考图节点没有图片，请先上传。") }
            for edge in relays {
                guard let source = edge.source else { continue }
                try visit(source, graph: graph, references: &references, seen: &seen)
            }
        case "io.character":
            let assets = params["referenceResult"]?["assets"]?.arrayValue ?? []
            if assets.isEmpty { throw RunnerError("请先在人物参考节点准备图片。") }
            for asset in assets {
                if let id = asset["id"]?.stringValue {
                    references.sources.append(.object(["assetId": .string(id)]))
                }
            }
        default:
            guard let value = graph.outputs[id]?.result,
                  value["real"]?.boolValue == true,
                  let candidates = value["candidates"]?.arrayValue, !candidates.isEmpty
            else { throw RunnerError("请先运行上游图片节点，或连接已上传的参考图。") }
            var index = 0
            if let raw = params["selectedCand"]?.doubleValue, raw == raw.rounded(), !raw.isNaN { index = Int(raw) }
            if index < 0 || index >= candidates.count { index = 0 }
            references.sources.append(RunnerInputs.candidateSource(candidates[index]))
        }
    }

    // MARK: server/creative.js + index.js 的 callWorkflow 接线

    /// 执行创意探索（也供 M1 执行器内联调用）。返回服务端响应（{ok, m1_prompt, creative_directive, …}）。
    public static func explore(brief: String, params: [String: JSONValue], references: References,
                               context: RunContext) async throws -> JSONValue {
        let credential = try ImageSupport.requireCredential(
            role: "creative", message: "创意服务尚未配置，请重新打开新版应用。", context: context)
        let mode = try CreativeContract.normalizeDesignMode(params["designMode"]?.stringValue)
        guard !JSStringify.trim(brief).isEmpty, brief.utf16.count <= 2800 else {
            throw RunnerError("创意探索需要 1–2800 字符的原始需求。")
        }
        let history = (params["creativeHistory"]?.arrayValue ?? [])
            .filter { matchesHistory($0, mode: mode, projectId: context.projectId, brief: brief, references: references.key) }
            .suffix(10)
        let recentHistory = history.compactMap { $0["memory"]?.stringValue }.joined(separator: "\n")
        let variationKey = params["variationKey"]?.stringValue ?? ""
        if recentHistory.utf16.count > 16000 || variationKey.utf16.count > 200 {
            throw RunnerError("创意历史或探索编号过长。")
        }
        if references.images.count + references.sources.count > 6 {
            throw RunnerError("创意参考图合计最多 6 张。")
        }
        for image in references.images {
            guard image.range(of: #"^data:image/(png|jpeg|webp|gif);base64,[A-Za-z0-9+/=\s]+$"#, options: .regularExpression) != nil,
                  image.utf8.count <= 14_000_000 else {
                throw RunnerError("参考图需为 PNG、JPEG、WebP 或 GIF，单张不超过 10 MB。")
            }
        }
        for source in references.sources {
            let object = source.objectValue ?? [:]
            let valid = ["assetId", "fileId", "historyId"].contains { key in
                guard let value = object[key]?.stringValue else { return false }
                return !value.isEmpty
            }
            if !valid { throw RunnerError("参考图片引用无效。") }
        }
        try context.cancellation.throwIfCancelled()
        // index.js creative 接线：图片与引用都先上传，合并为 refs。
        var fileIds: [String] = []
        for (index, image) in references.images.enumerated() {
            let bytes = try ImageSupport.dataURLToBlob(image, index)
            fileIds.append(try await ImageSupport.upload(bytes, credential: credential, context: context))
        }
        for source in references.sources {
            let bytes = try await ImageSupport.imageData(source, context: context)
            fileIds.append(try await ImageSupport.upload(bytes, credential: credential, context: context))
        }
        var input: [String: JSONValue] = [
            "brief": .string(brief),
            "recent_history": .string(recentHistory),
            "variation_key": .string(variationKey.isEmpty ? UUID().uuidString.lowercased() : variationKey),
            "design_mode": .string(mode),
        ]
        if !fileIds.isEmpty { input["refs"] = .array(fileIds.map(JSONValue.string)) }
        let run: AlphaRunResult
        do {
            run = try await context.alpha.run(workflowId: credential.workflowId, input: input, credential: credential.credential)
        } catch {
            throw RunnerError("创意探索失败：" + runnerMessage(error))
        }
        if run.status != .succeeded {
            throw RunnerError("创意探索失败：" + (run.errorMessage ?? run.status.rawValue))
        }
        let outputs = run.outputs
        guard let prompt = outputs["m1_prompt"]?.stringValue,
              !JSStringify.trim(prompt).isEmpty else {
            throw RunnerError("创意服务未返回有效提示词，请重试。")
        }
        if mode == "logo", outputs["design_mode"]?.stringValue != "logo" {
            throw RunnerError("Alpha 提示词工作流尚未支持 Logo 模式，请发布新版工作流后重试。")
        }
        // server/creative.js：{ok:true, ...outputs, creative_directive: m1_prompt, elapsedMs}。
        var result = outputs
        result["ok"] = .bool(true)
        result["creative_directive"] = .string(prompt)
        result["elapsedMs"] = run.elapsedMs.map { JSONValue.number(Double($0)) } ?? .null
        result["mock"] = .bool(run.mock)
        return .object(result)
    }

    // MARK: shared/creative.js

    public static func signature(brief: String, params: [String: JSONValue], refsKey: String, projectId: String) -> String {
        let mode = (try? CreativeContract.normalizeDesignMode(params["designMode"]?.stringValue)) ?? "general"
        return JSStringify.stringify(.object([
            "contract": .string(CreativeContract.contract(mode)),
            "projectId": .string(projectId),
            "brief": .string(brief),
            "variationKey": .string(params["variationKey"]?.stringValue ?? ""),
            "references": .string(refsKey),
        ]))
    }

    static func matchesHistory(_ entry: JSONValue, mode: String, projectId: String, brief: String, references: String) -> Bool {
        let contract = CreativeContract.contract(mode)
        return entry["contract"]?.stringValue == contract
            && (entry["designMode"]?.stringValue ?? "general") == mode
            && (entry["projectId"]?.stringValue ?? "4076") == projectId
            && entry["brief"]?.stringValue == brief
            && entry["references"]?.stringValue == references
    }
}
