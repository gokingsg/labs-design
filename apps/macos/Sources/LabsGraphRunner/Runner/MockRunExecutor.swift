import Foundation
import LabsGraphCore

/// 模拟试跑执行器：逐分支照搬 `src/flow/engine.js` 的 `runNode`（不调用 Alpha）。
/// engine.js 把 io.* 本地节点内联在 runNode 里处理，这里同样内联（PC09 的 `LocalNodeExecutor`
/// 只用于真实运行分派）；其余模块/原子分支按源码注释分节对应。
/// 模拟占位结果一律 `mock = true`；确定性摘要与真实结果回放在源码中不是 mock，照源保留 false。
///
/// 与网页版一致的已知怪癖（照抄不改）：
/// - `io.image` 的「继承上游参考图」分支在网页版永不触发：其 image 口是 multi，
///   `collectInputs` 产出 `{multi, items}` 包装，`.value` 恒为 undefined。模拟试跑里 io.image 只读自身参数。
/// - 非 multi 口多连线时最后一条连线生效（collectInputs 覆盖写）。
/// - `summarize` 的对象键序：Swift 字典无序，按固定键序表近似 JS 插入序（60 字符截断内一致，见对照表）。
public struct MockRunExecutor {
    /// 输入按目标端口分组，保持连线顺序（engine.js 按 edges 顺序聚合）。
    public typealias OrderedInputs = [(port: String, items: [PortInput])]

    public init(delays: Bool) { self.delays = delays }

    let delays: Bool

    public static let mockNote = "本地 mock 占位:仅示意数据流向,不是模型输出。真实执行请导出 alphamate 工作流。"
    public static let deterministicNote = "确定性本地计算,可复现,不依赖模型。"
    /// registry.js 模块的原子组成（SEA_MAP.modules），用于模块 mock 的 notes。
    static let moduleAtoms: [String: [String]] = [
        "M1": ["K1", "G1", "E3"], "M2": ["G1", "G3", "G4", "V4"], "M3": ["E1", "G2", "V3", "E2"],
        "M4": ["K4", "K2", "E1", "E3"], "M5": ["K2", "E2", "E3"], "M6": ["G4", "V1", "E2", "E3"],
        "M7": ["E1", "E4"], "M8": ["V1", "V2", "V4", "E1", "E3"], "M9": ["K3", "K4", "E3"],
        "M2.finish": ["G1", "G3", "G4", "V4"],  // defs['M2.finish'] 继承 M2 的 atoms
    ]
    /// 模块中唯一不含 AI 原子、走确定性摘要的（registry.js `execKind`）。
    static let deterministicModules: Set<String> = ["M7"]

    /// summarize 对象键序表：网页版 JSON.stringify 按对象构造时的插入序；Swift 字典无序，
    /// 用这张表把已知信封形状排成与网页一致的顺序，未知键按字典序殿后（summarize 只取前 60 个 UTF-16 码元）。
    static let summarizeKeyOrder: [String] = [
        "placeholder", "deterministic", "capability", "real", "module", "prompt", "plan",
        "titles", "candidates", "usage", "received", "seed", "inputs",
        "ok", "styleId", "elementIds", "brief", "reason", "missing", "revision", "assets", "signature",
        "illustrationAssets", "referenceContext", "historyId", "workflowId", "projectId",
        "elapsedMs", "requestId", "role", "source", "kind", "at", "url", "id", "name",
        "file", "mime", "size", "provenance",
    ]

