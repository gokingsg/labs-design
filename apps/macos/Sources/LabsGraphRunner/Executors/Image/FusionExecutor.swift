import Foundation
import LabsAlpha
import LabsGraphCore

/// 前景背景融合（`src/flow/fusion.js runFusionLive` + `server/fusion.js` + index.js 的融合存档）。
public struct FusionExecutor: GraphNodeExecutor {
    public init() {}

    public func run(node: GraphNode, inputs: [String: [PortInput]], graph: ExecutorGraph,
                    context: RunContext) async throws -> (output: NodeOutput, paramPatch: [String: JSONValue?]) {
        let params = node.data.params
        // fusionImage：连了线就用上游；否则取参数里的上传图（空连线不回落）。
        func image(_ role: String, _ label: String) throws -> JSONValue {
            if !graph.edgesInto(node.id, port: role).isEmpty {
                guard let image = FlowGathering.upstreamImage(target: node, port: role, graph: graph) else {
                    throw RunnerError("请选择" + label + "，或先运行连接到该端口的上游节点。")
                }
                return image.value
            }
            guard let url = params[role]?.stringValue, url.hasPrefix("data:image/") else {
                throw RunnerError("请选择" + label + "，或先运行连接到该端口的上游节点。")
            }
            return .string(url)
        }
        let backgroundValue = try image("background", "背景图")
        let foregroundValue = try image("foreground", "前景图")
        let instruction = ExtraInputs(inputs).appending(to: params["instruction"]?.stringValue ?? "")
        // server/fusion.js
        if instruction.utf16.count > 2000 { throw RunnerError("融合要求最多 2000 字。") }
        let credential = try ImageSupport.requireCredential(
            role: "fusion", message: "当前项目尚未配置图像融合工作流，请打开更新后的应用。", context: context)
        let background = try await ImageSupport.imageData(backgroundValue, context: context)
        let foreground = try await ImageSupport.imageData(foregroundValue, context: context)
        try context.cancellation.throwIfCancelled()
        let input: [String: JSONValue] = [
            "background": .string(try await ImageSupport.upload(background, credential: credential, context: context)),
            "foreground": .string(try await ImageSupport.upload(foreground, credential: credential, context: context)),
            "instruction": .string(JSStringify.trim(instruction)),
        ]
        let run = try await ImageSupport.runCall(workflowId: credential.workflowId, input: input, credential: credential,
                                                 context: context,
                                                 requestPrefix: "图像融合请求失败：", statusPrefix: "图像融合失败：",
                                                 statusFallback: "服务未返回成功状态")
        let files = run.outputs["image"]?.arrayValue ?? []
        guard files.count == 1, files[0]["id"]?.stringValue != nil else {
            throw RunnerError("图像融合未返回一张有效图片，请重试。")
        }
        let trimmed = JSStringify.trim(instruction)
        let provenance = Provenance.fusion(
            background: HistoryArchive.resolveProvenance(backgroundValue, historyRoot: context.historyDirectory),
            foreground: HistoryArchive.resolveProvenance(foregroundValue, historyRoot: context.historyDirectory),
            instruction: trimmed)
        let candidates: [GenerateExecutionResult.Candidate] = files.map { file in
            .init(id: file["id"]?.stringValue ?? "",
                  mime: file["mime_type"]?.stringValue ?? "image/png",
                  name: file["file_name"]?.stringValue ?? "",
                  size: file["size"]?.doubleValue.map(Int.init),
                  workflowId: credential.workflowId, provenance: provenance)
        }
        let result = FusionExecutionResult(workflowId: credential.workflowId, titles: ["融合结果"], prompt: trimmed,
                                           candidates: candidates, elapsedMs: run.elapsedMs.map(Double.init),
                                           usage: nil, requestId: run.requestId)
        // index.js 融合存档（下载候选 + 写 refs + meta），返回 {ok, ...result, candidates, historyId}。
        let archived = try await HistoryArchive.archiveFusion(background: background, foreground: foreground,
                                                              result: result, context: context, credential: credential)
        let item = HistoryArchive.itemToJSON(archived, historyRoot: context.historyDirectory)
        var value: [String: JSONValue] = [
            "ok": .bool(true),
            "workflowId": .string(credential.workflowId),
            "titles": .array(result.titles.map(JSONValue.string)),
            "prompt": .string(trimmed),
            "elapsedMs": result.elapsedMs.map(JSONValue.number) ?? .null,
            "usage": .null,
            "requestId": result.requestId.map(JSONValue.string) ?? .null,
            "candidates": item["candidates"] ?? .array([]),
            "historyId": archived["id"] ?? .null,
        ]
        value["real"] = .bool(true)
        value["module"] = .string("image.fusion")
        let valueJSON = JSONValue.object(value)
        let output = NodeOutput(status: .done,
                                notes: "前景背景融合完成，请复核主体与边缘。",
                                mock: run.mock,
                                durationMs: Int(result.elapsedMs ?? 0),
                                result: valueJSON, resultType: .image)
        return (output, [
            "value": .string(JSStringify.stringify(valueJSON)),
            "selectedCand": .number(0),
        ])
    }
}
