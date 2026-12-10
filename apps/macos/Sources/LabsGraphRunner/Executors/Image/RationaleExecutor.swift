import Foundation
import LabsAlpha
import LabsGraphCore

/// 英文设计说明（`src/flow/rationale.js runRationaleLive` + `server/rationale.js`）。
/// 说明写回 params.rationaleResult（带签名）；下游 io.output 直达由调度器负责。
public struct RationaleExecutor: GraphNodeExecutor {
    public init() {}

    public func run(node: GraphNode, inputs: [String: [PortInput]], graph: ExecutorGraph,
                    context: RunContext) async throws -> (output: NodeOutput, paramPatch: [String: JSONValue?]) {
        let params = node.data.params
        // rationaleImage：连线优先；io.image 中继且它自己也有上游时继续上溯。
        let imageValue: JSONValue?
        if let edge = graph.edgesInto(node.id, port: "image").first, let sourceId = edge.source {
            let source = graph.node(sourceId)
            if source?.data.defId == "io.image",
               !graph.edgesInto(sourceId, port: "image").isEmpty,
               let relayed = Self.relayedImage(from: sourceId, graph: graph) {
                imageValue = relayed.value
            } else {
                imageValue = FlowGathering.upstreamImage(target: node, port: "image", graph: graph)?.value
            }
        } else {
            imageValue = params["image"]
        }
        guard let imageValue, imageValue != .null else {
            throw RunnerError("请选择图片，或先运行上游节点。")
        }
        let contextText = ExtraInputs(inputs).appending(to: params["context"]?.stringValue ?? "")
        // server/rationale.js
        if contextText.utf16.count > 2000 { throw RunnerError("补充背景最多 2000 字。") }
        let credential = try ImageSupport.requireCredential(
            role: "rationale", message: "当前项目尚未配置英文设计说明，请打开新版应用。", context: context)
        let provenance = HistoryArchive.resolveProvenance(imageValue, historyRoot: context.historyDirectory)
        let sourceMode = Provenance.mode(provenance)
        let originContext = sourceMode == "image_only" ? "" : JSStringify.stringify(provenance)
        if originContext.utf16.count > 60000 {
            throw RunnerError("图片来源信息过长，请使用上传图片模式并补充必要背景。")
        }
        let image = try await ImageSupport.imageData(imageValue, context: context)
        try context.cancellation.throwIfCancelled()
        let fileId = try await ImageSupport.upload(image, credential: credential, context: context)
        let input: [String: JSONValue] = [
            "image": .string(fileId),
            "origin_context": .string(originContext),
            "context": .string(JSStringify.trim(contextText)),
        ]
        let run = try await ImageSupport.runCall(workflowId: credential.workflowId, input: input, credential: credential,
                                                 context: context,
                                                 requestPrefix: "英文设计说明请求失败：", statusPrefix: "设计说明生成失败：",
                                                 statusFallback: "未返回成功状态")
        guard let text = run.outputs["description"]?.stringValue,
              !JSStringify.trim(text).isEmpty else {
            throw RunnerError("工作流未返回英文设计说明，请重试。")
        }
        let trimmed = JSStringify.trim(text)
        // rationaleSignature(image, context)：对签名输入做参考键哈希。
        let signature = JSStringify.referenceKey(JSStringify.stringify(.object([
            "image": imageValue,
            "context": .string(contextText),
            "project": .string(context.projectId),
        ])))
        let rationaleResult: JSONValue = .object([
            "ok": .bool(true),
            "text": .string(trimmed),
            "sourceMode": .string(sourceMode),
            "provenance": provenance,
            "workflowId": .string(credential.workflowId),
            "elapsedMs": run.elapsedMs.map { JSONValue.number(Double($0)) } ?? .null,
            "signature": .string(signature),
        ])
        let output = NodeOutput(status: .done, mock: run.mock,
                                durationMs: run.elapsedMs ?? 0,
                                result: .string(trimmed), resultType: .text)
        return (output, ["rationaleResult": rationaleResult])
    }

    /// io.image 中继上溯（rationaleImage 的递归分支）。
    private static func relayedImage(from id: String, graph: ExecutorGraph, seen: Set<String> = []) -> FlowGathering.UpstreamImage? {
        var seen = seen
        if seen.contains(id) { return nil }
        seen.insert(id)
        guard let node = graph.node(id) else { return nil }
        if let edge = graph.edgesInto(id, port: "image").first, let sourceId = edge.source,
           let source = graph.node(sourceId), source.data.defId == "io.image",
           !graph.edgesInto(sourceId, port: "image").isEmpty {
            return relayedImage(from: sourceId, graph: graph, seen: seen)
        }
        return FlowGathering.resolveNodeOutputImage(node, sourceHandle: graph.edgesInto(id, port: "image").first?.sourceHandle, graph: graph)
    }
}