    func run(node: GraphNode, def: NodeDefinition, inputs: OrderedInputs, context: RunContext) async -> NodeOutput {
        let params = node.data.params
        // collectInputs 对非 multi 口覆盖写：最后一条连线生效。
        func input(_ port: String) -> PortInput? { inputs.last { $0.port == port }?.items.last }
        func envelope(_ status: RunStatus, _ portType: PortType, _ value: JSONValue?, _ notes: String, mock: Bool = false) -> NodeOutput {
            var ports: [String: JSONValue] = [:]
            for output in def.outputs { ports[output.name] = value }
            return NodeOutput(status: status, ports: ports, notes: notes, mock: mock,
                              result: value, resultType: portType)
        }

        if def.id == "design.presentation" || def.id == "design.palette" {
            return err("请使用节点内的生成按钮；本地 mock 运行不会调用 PPT 或取色。")
        }
        if def.id == "design.rationale" {
            return err("请在英文设计说明节点上生成或复制说明。")
        }

        // 输入节点（kind input）。
        if def.kind == "input" {
            switch def.id {
            case "prompt.creative":
                let brief = input("brief")?.value.stringValue ?? params["brief"]?.stringValue ?? ""
                let refsValue = input("refs")?.value
                let refsImages: [JSONValue]
                if let text = refsValue?.stringValue { refsImages = [.string(text)] }
                else if let array = refsValue?.arrayValue { refsImages = array }
                else { refsImages = [] }
                let images = (params["images"]?.arrayValue ?? []) + refsImages
                guard let result = params["creativeResult"], result != .null else {
                    return err("请先在 Prompt 创意节点探索创意。")
                }
                guard let signature = Self.creativeSignatureOrError(brief: brief, params: params, images: images, sources: [], projectId: context.projectId) else {
                    return err("执行异常:创意设计模式无效，请选择 general 或 logo。")
                }
                guard result["signature"]?.stringValue == signature,
                      let prompt = result["m1_prompt"]?.stringValue
                else {
                    return err("请先在 Prompt 创意节点探索创意。")
                }
                return envelope(.done, .text, .string(prompt), "已探索的创意提示词。")
            case "io.style":
                if let result = params["styleResult"], result != .null {
                    return envelope(.done, .config, result, "风格规范与元素参考。")
                }
                return err("请先准备风格参考；真实生成时会自动检索。")
            case "io.character":
                if let reference = params["referenceResult"],
                   let assets = reference["assets"]?.arrayValue, !assets.isEmpty {
                    let value: JSONValue = .object([
                        "illustrationAssets": .array(assets),
                        "referenceContext": reference["referenceContext"] ?? .null,
                    ])
                    return envelope(.done, .image, value, "已选择的人物参考与创作需求。")
                }
                return err("请先在人物节点生成参考。")
            default:
                break
            }
            // 通用读取（io.brief / io.image / io.config / io.file）。
            // 网页版 io.image 的「继承上游参考图」分支因 multi 包装恒不触发，这里同样只读参数。
            var value: JSONValue? = {
                guard let raw = params["value"], raw != .null, raw != .string("") else { return nil }
                return raw
            }()
            if def.param?.multi == true {
                let images = params["images"]?.arrayValue ?? []
                if !images.isEmpty { value = .array(images) }  // 兼容旧存档的单图 value
                if case .array(let items)? = value, items.isEmpty { value = nil }
            }
            guard let value else {
                return err("输入节点未填写内容。")
            }
            return envelope(.done, def.outputs.first?.type ?? .any, value, "用户提供的输入。")
        }

        // 输出节点：收集上游结果。
        if def.kind == "output" {
            guard let incoming = input("result") else {
                return err("输出节点没有连入任何结果。")
            }
            return envelope(.done, .any, incoming.value, "最终结果(来源:" + incoming.sourceNode + ")。")
        }

        // 历史恢复节点回放已存素材，不以 mock 顶替。
        if params["restoredFrom"] != nil, let raw = params["value"]?.stringValue,
           ["M1", "M2"].contains(def.id),
           let value = try? JSONValue.parse(Data(raw.utf8)),
           value["real"]?.boolValue == true, value["candidates"]?.arrayValue?.isEmpty == false {
            return envelope(.review, .image, value, "历史存档结果（未重新生成）。")
        }

        // 测试节点（lab）与 fusion/separate/vectorize/slideStyle/slideStyleAuto：回放最近一次真实结果。
        if def.kind == "lab" || ["image.fusion", "image.separate", "image.vectorize", "design.slideStyle", "design.slideStyleAuto"].contains(def.id) {
            guard let raw = params["value"], raw != .null, raw != .string("") else {
                return err("测试节点还没有真实执行结果(先在节点上运行一次「生成预览 / 精修」)。")
            }
            var value = raw
            if let text = raw.stringValue, let parsed = try? JSONValue.parse(Data(text.utf8)),
               parsed.objectValue != nil {
                value = parsed
            }
            let outType = def.outputs.first?.type ?? .image
            return envelope(.done, outType, value, "测试节点最近一次 alphamate 真实生成结果。")
        }

        // 必填输入检查（模块与原子节点共用；内部原子定义无端口时跳过）。
        let missing = def.inputs.filter { spec in !spec.optional && !inputs.contains(where: { $0.port == spec.name }) }
        if !missing.isEmpty {
            return err("缺少必填输入:" + missing.map(\.name).joined(separator: ", "))
        }
        // 源码此处还有一道「上游节点未成功」检查；与 runNode 顶部的检查条件相同，恒不可达，照源省略。

        // 模块节点：含 AI 的 mock 占位（需复核）；纯工程模块做确定性摘要。
        if def.kind == "module" {
            let multiPorts = Set(def.inputs.filter(\.multi).map(\.name))
            var received: [(String, JSONValue)] = []
            for entry in inputs {
                if multiPorts.contains(entry.port) {
                    received.append((entry.port, .string("[\(entry.items.count) 项多路输入]")))
                } else {
                    received.append((entry.port, .string(Self.summarize(entry.items.last?.value))))
                }
            }
            let atoms = (Self.moduleAtoms[def.id] ?? []).joined(separator: " → ")
            let receivedObject = JSONValue.object(Dictionary(uniqueKeysWithValues: received))
            if !Self.deterministicModules.contains(def.id) {
                await sleep(300 + Int(JSStringify.hashString(node.id) % 500))
                let value: JSONValue = .object([
                    "placeholder": .bool(true), "module": .string(def.id), "received": receivedObject,
                ])
                return envelope(.review, def.outputs.first?.type ?? .any, value,
                                "本地 mock 占位:模块内部由 \(atoms) 执行,含 AI 能力,需复核;真实执行由 alphamate 工作流承担。",
                                mock: true)
            }
            await sleep(120)
            let value: JSONValue = .object([
                "deterministic": .bool(true), "module": .string(def.id), "received": receivedObject,
            ])
            return envelope(.done, def.outputs.first?.type ?? .any, value,
                            "确定性本地计算(内部:\(atoms)),可复现,不依赖模型。")
        }

        // 内部原子节点（正常不出现在画布；保留以兼容旧存档）。
        if def.kind == "deterministic" {
            var statsPairs: [(String, JSONValue)] = []
            var statsObject: [String: JSONValue] = [:]
            for entry in inputs {
                let inputValue = entry.items.last?.value
                let stat: JSONValue
                if let text = inputValue?.stringValue {
                    stat = .object(["chars": .number(Double(text.utf16.count))])
                } else {
                    // JS `(v && v.portType) || typeof v`
                    stat = .object(["type": .string(inputValue?["portType"]?.stringValue ?? Self.jsTypeName(inputValue))])
                }
                statsPairs.append((entry.port, stat))
                statsObject[entry.port] = stat
            }
            let statsText = "{" + statsPairs.map { JSStringify.quoted($0.0) + ":" + JSStringify.stringify($0.1, keyOrder: ["chars", "type"]) }.joined(separator: ",") + "}"
            let seed = JSStringify.hashString(node.id + statsText)
            await sleep(80)
            let value: JSONValue = .object([
                "deterministic": .bool(true), "seed": .number(Double(seed)), "inputs": .object(statsObject),
            ])
            return envelope(.done, def.outputs.first?.type ?? .any, value, Self.deterministicNote)
        }

        // AI 原子节点（旧存档兼容）：mock 占位。
        await sleep(200 + Int(JSStringify.hashString(node.id) % 400))
        var received: [(String, JSONValue)] = []
        for entry in inputs { received.append((entry.port, .string(Self.summarize(entry.items.last?.value)))) }
        let value: JSONValue = .object([
            "placeholder": .bool(true), "capability": .string(def.id),
            "received": .object(Dictionary(uniqueKeysWithValues: received)),
        ])
        return envelope(.review, def.outputs.first?.type ?? .any, value, Self.mockNote, mock: true)
    }

