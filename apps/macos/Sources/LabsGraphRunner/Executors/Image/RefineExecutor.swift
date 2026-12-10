import Foundation
import LabsAlpha
import LabsGraphCore

/// M2 · 视觉精修 / 终稿 · 细节强化（`src/flow/realRun.js runM2Live` + `server/index.js executeRefine`）。
/// 覆盖三种模式：普通精修、风格精修（style_refine）、参考创作（character_create）。
public struct RefineExecutor: GraphNodeExecutor {
    /// shared/refinement.js FINAL_POLISH_PROMPT。
    static let finalPolishPrompt = "修复细节错误，强化质感风格"

    public init() {}

    public func run(node: GraphNode, inputs: [String: [PortInput]], graph: ExecutorGraph,
                    context: RunContext) async throws -> (output: NodeOutput, paramPatch: [String: JSONValue?]) {
        let credential = try ImageSupport.requireCredential(
            role: "refine", message: "请在「Alpha 接入」登录 Alpha，或导入此工作流的授权配置。", context: context)
        let params = node.data.params
        let defId = node.data.defId
        let isFinish = defId == "M2.finish"

        // characterInputs：image 口上游可见的人物节点。
        let characterSources = Self.characterInputs(target: node, graph: graph)
        let styleEdge = graph.edgesInto(node.id, port: "style").first
        let hasStyleNode = styleEdge?.source.flatMap { graph.node($0) }?.data.defId == "io.style"
        let creative = (!characterSources.isEmpty || hasStyleNode) && !isFinish
            && params["referenceBehavior"]?.stringValue != "refine"
        let base = FlowGathering.upstreamImage(target: node, port: "image", graph: graph)
        if base == nil, !creative {
            throw RunnerError("没有可用底图:连接参考图节点,或先真实试跑 M1 并在候选上点「选用」。")
        }
        // 指令：finish 用固定语；连线文本优先；否则节点参数。
        var instruction = isFinish ? Self.finalPolishPrompt : ""
        if !isFinish {
            let wired = graph.edgesInto(node.id, port: "instruction").first?.source
                .flatMap { graph.node($0) }?.data.params["value"]?.stringValue
            if let wired, !JSStringify.trim(wired).isEmpty {
                instruction = JSStringify.trim(wired)
            } else {
                instruction = JSStringify.trim(params["instruction"]?.stringValue ?? "")
            }
        }
        instruction = ExtraInputs(inputs).appending(to: instruction)
        // 继承场景：人物 brief + 风格场景（styleBrief 在风格节点上算）。
        var briefParts = characterSources.map { $0.brief }.filter { !$0.isEmpty }
        if hasStyleNode, let styleNode = styleEdge?.source.flatMap({ graph.node($0) }) {
            let scene = FlowGathering.styleBrief(styleNode, graph: graph, fallback: "")
            if !scene.isEmpty { briefParts.append(scene) }
        }
        let inheritedBrief = briefParts.joined(separator: "\n\n")
        if instruction.isEmpty, !(creative && !inheritedBrief.isEmpty) {
            throw RunnerError("没有修改指令:请在节点上输入,或连一个文本节点到 instruction 口。")
        }

        // 底图（data URL 或平台/历史引用）。
        var imageValue: JSONValue?
        var sourceValue: JSONValue?
        if !creative, let base {
            if base.isDataURL { imageValue = base.value } else { sourceValue = base.value }
        }
        var referenceContext: [String: JSONValue]?
        var illustrationIds: [String] = []
        if creative {
            // prepareCharacterInputs：跑/取人物选择并合并 brief。
            var reasons: [String] = []
            for source in characterSources {
                let referenceResult = try await FlowGathering.characterReference(
                    node: source.node, graph: graph, fallbackBrief: inheritedBrief, context: context)
                illustrationIds += referenceResult["assets"]?.arrayValue?.compactMap { $0["id"]?.stringValue } ?? []
                if let reason = referenceResult["reason"]?.stringValue, !reason.isEmpty { reasons.append(reason) }
            }
            illustrationIds = illustrationIds.removingDuplicates
            if illustrationIds.count > 6 { throw RunnerError("人物参考最多 6 张。") }
            referenceContext = [
                "brief": .string(characterSources.map { $0.brief }.filter { !$0.isEmpty }.removingDuplicates.joined(separator: "\n\n")),
                "selectionReason": .string(reasons.joined(separator: "\n")),
            ]
        }
        // 风格：预算 = 6 − 人物 − 底图；人物来源为空且有底图时保留底图。
        var style: JSONValue?
        if hasStyleNode {
            if characterSources.isEmpty, let base {
                if base.isDataURL { imageValue = base.value } else { sourceValue = base.value }
            }
            let styleScene = [inheritedBrief, instruction].filter { !$0.isEmpty }.joined(separator: "\n\n")
            style = try await FlowGathering.styleInput(target: node, graph: graph, brief: styleScene,
                                                       budget: 6 - illustrationIds.count - (sourceValue != nil || imageValue != nil ? 1 : 0),
                                                       context: context)
            var paragraphs: [String] = []
            if let existing = referenceContext?["brief"]?.stringValue { paragraphs.append(existing) }
            if let styleBrief = style?["brief"]?.stringValue { paragraphs.append(styleBrief) }
            let merged = paragraphs.flatMap { $0.components(separatedBy: "\n\n") }
                .filter { !$0.isEmpty }.removingDuplicates.joined(separator: "\n\n")
            if referenceContext != nil {
                referenceContext?["brief"] = .string(merged)
            } else {
                referenceContext = ["brief": .string(merged)]
            }
        }

        // ---- server/index.js executeRefine ----
        let resolvedStyle = try AssetLibraries.resolveStyle(style)
        let historyRoot = context.historyDirectory
        let source = sourceValue
        let result: GenerateExecutionResult
        let characterRequest: JSONValue?
        let titles: [String]
        let metaBrief: String
        let metaInstruction: String

        if creative {
            // referenceMode: character_create
            guard credential.unified else {
                throw RunnerError("人物创作需要统一生成与精修工作流，请更新后台配置。")
            }
            let baseCount = (sourceValue != nil || imageValue != nil) ? 1 : 0
            let styleCount = resolvedStyle?["elementIds"]?.arrayValue?.count ?? 0
            if (illustrationIds.isEmpty && resolvedStyle == nil) || illustrationIds.count + styleCount + baseCount > 6 {
                throw RunnerError("请选择 1–6 张人物参考图。")
            }
            let createBrief = JSStringify.trim(referenceContext?["brief"]?.stringValue
                ?? resolvedStyle?["brief"]?.stringValue ?? "")
            let createInstruction = JSStringify.trim(instruction)
            if createBrief.isEmpty, createInstruction.isEmpty {
                throw RunnerError("请在最初的 prompt 或 M2 中填写创作需求。")
            }
            if createBrief.utf16.count > 4000 || createInstruction.utf16.count > 2000 {
                throw RunnerError("原始需求最多 4000 字，补充要求最多 2000 字。")
            }
            let metadata: [JSONValue] = try illustrationIds.map { id in
                let asset = try AssetLibraries.illustrationGet(id)
                // 与源一致：缺失字段不进 JSON（JSON.stringify 丢弃 undefined）。
                var entry: [String: JSONValue] = ["name": .string(asset.name)]
                if !asset.action.isEmpty { entry["action"] = .string(asset.action) }
                if !asset.view.isEmpty { entry["view"] = .string(asset.view) }
                if !asset.kind.isEmpty { entry["kind"] = .string(asset.kind) }
                if let members = asset.members {
                    entry["characters"] = .array(members.map { member in
                        var item: [String: JSONValue] = ["name": .string(member["name"])]
                        if let action = member.fields["action"] { item["action"] = action }
                        if let view = member.fields["view"] { item["view"] = view }
                        return .object(item)
                    })
                    entry["layout"] = .string("Separate labeled cells show different people; use each person once, do not reproduce labels or the grid.")
                }
                return .object(entry)
            }
            var refs: [String] = []
            try context.cancellation.throwIfCancelled()
            for id in illustrationIds {
                refs.append(try await ImageSupport.upload(try AssetLibraries.illustrationBytes(id), credential: credential, context: context))
            }
            for id in resolvedStyle?["elementIds"]?.arrayValue?.compactMap({ $0.stringValue }) ?? [] {
                refs.append(try await ImageSupport.upload(try AssetLibraries.styleBytes(id), credential: credential, context: context))
            }
            if let baseValue = imageValue ?? sourceValue {
                let bytes = try await ImageSupport.imageData(baseValue, context: context)
                refs.append(try await ImageSupport.upload(bytes, credential: credential, context: context))
            }
            let characterContext: [String: JSONValue] = [
                "characters": .array(metadata),
                "style": resolvedStyle ?? .null,
                "baseReference": .bool(baseCount == 1),
                "referenceOrder": .string("character images, then element images, then optional base composition image"),
                "selectionReason": .string(JSStringify.sliceUTF16(referenceContext?["selectionReason"]?.stringValue ?? "", 1500)),
            ]
            let genInput: [String: JSONValue] = [
                "mode": .string("character_create"),
                "brief": .string(createBrief),
                "instruction": .string(createInstruction),
                "refs": .array(refs.map(JSONValue.string)),
                "character_context": .string(JSStringify.stringify(.object(characterContext))),
            ]
            characterRequest = .object(genInput)
            metaBrief = createBrief.isEmpty ? createInstruction : createBrief
            metaInstruction = createInstruction
            titles = ["参考创作结果"]
            var run = try await Self.runRefine(genInput, credential: credential, context: context)
            if run.candidates.isEmpty { throw RunnerError("人物创作未返回图片。") }
            run.candidates = Self.tag(run.candidates, source: source, instruction: createInstruction,
                                      newBrief: createBrief, prompt: run.prompt, historyRoot: historyRoot)
            result = run
        } else {
            characterRequest = nil
            // 普通精修 / 风格精修。
            if instruction.isEmpty { throw RunnerError("修改指令不能为空") }
            if instruction.utf16.count > 2000 { throw RunnerError("修改指令过长(上限 2000 字)") }
            if imageValue == nil, sourceValue == nil {
                throw RunnerError("缺少底图：需要平台素材引用或上传图片。")
            }
            if resolvedStyle != nil, !credential.unified {
                throw RunnerError("风格强化需要统一生成工作流，请更新后台。")
            }
            if let elements = resolvedStyle?["elementIds"]?.arrayValue, elements.count > 5 {
                throw RunnerError("终稿底图占用1张参考名额，元素最多5张。")
            }
            var styleRefs: [String] = []
            try context.cancellation.throwIfCancelled()
            for id in resolvedStyle?["elementIds"]?.arrayValue?.compactMap({ $0.stringValue }) ?? [] {
                styleRefs.append(try await ImageSupport.upload(try AssetLibraries.styleBytes(id), credential: credential, context: context))
            }
            // 素材继承：同源工作流的平台文件直接引用，过期时回源存档重传。
            let sourceObject = sourceValue?.objectValue
            var inherited = credential.unified
                && sourceObject?["workflowId"]?.stringValue == credential.workflowId
                && (sourceObject?["fileId"]?.stringValue ?? "").range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil
            var imageRef: String
            if inherited, let fileId = sourceObject?["fileId"]?.stringValue {
                imageRef = fileId
            } else {
                let bytes = try await ImageSupport.imageData(imageValue ?? sourceValue ?? .null, context: context)
                imageRef = try await ImageSupport.upload(bytes, credential: credential, context: context)
            }
            var genInput: [String: JSONValue] = [:]
            if credential.unified { genInput["mode"] = .string("refine") }
            genInput["image"] = .string(imageRef)
            genInput["instruction"] = .string(instruction)
            if let resolvedStyle {
                genInput["refs"] = .array(styleRefs.map(JSONValue.string))
                genInput["character_context"] = .string(JSStringify.stringify(.object([
                    "style": resolvedStyle,
                    "referenceRole": .string("The image input is the original to enhance. Additional refs are style examples only; preserve the original layout, identities, object count and text. Do not insert reference objects."),
                ])))
            }
            let run: GenerateExecutionResult
            do {
                run = try await Self.runRefine(genInput, credential: credential, context: context)
            } catch {
                // 平台文件过期：用本地存档重传后重试一次（executeRefine 的回退分支）。
                guard inherited, let sourceValue,
                      runnerMessage(error).range(of: #"FILE_EXPIRED|FILE_NOT_PRESENT|file.*(expired|missing|not found)"#,
                                                 options: [.regularExpression, .caseInsensitive]) != nil,
                      HistoryArchive.locate(historyId: sourceValue["historyId"]?.stringValue ?? "",
                                            file: sourceValue["file"]?.stringValue ?? "", in: historyRoot) != nil
                else { throw error }
                let bytes = try await ImageSupport.imageData(sourceValue, context: context)
                imageRef = try await ImageSupport.upload(bytes, credential: credential, context: context)
                genInput["image"] = .string(imageRef)
                inherited = false
                run = try await Self.runRefine(genInput, credential: credential, context: context)
            }
            if run.candidates.isEmpty { throw RunnerError("M2 workflow 未返回精修图") }
            var tagged = run
            tagged.candidates = Self.tag(run.candidates, source: source, instruction: instruction,
                                         newBrief: nil, prompt: run.prompt, historyRoot: historyRoot)
            result = tagged
            metaBrief = instruction
            metaInstruction = instruction
            titles = ["精修结果"]
        }

        // 存档（失败降级为平台代理引用）；底图字节取 data URL 或引用。
        let archived = try? await HistoryArchive.archiveRefine(
            source: source, base: imageValue ?? source, brief: metaBrief, instruction: metaInstruction,
            characterRequest: characterRequest,
            illustrationIds: creative ? illustrationIds : nil, style: resolvedStyle,
            prompt: result.prompt, result: result, context: context, credential: credential)
        return Self.finish(defId: defId, result: result, archived: archived,
                           credential: credential, titles: titles, historyRoot: historyRoot)
    }

