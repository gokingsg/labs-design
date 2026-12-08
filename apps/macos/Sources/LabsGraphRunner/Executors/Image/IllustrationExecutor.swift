import Foundation
import LabsAlpha
import LabsGraphCore

/// 输入 · 人物参考（`src/flow/illustrations.js runCharacterReference` + `server/illustrations.js` 的 select）。
/// 选择结果写回 params.referenceResult（带签名与 referenceContext）。
public struct IllustrationExecutor: GraphNodeExecutor {
    public init() {}

    public func run(node: GraphNode, inputs: [String: [PortInput]], graph: ExecutorGraph,
                    context: RunContext) async throws -> (output: NodeOutput, paramPatch: [String: JSONValue?]) {
        let params = node.data.params
        let scene = FlowGathering.sceneFor(node, graph: graph, fallback: "")
        let signature = FlowGathering.referenceSignature(params, scene: scene, projectId: context.projectId)
        let referenceResult: JSONValue
        if params["referenceResult"]?["signature"]?.stringValue == signature,
           let cached = params["referenceResult"] {
            referenceResult = cached
        } else {
            referenceResult = try await Self.select(params: params, scene: scene, signature: signature, context: context)
        }
        let value: JSONValue = .object([
            "illustrationAssets": referenceResult["assets"] ?? .array([]),
            "referenceContext": referenceResult["referenceContext"] ?? .null,
        ])
        let output = NodeOutput(status: .done,
                                notes: referenceResult["reason"]?.stringValue,
                                mock: referenceResult["mock"]?.boolValue == true,
                                durationMs: Int(referenceResult["elapsedMs"]?.doubleValue ?? 0),
                                result: value, resultType: .image)
        return (output, ["referenceResult": referenceResult])
    }