    private func err(_ text: String) -> NodeOutput { NodeOutput(status: .error, notes: text, mock: false) }

    private func sleep(_ ms: Int) async {
        guard delays, ms > 0 else { return }
        try? await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
    }

    /// engine.js `summarize`。
    public static func summarize(_ value: JSONValue?) -> String {
        guard let value, value != .null else { return "∅" }
        if case .array(let items) = value { return "[\(items.count) 项]" }
        if let text = value.stringValue {
            return text.utf16.count > 60 ? JSStringify.sliceUTF16(text, 60) + "…" : text
        }
        if let placeholder = value["placeholder"], placeholder != .null, placeholder != .bool(false) {
            return "[" + (value["portType"]?.stringValue ?? "data") + " 占位]"
        }
        if case .object = value {
            let text = JSStringify.stringify(value, keyOrder: summarizeKeyOrder)
            return text.utf16.count > 60 ? JSStringify.sliceUTF16(text, 60) + "…" : text
        }
        if case .number(let number) = value { return JSStringify.number(number) }
        if let bool = value.boolValue { return bool ? "true" : "false" }
        return "∅"
    }

    static func jsTypeName(_ value: JSONValue?) -> String {
        guard let value else { return "undefined" }
        switch value {
        case .null: return "object"
        case .bool: return "boolean"
        case .number: return "number"
        case .string: return "string"
        case .array, .object: return "object"
        }
    }

