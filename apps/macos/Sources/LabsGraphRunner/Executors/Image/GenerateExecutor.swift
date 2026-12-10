import Foundation
import LabsAlpha
import LabsGraphCore

/// M1 · Brief 与 KV 草案（`src/flow/m1Run.js runM1Live` + `server/index.js executeGenerate`）。
/// 真实运行：brief → 参考收集（io.character/io.image 图遍历）→ 风格 → 上传 → 平台 →
/// provenance → 历史存档 → params.value 写回；下游 io.output 直达由调度器负责。
public struct GenerateExecutor: GraphNodeExecutor {
    public init() {}

    public func run(node: GraphNode, inputs: [String: [PortInput]], graph: ExecutorGraph,
                    context: RunContext) async throws -> (output: NodeOutput, paramPatch: [String: JSONValue?]) {
        let credential = try ImageSupport.requireCredential(
            role: "generate", message: "请在「Alpha 接入」登录 Alpha，或导入此工作流的授权配置。", context: context)
        // brief（creative.js prepareM1Brief）：恰好一条 brief 连线。
        let briefEdges = graph.edgesInto(node.id, port: "brief")
        guard briefEdges.count == 1, let upstreamId = briefEdges[0].source,
              let upstream = graph.node(upstreamId) else { throw RunnerError("请为 M1 接入一份需求。") }
        let originalBrief: String
        var brief: String
        if upstream.data.defId == "prompt.creative" {
            originalBrief = (try? FlowGathering.creativeBrief(upstream, graph: graph)) ?? ""
            brief = try await creativePrompt(for: upstream, graph: graph, context: context)
        } else {
            originalBrief = upstream.data.params["value"]?.stringValue ?? ""
            let value = upstream.data.params["value"]?.stringValue ?? ""
            guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw RunnerError("请填写原始需求。")
            }
            brief = value
        }
        let extras = ExtraInputs(inputs)
        brief = extras.appending(to: brief)

        // 参考收集（illustrations.js gatherReferenceInputs）。
        let references = try await FlowGathering.gatherReferences(target: node, graph: graph, brief: brief, context: context)
        // 风格（styles.js prepareStyleInput），预算 = 6 − 参考图 − 人物 − 底图（M1 无底图）。
        let stylePayload = try await FlowGathering.styleInput(
            target: node, graph: graph, brief: brief,
            budget: 6 - references.images.count - extras.images.count - references.illustrationIds.count, context: context)

        // ---- server/index.js executeGenerate ----
        let trimmed = JSStringify.trim(brief)
        if trimmed.isEmpty { throw RunnerError("brief 不能为空") }
        let original = String(JSStringify.sliceUTF16(originalBrief.isEmpty ? trimmed : originalBrief, 20000).prefix(20000))
        let style = try AssetLibraries.resolveStyle(stylePayload)
        let count = 3
        var images = references.images
        // 附加端口的图片并入参考图，与其它参考图共用 6 张上限。
        for value in extras.images {
            let bytes = try await ImageSupport.imageData(value, context: context)
            images.append("data:\(bytes.mime);base64," + bytes.data.base64EncodedString())
        }
        let illustrationIds = references.illustrationIds.removingDuplicates
        let styleElementIds = style?["elementIds"]?.arrayValue?.compactMap { $0.stringValue } ?? []
        if images.count + illustrationIds.count + styleElementIds.count > 6 {
            throw RunnerError("参考图合计最多 6 张，请减少人物或其他参考图。")
        }
        var illustrationEntries: [AssetLibraries.IllustrationEntry] = []
        for id in illustrationIds {
            let bytes = try AssetLibraries.illustrationBytes(id)
            images.append("data:\(bytes.mime);base64," + bytes.data.base64EncodedString())
            illustrationEntries.append(try AssetLibraries.illustrationGet(id))
        }
        for id in styleElementIds {
            let bytes = try AssetLibraries.styleBytes(id)
            images.append("data:\(bytes.mime);base64," + bytes.data.base64EncodedString())
        }
        try context.cancellation.throwIfCancelled()
        var refs: [String] = []
        for (index, image) in images.enumerated() {
            let bytes = try ImageSupport.dataURLToBlob(image, index)
            refs.append(try await ImageSupport.upload(bytes, credential: credential, context: context))
        }
        // 人物参考要求（executeGenerate 的 characterGuide 拼接）。
        var finalBrief = trimmed
        if !illustrationIds.isEmpty {
            let list = zip(illustrationIds, illustrationEntries).map { _, entry in
                entry.name + " / " + entry.action + " / " + entry.view
            }.joined(separator: "；")
            finalBrief += "\n\n人物参考要求：附图包含已选插画人物，请保留每个人物的脸型、发型、服装配色和插画风格。单人模板里的多个姿态属于同一个人；合并参考图中各个姓名标签对应不同人物，每个人物都需要保留；不要把名字、姿态标签和参考板排版本身画进成品。已选素材：" + list
        }
        var promptStyle = style?.objectValue
        if let styleBrief = promptStyle?["brief"]?.stringValue,
           JSStringify.trim(styleBrief) == trimmed {
            promptStyle?["brief"] = nil
        }
        if let style, let promptStyle {
            finalBrief += "\n\nRequired illustration style and element reference roles:\n"
                + (JSStringify.stringify(.object(promptStyle)))
            _ = style
        }
        var input: [String: JSONValue] = credential.unified
            ? ["mode": .string("generate"), "brief": .string(finalBrief)]
            : ["brief": .string(finalBrief)]
        input["count"] = .number(Double(count))
        if !refs.isEmpty { input["refs"] = .array(refs.map(JSONValue.string)) }
        let run = try await context.alpha.run(workflowId: credential.workflowId, input: input, credential: credential.credential)
        if run.status != .succeeded {
            var message = "workflow 状态 " + run.status.rawValue
            if let detail = run.errorMessage, !detail.isEmpty { message += ": " + detail }
            throw RunnerError(message)
        }
        try context.cancellation.throwIfCancelled()

