import Foundation
import LabsGraphCore

/// 调度器的输入收集（对应 engine.js `collectInputs` 与 realRun.js / workflows.js 的取值逻辑）。
/// 模拟试跑只取本次运行产生的输出；真实运行还可回退到调度器保存的历史输出与节点参数。

/// 一条目标端口的收集结果（按连线顺序，multi 端口有多项）。
struct CollectedPort {
    var port: String
    var items: [PortInput]
}

enum InputProblem: Equatable {
    case blocked          // 执行投影产生的阻断线（上游被旁路/不可用且无解析）
    case missingUpstream  // 上游没有输出或上游出错
}

/// shared/separation.js `separationPortValue`：分离节点的整值按端口切成单层。
func separationPortValue(_ value: JSONValue, _ port: String?) -> JSONValue? {
    guard value["module"]?.stringValue == "image.separate" else { return value }
    guard let candidates = value["candidates"]?.arrayValue,
          let index = candidates.firstIndex(where: { $0["role"]?.stringValue == port }), index >= 0 else { return nil }
    var result = value.objectValue ?? [:]
    result["module"] = .string("image.layer")
    result["candidates"] = .array([candidates[index]])
    let titles = value["titles"]?.arrayValue ?? []
    // JS `value.titles?.[index] || port`：越界、null 与空串都回退端口名。
    let title = titles.indices.contains(index) ? titles[index] : .null
    result["titles"] = .array([title.stringValue.flatMap { $0.isEmpty ? nil : $0 }.map { JSONValue.string($0) } ?? .string(port ?? "")])
    return .object(result)
}

/// shared/creative.js 的设计模式与契约名。
public enum CreativeContract {
    public static func normalizeDesignMode(_ raw: String?) throws -> String {
        guard let raw else { return "general" }
        if raw == "general" || raw == "logo" { return raw }
        throw RunnerError("创意设计模式无效，请选择 general 或 logo。")
    }

    public static func contract(_ mode: String) -> String { mode == "logo" ? "logo-brief-v1" : "refined-brief-v1" }
}

public enum RunnerInputs {

    /// 从节点输出取某端口流出的值（engine.js 取唯一信封值；这里按端口名取，找不到且只有一个端口时回退）。
    public static func portValue(_ output: NodeOutput, sourceHandle: String?) -> JSONValue? {
        if let handle = sourceHandle, let value = output.ports[handle] { return separationPortValue(value, handle) }
        if output.ports.count == 1, let value = output.ports.values.first {
            return separationPortValue(value, sourceHandle)
        }
        // 执行器只给信封值（result）时按它取值：engine.js 的 data.value 不区分端口名。
        if let result = output.result { return separationPortValue(result, sourceHandle) }
        return nil
    }

    /// realRun.js `candidateSource` / assetReferences.js：候选对象 → 平台/历史文件引用。
    /// 原生形状照 docs/19 §3.3 加 `kind: "file"`；url 形态的历史地址与网页版同样解析。
    public static func candidateSource(_ candidate: JSONValue) -> JSONValue {
        var historyId = candidate["historyId"]?.stringValue ?? ""
        var file = candidate["file"]?.stringValue ?? ""
        if let url = candidate["url"]?.stringValue,
           let match = url.range(of: #"/api/history/([A-Za-z0-9_-]+)/([A-Za-z0-9_.-]+)"#, options: .regularExpression) {
            let parts = url[match].split(separator: "/")
            if parts.count >= 4 {
                if historyId.isEmpty { historyId = String(parts[parts.count - 2]) }
                if file.isEmpty { file = String(parts[parts.count - 1]) }
            }
        }
        var ref: [String: JSONValue] = [
            "kind": .string("file"),
            "fileId": .string(candidate["id"]?.stringValue ?? ""),
            "workflowId": .string(candidate["workflowId"]?.stringValue ?? ""),
            "historyId": .string(historyId),
            "file": .string(file),
        ]
        if let provenance = candidate["provenance"] { ref["provenance"] = provenance }
        return .object(ref)
    }

