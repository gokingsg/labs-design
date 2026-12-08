import Foundation
import LabsAlpha
import LabsGraphCore

/// 输入 · 插画风格（`src/flow/styles.js runStyleReference` + `server/styles.js` 的 select）。
/// 选择结果写回 params.styleResult（带签名）；M1/M2 在收集阶段也会内联调用 select。
public struct StyleExecutor: GraphNodeExecutor {
    public init() {}

    public func run(node: GraphNode, inputs: [String: [PortInput]], graph: ExecutorGraph,
                    context: RunContext) async throws -> (output: NodeOutput, paramPatch: [String: JSONValue?]) {
        let params = node.data.params
        let scene = FlowGathering.styleBrief(node, graph: graph, fallback: "")
        let result = try await Self.cachedOrSelect(params: params, scene: scene, budget: 6, context: context)
        let output = NodeOutput(status: .done,
                                notes: result["reason"]?.stringValue,
                                mock: result["mock"]?.boolValue == true,
                                durationMs: Int(result["elapsedMs"]?.doubleValue ?? 0),
                                result: result, resultType: .config)
        return (output, ["styleResult": result])
    }

    /// runStyleReference 的签名（JSON.stringify 顺序敏感）。
    public static func signature(params: [String: JSONValue], scene: String, budget: Int,
                                 projectId: String, revision: String) -> String {
        JSStringify.stringify(.object([
            "projectId": .string(projectId),
            "mode": .string(params["mode"]?.stringValue ?? "auto"),
            "limit": params["limit"] ?? .number(3),
            "elementIds": params["elementIds"] ?? .array([]),
            "scene": .string(scene),
            "budget": .number(Double(budget)),
            "revision": .string(revision),
        ]))
    }

    /// 命中缓存返回 params.styleResult，否则调用选择服务并附上签名。
    public static func cachedOrSelect(params: [String: JSONValue], scene: String, budget: Int,
                                      context: RunContext) async throws -> JSONValue {
        let revision = (try? AssetLibraries.styleManifest().revision) ?? ""
        let signature = signature(params: params, scene: scene, budget: budget,
                                  projectId: context.projectId, revision: revision)
        if params["styleResult"]?["signature"]?.stringValue == signature,
           let cached = params["styleResult"] {
            return cached
        }
        var result = try await select(params: params, scene: scene, budget: budget, context: context).objectValue ?? [:]
        result["signature"] = .string(signature)
        return .object(result)
    }

    /// server/styles.js select（callWorkflow 的输入为 {brief, limit, catalog_json}）。
    public static func select(params: [String: JSONValue], scene: String, budget: Int,
                              context: RunContext) async throws -> JSONValue {
        let mode = params["mode"]?.stringValue ?? "auto"
        let limitRaw = params["limit"]?.doubleValue ?? 3
        let brief = JSStringify.trim(scene)
        guard ["auto", "manual", "rules"].contains(mode) else { throw RunnerError("元素选择方式无效。") }
        guard limitRaw == limitRaw.rounded(), limitRaw >= 1, limitRaw <= 6,
              budget >= 0, budget <= 6 else { throw RunnerError("元素数量须在1–6之间。") }
        if brief.utf16.count > 4000 { throw RunnerError("需求不能超过4000字。") }
        let limit = min(Int(limitRaw), budget)
        var ids: [String] = []
        var reason = "仅传入风格规范。"
        var missing = ""
        var mock = false
        switch mode {
        case "manual":
            guard let elementIds = params["elementIds"]?.arrayValue else { throw RunnerError("请选择元素。") }
            ids = elementIds.compactMap { $0.stringValue }.removingDuplicates
            for id in ids { _ = try AssetLibraries.styleAsset(id) }
            if ids.count > limit { throw RunnerError("手选元素超过剩余参考图名额，请减少元素或人物。") }
            reason = "使用手动选择的元素作为造型参考。"
        case "auto" where budget > 0:
            if brief.isEmpty { throw RunnerError("请连接 prompt 或填写场景需求，以便 AI 检索元素。") }
            let credential = try ImageSupport.requireCredential(
                role: "style", message: "风格检索服务尚未配置，请重新打开新版应用。", context: context)
            let input: [String: JSONValue] = [
                "brief": .string(brief),
                "limit": .number(Double(limit)),
                "catalog_json": .string(try AssetLibraries.styleCatalogJSON()),
            ]
            let run: AlphaRunResult
            do {
                run = try await context.alpha.run(workflowId: credential.workflowId, input: input, credential: credential.credential)
            } catch {
                throw RunnerError("元素检索失败：" + runnerMessage(error))
            }
            if run.status != .succeeded {
                throw RunnerError("元素检索失败：" + (run.errorMessage ?? run.status.rawValue))
            }
            mock = run.mock
            guard let text = run.outputs["selection_json"]?.stringValue,
                  let parsed = try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)),
                  let selected = parsed.arrayValue else {
                throw RunnerError("元素检索返回格式错误。")
            }
            ids = selected.compactMap { $0.stringValue }
            let manifest = try AssetLibraries.styleManifest()
            if ids.count > limit || Set(ids).count != ids.count
                || ids.contains(where: { id in !manifest.assets.contains(where: { $0["id"] == id }) }) {
                throw RunnerError("元素检索返回了无效素材。")
            }
            reason = run.outputs["reason"]?.stringValue ?? ""
            missing = run.outputs["missing"]?.stringValue ?? ""
        case "auto":
            reason = "人物或其他参考图已占满6张，本次仅传入风格规范。"
        default:
            break
        }
        let manifest = try AssetLibraries.styleManifest()
        var result: [String: JSONValue] = [
            "ok": .bool(true),
            "styleId": .string(manifest.id),
            "elementIds": .array(ids.map(JSONValue.string)),
            "brief": .string(brief),
            "reason": .string(reason),
            "missing": .string(missing),
            "revision": .string(manifest.revision),
            "assets": .array(ids.compactMap { id in
                (try? AssetLibraries.styleAsset(id)).map { AssetLibraries.stylePublicAsset($0) }
            }),
        ]
        if mock { result["mock"] = .bool(true) }
        return .object(result)
    }
}

private extension Array where Element: Hashable {
    var removingDuplicates: [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}