    // MARK: - runWorkflowM2

    static func runRefine(_ input: [String: JSONValue], credential: ResolvedRole,
                          context: RunContext) async throws -> GenerateExecutionResult {
        try context.cancellation.throwIfCancelled()
        let run = try await context.alpha.run(workflowId: credential.workflowId, input: input, credential: credential.credential)
        if run.status != .succeeded {
            var message = "M2 workflow 状态 " + run.status.rawValue
            if let detail = run.errorMessage, !detail.isEmpty { message += ": " + detail }
            throw RunnerError(message)
        }
        let outputs = run.outputs
        let candidates: [GenerateExecutionResult.Candidate] = (outputs["image"]?.arrayValue ?? []).compactMap { file in
            guard let id = file["id"]?.stringValue else { return nil }
            return .init(id: id, mime: file["mime_type"]?.stringValue ?? "image/png",
                         name: file["file_name"]?.stringValue ?? "",
                         size: file["size"]?.doubleValue.map(Int.init), workflowId: nil)
        }
        // server/index.js executeRefine 的解析：prompt 取平台 outputs.prompt（多数工作流不返回，为空）。
        return GenerateExecutionResult(workflowId: credential.workflowId, titles: [],
                                       plan: .null, prompt: outputs["prompt"]?.stringValue ?? "",
                                       candidates: candidates,
                                       elapsedMs: run.elapsedMs.map(Double.init),
                                       usage: nil, requestId: run.requestId, mock: run.mock)
    }