    /// slideStyle.js `selectSlideStyle` / `selectedSlideStyle`：样式节点流向下游的值永远是上游**当前选用**的方案
    /// （`params.selectedDirection`，不可用时取首个成功方案）。运行器缓存的端口值只代表生成当时的选用，
    /// 用户在节点上改选后必须按当前参数重新取（集成修正，2026-12-08，PC07b 开工核对发现）。
    public static func resolveSlideStyle(_ value: JSONValue, output: NodeOutput, upstream: GraphNode) -> JSONValue {
        guard output.resultType == .slideStyle, let result = output.result,
              let candidates = result["candidates"]?.arrayValue else { return value }
        let ok = candidates.filter { $0["ok"] == true }
        let selected = upstream.data.params["selectedDirection"]
        guard let chosen = ok.first(where: { selected != nil && $0["id"] == selected }) ?? ok.first else { return value }
        if chosen["id"] == value["direction"] { return value }
        var next = value.objectValue ?? [:]
        next["direction"] = chosen["id"] ?? ""
        next["spec"] = chosen["spec"] ?? .null
        next["pages"] = chosen["pages"] ?? []
        next["notes"] = chosen["notes"] ?? ""
        return .object(next)
    }

    /// realRun.js `resolveNodeOutputImage` 的候选解析部分：多候选结果按上游节点
    /// `params.selectedCand` 取应流向下游的那一张（真实运行专用，模拟试跑不解析）。
    public static func resolveFlowingImage(_ value: JSONValue, upstream: GraphNode) -> JSONValue {
        guard value["real"]?.boolValue == true,
              let candidates = value["candidates"]?.arrayValue, !candidates.isEmpty else { return value }
        var index = upstream.data.params["selectedCand"]?.doubleValue.map { Int($0) } ?? 0
        if index < 0 || index >= candidates.count { index = 0 }
        let candidate = candidates[index]
        if let url = candidate["url"]?.stringValue, url.hasPrefix("data:image/") {
            return .string(url)
        }
        return candidateSource(candidate)
    }

    /// 真实运行的参数回退（网页版读画布当前状态：output 为空时回退 params.value 与各 Result 缓存）。
    /// 返回 nil 表示没有可回退的数据，调度器按上游缺失处理。
    public static func synthesize(node: GraphNode, registry: NodeRegistry, context: RunContext, nodes: [String: GraphNode], edges: [GraphEdge]) -> NodeOutput? {
        let params = node.data.params
        func done(_ ports: [String: JSONValue]) -> NodeOutput {
            NodeOutput(status: .done, ports: ports, mock: false)
        }
        switch node.data.defId {
        case "io.brief":
            guard let value = params["value"]?.stringValue, !value.isEmpty else { return nil }
            return done(["text": .string(value)])
        case "io.image":
            var value = params["value"]
            if let images = params["images"]?.arrayValue, !images.isEmpty { value = .array(images.map(localReference)) }
            if let value, value != .null, value != .string(""), value != .array([]) {
                return done(["image": localReference(value)])
            }
            return nil
        case "prompt.creative":
            guard let result = params["creativeResult"], result != .null,
                  let prompt = result["m1_prompt"]?.stringValue,
                  MockRunExecutor.validateCreative(node: node, result: result, context: context, nodes: nodes, edges: edges, registry: registry)
            else { return nil }
            return done(["prompt": .string(prompt)])
        case "io.style":
            guard let result = params["styleResult"], result != .null else { return nil }
            return done(["style": result])
        case "io.character":
            guard let result = params["referenceResult"],
                  let assets = result["assets"]?.arrayValue, !assets.isEmpty else { return nil }
            return done(["image": .object([
                "illustrationAssets": .array(assets),
                "referenceContext": result["referenceContext"] ?? .null,
            ])])
        default:
            // lab 类与 M1/M2 等：params.value 存了最近一次真实结果（engine.js 测试节点分支、realRun 的 JSON.parse 回退）。
            guard let raw = params["value"]?.stringValue, !raw.isEmpty,
                  let value = try? JSONValue.parse(Data(raw.utf8)) else { return nil }
            let ports = registry.definition(node.data.defId)?.outputs ?? []
            var out: [String: JSONValue] = [:]
            for port in ports { out[port.name] = value }
            return out.isEmpty ? nil : done(out)
        }
    }

    /// 与 PC09 `LocalNodeExecutor.localReference` 同一规则：本机路径转 local 引用，其余原样。
    static func localReference(_ value: JSONValue) -> JSONValue {
        if let path = value.stringValue {
            if let url = URL(string: path), url.isFileURL {
                return .object(["kind": "local", "path": .string(url.path)])
            }
            if !path.hasPrefix("data:"), !path.contains("://") {
                return .object(["kind": "local", "path": .string(path)])
            }
        }
        return value
    }
}