    // MARK: - Prompt 创意签名（shared/creative.js + creativeReferences.js）

    /// shared/creative.js `creativeCacheSignature`；designMode 非法时返回 nil（调用方按源抛错）。
    public static func creativeSignatureOrError(brief: String, params: [String: JSONValue], images: [JSONValue], sources: [JSONValue], projectId: String) -> String? {
        let mode = params["designMode"]?.stringValue ?? "general"
        guard mode == "general" || mode == "logo" else { return nil }
        let contract = mode == "logo" ? "logo-brief-v1" : "refined-brief-v1"
        let references = JSStringify.referenceKey(JSStringify.object([("images", .array(images)), ("sources", .array(sources))]))
        return JSStringify.object([
            ("contract", .string(contract)),
            ("projectId", .string(projectId)),
            ("brief", .string(brief)),
            ("variationKey", .string(params["variationKey"]?.stringValue ?? "")),
            ("references", .string(references)),
        ])
    }

    /// realRun.js Prompt 创意分支的签名校验（从文档状态计算；参数回退与真实运行共用）。
    public static func validateCreative(node: GraphNode, result: JSONValue, context: RunContext,
                                 nodes: [String: GraphNode], edges: [GraphEdge], registry: NodeRegistry) -> Bool {
        let params = node.data.params
        let briefEdges = edges.filter { $0.target == node.id && $0.targetHandle == "brief" }
        guard briefEdges.count <= 1 else { return false }
        var brief = params["brief"]?.stringValue ?? ""
        if let edge = briefEdges.first, let source = nodes[edge.source] {
            guard source.data.defId == "io.brief" else { return false }
            brief = source.data.params["value"]?.stringValue ?? ""
        }
        var images = params["images"]?.arrayValue ?? []
        for edge in edges where edge.target == node.id && edge.targetHandle == "refs" {
            guard let source = nodes[edge.source],
                  let output = RunnerInputs.synthesize(node: source, registry: registry, context: context, nodes: nodes, edges: edges),
                  let value = RunnerInputs.portValue(output, sourceHandle: edge.sourceHandle) else { continue }
            if let text = value.stringValue { images.append(.string(text)) }
            else if let array = value.arrayValue { images.append(contentsOf: array) }
        }
        guard let signature = creativeSignatureOrError(brief: brief, params: params, images: images, sources: [], projectId: context.projectId) else { return false }
        return result["signature"]?.stringValue == signature
    }
}