    /// tagRefined：给候选补 provenance（shared/refinement.js）。
    static func tag(_ candidates: [GenerateExecutionResult.Candidate], source: JSONValue?,
                    instruction: String, newBrief: String?, prompt: String,
                    historyRoot: URL) -> [GenerateExecutionResult.Candidate] {
        let tagged = HistoryArchive.tagRefined(candidates.map { $0.json }, source: source,
                                               instruction: instruction, newBrief: newBrief,
                                               prompt: prompt, historyRoot: historyRoot)
        return zip(candidates, tagged).map { candidate, json in
            var candidate = candidate
            candidate.provenance = json["provenance"]
            return candidate
        }
    }

    // MARK: - 结果整理（runM2Live 的 value/patch/output）

    private static func finish(defId: String, result: GenerateExecutionResult,
                               archived: JSONValue?, credential: ResolvedRole,
                               titles: [String], historyRoot: URL) -> (output: NodeOutput, paramPatch: [String: JSONValue?]) {
        let valueCandidates: [JSONValue]
        let valueTitles: [String]
        if let archived {
            let item = HistoryArchive.itemToJSON(archived, historyRoot: historyRoot)
            valueCandidates = item["candidates"]?.arrayValue ?? []
            valueTitles = item["titles"]?.arrayValue?.compactMap { $0.stringValue } ?? titles
        } else {
            valueCandidates = result.candidates.map { candidate in
                var object = candidate.json.objectValue ?? [:]
                object["workflowId"] = .string(credential.workflowId)
                object["proxyUrl"] = .bool(true)
                object["m2"] = .bool(true)
                object["url"] = .string("/api/file/" + candidate.id + "?m2=1&workflowId=" + credential.workflowId)
                return .object(object)
            }
            valueTitles = titles
        }
        let value: JSONValue = .object([
            "real": .bool(true),
            "module": .string(defId),
            "prompt": .string(result.prompt),
            "plan": .string(result.prompt),
            "titles": .array(valueTitles.map(JSONValue.string)),
            "candidates": .array(valueCandidates),
            "usage": .null,
        ])
        let seconds = Int(((result.elapsedMs ?? 0) / 1000).rounded())
        let output = NodeOutput(status: .done,
                                notes: "alphamate workflow \(credential.workflowId) · \(seconds)s",
                                mock: result.mock,
                                durationMs: Int(result.elapsedMs ?? 0),
                                result: value, resultType: .image)
        let patch: [String: JSONValue?] = ["value": .string(JSStringify.stringify(value))]
        return (output, patch)
    }