        // 解析（runWorkflow 的 cand_1..3 展开）。
        let outputs = run.outputs
        var candidates: [GenerateExecutionResult.Candidate] = []
        for key in ["cand_1", "cand_2", "cand_3"] {
            let suffix = String(key.suffix(1))
            for file in outputs[key]?.arrayValue ?? [] where file["id"]?.stringValue != nil {
                candidates.append(.init(id: file["id"]?.stringValue ?? "",
                                        mime: file["mime_type"]?.stringValue ?? "image/png",
                                        name: file["file_name"]?.stringValue ?? "",
                                        size: file["size"]?.doubleValue.map(Int.init),
                                        workflowId: nil,
                                        firstPrompt: outputs["prompt_" + suffix]?.stringValue ?? ""))
            }
        }
        let plan = outputs["plan"]?.stringValue ?? ""
        let titles = outputs["titles"]?.arrayValue?.compactMap { $0.stringValue } ?? []
        // provenance：originSnapshot(brief: originalBrief, prompt: firstPrompt)。
        candidates = candidates.map { candidate in
            var candidate = candidate
            candidate.provenance = Provenance.originSnapshot(id: candidate.id, brief: original,
                                                             prompt: candidate.firstPrompt ?? "")
            return candidate
        }
        let result = GenerateExecutionResult(workflowId: credential.workflowId, titles: titles,
                                             plan: .string(plan), candidates: candidates,
                                             elapsedMs: run.elapsedMs.map(Double.init),
                                             usage: outputs["usage"] ?? runUsage(run),
                                             requestId: run.requestId)

        // 存档（失败降级为平台代理引用）。
        let refImages = images.compactMap { try? ImageSupport.dataURLToBlob($0, 0) }
        let archived = try? await HistoryArchive.archiveGenerate(brief: trimmed, count: count, refImages: refImages,
                                                                 result: result, style: style, context: context,
                                                                 credential: credential)
        let valueCandidates: [JSONValue]
        let valuePlan: JSONValue
        let valueTitles: [String]
        if let archived {
            let item = HistoryArchive.itemToJSON(archived, historyRoot: context.historyDirectory)
            valueCandidates = item["candidates"]?.arrayValue ?? []
            valuePlan = item["plan"] ?? .string("")
            valueTitles = item["titles"]?.arrayValue?.compactMap { $0.stringValue } ?? titles
        } else {
            valueCandidates = result.candidates.map { candidate in
                var object = candidate.json.objectValue ?? [:]
                object["workflowId"] = .string(credential.workflowId)
                object["proxyUrl"] = .bool(true)
                object["url"] = .string("/api/file/" + candidate.id + "?workflowId=" + credential.workflowId)
                return .object(object)
            }
            valuePlan = result.plan
            valueTitles = titles
        }
        let value: JSONValue = .object([
            "real": .bool(true),
            "module": .string("M1"),
            "plan": valuePlan,
            "titles": .array(valueTitles.map(JSONValue.string)),
            "candidates": .array(valueCandidates),
            "usage": result.usage ?? .null,
        ])
        let seconds = Int((result.elapsedMs ?? 0) / 1000)
        let output = NodeOutput(status: .done,
                                notes: "alphamate workflow \(credential.workflowId) · \(seconds)s",
                                mock: run.mock,
                                durationMs: Int(result.elapsedMs ?? 0),
                                result: value, resultType: .image)
        let patch: [String: JSONValue?] = [
            "selectedCand": nil,
            "value": .string(JSStringify.stringify(value)),
        ]
        return (output, patch)
    }

    /// creative 上游：命中缓存直接取，否则内联跑一次创意服务（等同 prepareM1Brief 的 runCreative）。
    private func creativePrompt(for node: GraphNode, graph: ExecutorGraph, context: RunContext) async throws -> String {
        let params = node.data.params
        let brief = try FlowGathering.creativeBrief(node, graph: graph)
        let refs = try CreativeExecutor.gatherReferences(node: node, graph: graph)
        let signature = CreativeExecutor.signature(brief: brief, params: params, refsKey: refs.key, projectId: context.projectId)
        if params["creativeResult"]?["signature"]?.stringValue == signature,
           let prompt = params["creativeResult"]?["m1_prompt"]?.stringValue {
            return prompt
        }
        let result = try await CreativeExecutor.explore(brief: brief, params: params, references: refs, context: context)
        return result["m1_prompt"]?.stringValue ?? ""
    }
}

func runUsage(_ run: AlphaRunResult) -> JSONValue? {
    run.outputs["usage"]
}

private extension Array where Element: Hashable {
    var removingDuplicates: [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}