    /// server/illustrations.js select（callWorkflow 输入为 validateSelection 的 8 个字段）。
    public static func select(params: [String: JSONValue], scene: String, signature: String,
                              context: RunContext) async throws -> JSONValue {
        let manifest = try RunnerCatalogs.illustrations()
        let selectionMode = params["selectionMode"]?.stringValue ?? "single"
        let referenceMode = params["referenceMode"]?.stringValue ?? "sheet"
        let ids = (params["characterIds"]?.arrayValue?.compactMap { $0.stringValue } ?? []).removingDuplicates
        guard ["single", "multiple", "random"].contains(selectionMode),
              ["auto", "manual", "sheet"].contains(referenceMode) else {
            throw RunnerError("人物选择方式无效。")
        }
        if ids.contains(where: { id in !manifest.characters.contains(where: { $0["id"] == id }) }) {
            throw RunnerError("角色不存在。")
        }
        if selectionMode == "single", ids.count != 1 { throw RunnerError("请选择一位人物。") }
        if selectionMode == "multiple", ids.isEmpty || ids.count > 6 { throw RunnerError("请选择 1–6 位人物。") }
        let randomCount = params["randomCount"]?.doubleValue ?? 1
        if selectionMode == "random",
           randomCount != randomCount.rounded() || randomCount < 1 || randomCount > 6
            || Int(randomCount) > (ids.isEmpty ? manifest.characters.count : ids.count) {
            throw RunnerError("随机人数须在 1–6 之间，且不超过候选人数。")
        }
        if scene.utf16.count > 4000 { throw RunnerError("场景描述不能超过 4000 字。") }
        let action = params["action"]?.stringValue ?? ""
        let view = params["view"]?.stringValue ?? ""
        if referenceMode == "manual" {
            if action.isEmpty || view.isEmpty { throw RunnerError("请选择动作和角度。") }
            if selectionMode != "random" {
                let missing = ids.filter { id in
                    !manifest.assets.contains { $0["characterId"] == id && $0["kind"] == "pose"
                        && $0["action"] == action && $0["view"] == view }
                }
                if !missing.isEmpty {
                    let names = missing.compactMap { id in manifest.characters.first { $0["id"] == id }?["name"] }
                    throw RunnerError(names.joined(separator: "、") + " 没有这个动作角度，请换一个姿态，或使用 AI 选择／整套参考板。")
                }
            }
        }
        let credential = try ImageSupport.requireCredential(
            role: "illustration", message: "人物参考服务尚未配置，请更新后台配置。", context: context)
        let input: [String: JSONValue] = [
            "stage": .string("select"),
            "selection_mode": .string(selectionMode),
            "character_ids": .array(ids.map(JSONValue.string)),
            "random_count": .number(randomCount),
            "reference_mode": .string(referenceMode),
            "action": .string(action),
            "view": .string(view),
            "brief": .string(scene),
        ]
        let run: AlphaRunResult
        do {
            run = try await context.alpha.run(workflowId: credential.workflowId, input: input, credential: credential.credential)
        } catch {
            throw RunnerError("人物参考选择失败：" + runnerMessage(error))
        }
        if run.status != .succeeded {
            throw RunnerError("人物参考选择失败：" + (run.errorMessage ?? run.status.rawValue))
        }
        guard let selected = run.outputs["selected_asset_ids"]?.arrayValue?.compactMap({ $0.stringValue }),
              !selected.isEmpty, selected.count <= 6, Set(selected).count == selected.count else {
            throw RunnerError("人物工作流返回了无效的素材列表。")
        }
        let chosen = try selected.map { try AssetLibraries.illustrationGet($0) }
        let expected = selectionMode == "random" ? Int(randomCount) : ids.count
        if chosen.count != expected || Set(chosen.map(\.characterId)).count != expected
            || chosen.contains(where: { !ids.isEmpty && !ids.contains($0.characterId) }) {
            throw RunnerError("人物工作流返回了不匹配的角色。")
        }
        let expectedKind = referenceMode == "sheet" ? "sheet" : "pose"
        if chosen.contains(where: { $0.kind != expectedKind }) {
            throw RunnerError("人物工作流返回了错误的参考类型。")
        }
        if referenceMode == "manual",
           chosen.contains(where: { $0.action != action || $0.view != view }) {
            throw RunnerError("人物工作流返回了不匹配的动作或角度。")
        }
        // 多人 auto 时合并为一张接触单。
        var merged: AssetLibraries.IllustrationEntry?
        if referenceMode == "auto", chosen.count > 1 {
            let compositeId = AssetLibraries.poseCompositePrefix + selected.joined(separator: "~")
            merged = try AssetLibraries.illustrationGet(compositeId)
            _ = try AssetLibraries.illustrationBytes(compositeId) // 预热合成缓存（源同样在此合成）
        }
        let publicAssets = (merged.map { [$0] } ?? chosen).map(AssetLibraries.illustrationPublicAsset)
        var result: [String: JSONValue] = [
            "ok": .bool(true),
            "workflowId": .string(credential.workflowId),
            "libraryRevision": .string(manifest.revision),
            "reason": run.outputs["reason"]?.stringValue.map(JSONValue.string) ?? .null,
            "assets": .array(publicAssets),
        ]
        if merged != nil {
            result["selectedAssets"] = .array(chosen.map(AssetLibraries.illustrationPublicAsset))
            result["combined"] = .bool(true)
        }
        result["elapsedMs"] = run.elapsedMs.map { JSONValue.number(Double($0)) } ?? .number(0)
        result["requestId"] = run.requestId.map(JSONValue.string) ?? .null
        if run.mock { result["mock"] = .bool(true) }
        // runCharacterReference：附上签名与 referenceContext。
        result["signature"] = .string(signature)
        result["referenceContext"] = .object([
            "brief": .string(scene),
            "selectionReason": run.outputs["reason"]?.stringValue.map(JSONValue.string) ?? .null,
        ])
        return .object(result)
    }
}

private extension Array where Element: Hashable {
    var removingDuplicates: [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}