    // MARK: - illustrations.js characterInputs

    struct CharacterSource {
        var node: GraphNode
        var brief: String
    }

    /// illustrations.js characterInputs：沿 image 口上游（含 io.image 中继）收集人物节点及其场景 brief。
    static func characterInputs(target node: GraphNode, graph: ExecutorGraph) -> [CharacterSource] {
        var found: [CharacterSource] = []
        var seen: Set<String> = []
        func visit(_ id: String) {
            if seen.contains(id) { return }
            seen.insert(id)
            guard let current = graph.node(id) else { return }
            if current.data.defId == "io.character" {
                let wired = graph.edgesInto(id, port: "brief").first?.source
                    .flatMap { graph.node($0) }?.data.params["value"]?.stringValue
                let brief = [wired, current.data.params["brief"]?.stringValue]
                    .compactMap { $0 }.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    .joined(separator: "\n\n")
                found.append(CharacterSource(node: current, brief: brief))
                return
            }
            if current.data.defId == "io.image" {
                for edge in graph.edgesInto(id, port: "image") {
                    if let source = edge.source { visit(source) }
                }
            }
        }
        for edge in graph.edgesInto(node.id, port: "image") {
            if let source = edge.source { visit(source) }
        }
        return found
    }
}

private extension Array where Element: Hashable {
    var removingDuplicates: [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}
