import Foundation
import LabsAlpha
import LabsGraphCore

/// 前景背景分离（`src/flow/separation.js runSeparationLive` + `server/separation.js` + index.js 的分离存档）。
public struct SeparationExecutor: GraphNodeExecutor {
    /// shared/separation.js DEFAULT_FOREGROUND。
    static let defaultForeground = "主要主体、所有人物、标题文字"

    public init() {}

    public func run(node: GraphNode, inputs: [String: [PortInput]], graph: ExecutorGraph,
                    context: RunContext) async throws -> (output: NodeOutput, paramPatch: [String: JSONValue?]) {
        let params = node.data.params
        // separationImage：连了线就用上游；否则取参数里的上传图。
        let imageValue: JSONValue
        if !graph.edgesInto(node.id, port: "image").isEmpty {
            guard let image = FlowGathering.upstreamImage(target: node, port: "image", graph: graph) else {
                throw RunnerError("请上传图片，或连接并运行上游图像节点。")
            }
            imageValue = image.value
        } else if let url = params["image"]?.stringValue, url.hasPrefix("data:image/") {
            imageValue = .string(url)
        } else {
            throw RunnerError("请上传图片，或连接并运行上游图像节点。")
        }
        // 「要保留的主体」被线上工作流 28344 直接填进「提取 / 移除这些元素」的提示，附加文字不能并进来（2026-12-10 核对）。
        let subjects = params["subjects"]?.stringValue ?? Self.defaultForeground
        // server/separation.js
        if subjects.utf16.count > 1000 { throw RunnerError("前景描述最多 1000 字。") }
        let credential = try ImageSupport.requireCredential(
            role: "separation", message: "当前项目尚未配置前景背景分离工作流，请更新应用。", context: context)
        let prompt = JSStringify.trim(subjects).isEmpty ? Self.defaultForeground : JSStringify.trim(subjects)
        let image = try await ImageSupport.imageData(imageValue, context: context)
        try context.cancellation.throwIfCancelled()
        let input: [String: JSONValue] = [
            "image": .string(try await ImageSupport.upload(image, credential: credential, context: context)),
            "subjects": .string(prompt),
        ]
        let run = try await ImageSupport.runCall(workflowId: credential.workflowId, input: input, credential: credential,
                                                 context: context,
                                                 requestPrefix: "分离请求失败：", statusPrefix: "前景背景分离失败：",
                                                 statusFallback: "服务未返回成功状态")
        var candidates: [SeparationExecutionResult.Candidate] = []
        for role in ["foreground", "background"] {
            let files = run.outputs[role]?.arrayValue ?? []
            guard files.count == 1, let id = files[0]["id"]?.stringValue else {
                throw RunnerError("分离未返回完整的前景图和背景图，请重试。")
            }
            candidates.append(.init(id: id,
                                    mime: files[0]["mime_type"]?.stringValue ?? "image/png",
                                    name: files[0]["file_name"]?.stringValue ?? "",
                                    size: files[0]["size"]?.doubleValue.map(Int.init),
                                    workflowId: credential.workflowId,
                                    role: role,
                                    file: role + ImageSupport.mimeExt(files[0]["mime_type"]?.stringValue)))
        }
        // index.js 分离存档：下载两个角色图 + 写 source + meta。
        let result = SeparationExecutionResult(workflowId: credential.workflowId,
                                               titles: ["前景图（纯白底）", "补全背景"], prompt: prompt,
                                               candidates: candidates, elapsedMs: run.elapsedMs.map(Double.init),
                                               usage: nil, requestId: run.requestId)
        let archived = try await HistoryArchive.archiveSeparation(source: image, result: result, context: context,
                                                                  credential: credential)
        let item = HistoryArchive.itemToJSON(archived, historyRoot: context.historyDirectory)
        let itemCandidates = item["candidates"]?.arrayValue ?? []
        // 客户端再校验：两个角色都有可用 url。
        for role in ["foreground", "background"] {
            guard itemCandidates.contains(where: { $0["role"]?.stringValue == role && $0["url"]?.stringValue != nil }) else {
                throw RunnerError("分离未返回完整的前景图和背景图，请重试。")
            }
        }
        var value: [String: JSONValue] = [
            "ok": .bool(true),
            "workflowId": .string(credential.workflowId),
            "titles": .array(result.titles.map(JSONValue.string)),
            "prompt": .string(prompt),
            "elapsedMs": result.elapsedMs.map(JSONValue.number) ?? .null,
            "usage": .null,
            "requestId": result.requestId.map(JSONValue.string) ?? .null,
            "candidates": .array(itemCandidates),
            "historyId": archived["id"] ?? .null,
        ]
        value["real"] = .bool(true)
        value["module"] = .string("image.separate")
        let valueJSON = JSONValue.object(value)
        let output = NodeOutput(status: .done,
                                notes: "请检查前景的人物与文字；背景遮挡区域由 AI 补全。",
                                mock: run.mock,
                                durationMs: Int(result.elapsedMs ?? 0),
                                result: valueJSON, resultType: .image)
        return (output, ["value": .string(JSStringify.stringify(valueJSON))])
    }
}
