import Foundation
import LabsAlpha
import LabsGraphCore

/// 历史存档（server/index.js `archiveRun` / `archiveRunM2` / `resolveProvenance` / `historyFile`
/// 与 separation/fusion/vectorize 的内联存档）。原生端写出的目录结构与字段与源一致，
/// 支持新旧互读；meta.json 用 UTF-8 JSON（键序不影响解析）。
public enum HistoryArchive {

    // MARK: 路径与命名

    /// server/index.js historyFile 的名字校验。
    public static func locate(historyId: String, file: String, in root: URL) -> URL? {
        guard historyId.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil,
              file.range(of: #"^[A-Za-z0-9][A-Za-z0-9_.-]*$"#, options: .regularExpression) != nil
        else { return nil }
        let url = root.appendingPathComponent(historyId, isDirectory: true).appendingPathComponent(file)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// runId = ISO 时间戳（替换 : . 为 -）+ '-' + base36 随机。
    /// archiveRun/archiveRunM2 取时间戳前 19 位 + 4 位随机；separation/fusion 用完整时间戳 + 6 位随机。
    public static func makeRunId(truncated: Bool, date: Date = Date(), random: () -> Double = { Double.random(in: 0..<1) }) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var stamp = formatter.string(from: date)
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: ".", with: "-")
        if truncated { stamp = String(stamp.prefix(19)) }
        let length = truncated ? 4 : 6
        var suffix = ""
        for _ in 0..<length {
            let digit = Int(random() * 36)
            suffix.append(String(digit, radix: 36))
        }
        return stamp + "-" + suffix
    }

    static func isoNow(_ date: Date = Date()) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    // MARK: 写入

    /// archiveRun：下载全部候选 + 写 refs + meta.json。任一候选下载失败则整体抛错（调用方降级为代理引用）。
    public static func archiveGenerate(brief: String, count: Int, refImages: [ImageBytes], result: GenerateExecutionResult,
                                       style: JSONValue?, context: RunContext,
                                       credential: ResolvedRole) async throws -> JSONValue {
        let runId = makeRunId(truncated: true)
        let dir = context.historyDirectory.appendingPathComponent(runId, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var candidates: [JSONValue] = []
        for (index, candidate) in result.candidates.enumerated() {
            let (data, mime) = try await context.alpha.download(fileId: candidate.id, workflowId: result.workflowId,
                                                                credential: credential.credential)
            let file = "cand-\(index + 1)" + ImageSupport.mimeExt(mime)
            try data.write(to: dir.appendingPathComponent(file))
            var object: [String: JSONValue] = [
                "id": .string(candidate.id),
                "file": .string(file),
                "mime": .string(mime),
                "size": .number(Double(candidate.size ?? data.count)),
                "firstPrompt": candidate.firstPrompt.map(JSONValue.string) ?? .null,
                "title": .string(result.titles[safe: index] ?? "候选 \(index + 1)"),
            ]
            // 源的 `provenance: c.provenance`：未设置时键不落地，由 historyItemToJson 读取时按存档需求补。
            if let provenance = candidate.provenance { object["provenance"] = provenance }
            candidates.append(.object(object))
        }
        var refs: [JSONValue] = []
        for (index, image) in refImages.enumerated() {
            // 源对每张参考图 try/catch：失败不阻断存档。
            let file = "ref-\(index + 1)" + ImageSupport.mimeExt(image.mime)
            if let _ = try? image.data.write(to: dir.appendingPathComponent(file)) {
                refs.append(.object(["file": .string(file), "mime": .string(image.mime)]))
            }
        }
        let meta: JSONValue = .object([
            "id": .string(runId),
            "at": .string(isoNow()),
            "projectId": .string(context.projectId),
            "workflowId": .string(result.workflowId),
            "brief": .string(brief),
            "count": .number(Double(count)),
            "style": style ?? .null,
            "plan": result.plan,
            "titles": .array(result.titles.map(JSONValue.string)),
            "candidates": .array(candidates),
            "refs": .array(refs),
            "elapsedMs": result.elapsedMs.map(JSONValue.number) ?? .null,
            "usage": result.usage ?? .null,
            "requestId": result.requestId.map(JSONValue.string) ?? .null,
        ])
        try writeMeta(meta, to: dir)
        return meta
    }

    /// archiveRunM2：精修/参考创作/形象生成的存档。source 为 meta.source（可空）；
    /// base 为底图字节来源（source 或源里的 sourceDataUrl），仅用于 refs[0]。
    public static func archiveRefine(source: JSONValue?, base: JSONValue?, brief: String, instruction: String,
                                     characterRequest: JSONValue?, illustrationIds: [String]?, style: JSONValue?,
                                     prompt: String, result: GenerateExecutionResult, context: RunContext,
                                     credential: ResolvedRole) async throws -> JSONValue {
        let runId = makeRunId(truncated: true)
        let dir = context.historyDirectory.appendingPathComponent(runId, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let titles = [characterRequest != nil ? "参考创作结果" : "精修结果"]
        var candidates: [JSONValue] = []
        for (index, candidate) in result.candidates.enumerated() {
            let (data, mime) = try await context.alpha.download(fileId: candidate.id, workflowId: result.workflowId,
                                                                credential: credential.credential)
            let file = "cand-\(index + 1)" + ImageSupport.mimeExt(mime)
            try data.write(to: dir.appendingPathComponent(file))
            var object: [String: JSONValue] = [
                "id": .string(candidate.id),
                "file": .string(file),
                "mime": .string(mime),
                "size": .number(Double(candidate.size ?? data.count)),
                "firstPrompt": candidate.firstPrompt.map(JSONValue.string) ?? .null,
                "title": .string(titles[safe: index] ?? "精修 \(index + 1)"),
            ]
            if let provenance = candidate.provenance { object["provenance"] = provenance }
            candidates.append(.object(object))
        }
        var refs: [JSONValue] = []
        // 底图存档失败不阻断（源 sourceBytes 的 try/catch）。
        if let baseValue = base ?? source, let bytes = try? await ImageSupport.imageData(baseValue, context: context) {
            let file = "source" + ImageSupport.mimeExt(bytes.mime)
            try bytes.data.write(to: dir.appendingPathComponent(file))
            refs.append(.object(["file": .string(file), "mime": .string(bytes.mime), "title": .string("底图")]))
        }
        if let styleObject = style?.objectValue, let elements = styleObject["elements"]?.arrayValue {
            for (index, element) in elements.enumerated() {
                if let id = element["id"]?.stringValue, let bytes = try? AssetLibraries.styleBytes(id) {
                    let file = "element-\(index + 1).png"
                    try bytes.data.write(to: dir.appendingPathComponent(file))
                    refs.append(.object(["file": .string(file), "mime": .string("image/png"),
                                         "title": .string("元素参考:" + (element["name"]?.stringValue ?? ""))]))
                }
            }
        }
        if let illustrationIds {
            for (index, id) in illustrationIds.enumerated() {
                if let bytes = try? AssetLibraries.illustrationBytes(id) {
                    let file = "character-\(index + 1).png"
                    try bytes.data.write(to: dir.appendingPathComponent(file))
                    let name = (try? AssetLibraries.illustrationGet(id))?.name ?? ""
                    refs.append(.object(["file": .string(file), "mime": .string("image/png"),
                                         "title": .string("人物参考:" + name)]))
                }
            }
        }
        let meta: JSONValue = .object([
            "id": .string(runId),
            "at": .string(isoNow()),
            "kind": .string("m2"),
            "projectId": .string(context.projectId),
            "workflowId": .string(result.workflowId),
            "source": source.map(normalizeSource) ?? .null,
            "brief": .string(characterRequest?["brief"]?.stringValue ?? instruction),
            "instruction": .string(instruction),
            "characterRequest": characterRequest ?? .null,
            "illustrationIds": illustrationIds.map { JSONValue.array($0.map(JSONValue.string)) } ?? .null,
            "style": style ?? .null,
            "prompt": .string(prompt),
            "titles": .array(titles.map(JSONValue.string)),
            "candidates": .array(candidates),
            "refs": .array(refs),
            "elapsedMs": result.elapsedMs.map(JSONValue.number) ?? .null,
            "usage": result.usage ?? .null,
            "requestId": result.requestId.map(JSONValue.string) ?? .null,
        ])
        try writeMeta(meta, to: dir)
        return meta
    }

    /// server/index.js sourceFromPayload：meta.source 的归一化形状（不含 kind）。
    static func normalizeSource(_ value: JSONValue) -> JSONValue {
        let object = value.objectValue ?? [:]
        var source: [String: JSONValue] = [
            "assetId": object["assetId"]?.stringValue.map(JSONValue.string) ?? .string(""),
            "fileId": object["fileId"]?.stringValue.map(JSONValue.string) ?? .string(""),
            "workflowId": object["workflowId"]?.stringValue.map(JSONValue.string) ?? .string(""),
            "historyId": object["historyId"]?.stringValue.map(JSONValue.string) ?? .string(""),
            "file": object["file"]?.stringValue.map(JSONValue.string) ?? .string(""),
        ]
        if object["provenance"]?.objectValue != nil { source["provenance"] = object["provenance"] }
        return .object(source)
    }

    /// executeSeparation 的内联存档（runId 不截断，6 位随机；按角色名下载落盘）。
    public static func archiveSeparation(source: ImageBytes, result: SeparationExecutionResult, context: RunContext,
                                         credential: ResolvedRole) async throws -> JSONValue {
        let runId = makeRunId(truncated: false)
        let dir = context.historyDirectory.appendingPathComponent(runId, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var candidates: [JSONValue] = []
        for (index, candidate) in result.candidates.enumerated() {
            let (data, _) = try await context.alpha.download(fileId: candidate.id, workflowId: result.workflowId,
                                                             credential: credential.credential)
            try data.write(to: dir.appendingPathComponent(candidate.file))
            var entry = candidate.json
            entry["title"] = .string(result.titles[safe: index] ?? "")
            candidates.append(.object(entry))
        }
        let sourceFile = "source" + ImageSupport.mimeExt(source.mime)
        try source.data.write(to: dir.appendingPathComponent(sourceFile))
        var meta = result.metaBase
        meta["id"] = .string(runId)
        meta["at"] = .string(isoNow())
        meta["kind"] = .string("separation")
        meta["projectId"] = .string(context.projectId)
        meta["brief"] = .string(result.prompt)
        meta["candidates"] = .array(candidates)
        meta["refs"] = .array([.object(["file": .string(sourceFile), "mime": .string(source.mime), "title": .string("原图")])])
        let value = JSONValue.object(meta)
        try writeMeta(value, to: dir)
        return value
    }

    /// executeFusion 的内联存档。
    public static func archiveFusion(background: ImageBytes, foreground: ImageBytes,
                                     result: FusionExecutionResult, context: RunContext,
                                     credential: ResolvedRole) async throws -> JSONValue {
        let runId = makeRunId(truncated: false)
        let dir = context.historyDirectory.appendingPathComponent(runId, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var candidates: [JSONValue] = []
        for candidate in result.candidates {
            let (data, mime) = try await context.alpha.download(fileId: candidate.id, workflowId: result.workflowId,
                                                                credential: credential.credential)
            let file = "cand-\(candidates.count + 1)" + ImageSupport.mimeExt(mime)
            try data.write(to: dir.appendingPathComponent(file))
            var entry = candidate.json.objectValue ?? [:]
            entry["file"] = .string(file)
            entry["title"] = .string("融合结果")
            candidates.append(.object(entry))
        }
        var refs: [JSONValue] = []
        let backgroundFile = "background" + ImageSupport.mimeExt(background.mime)
        try background.data.write(to: dir.appendingPathComponent(backgroundFile))
        refs.append(.object(["file": .string(backgroundFile), "mime": .string(background.mime), "title": .string("背景")]))
        let foregroundFile = "foreground" + ImageSupport.mimeExt(foreground.mime)
        try foreground.data.write(to: dir.appendingPathComponent(foregroundFile))
        refs.append(.object(["file": .string(foregroundFile), "mime": .string(foreground.mime), "title": .string("前景")]))
        var meta: [String: JSONValue] = [
            "workflowId": .string(result.workflowId),
            "titles": .array(result.titles.map(JSONValue.string)),
            "prompt": .string(result.prompt),
            "elapsedMs": result.elapsedMs.map(JSONValue.number) ?? .null,
            "usage": result.usage ?? .null,
            "requestId": result.requestId.map(JSONValue.string) ?? .null,
        ]
        meta["id"] = .string(runId)
        meta["at"] = .string(isoNow())
        meta["kind"] = .string("fusion")
        meta["projectId"] = .string(context.projectId)
        meta["brief"] = .string(result.prompt.isEmpty ? "前景背景融合" : result.prompt)
        meta["candidates"] = .array(candidates)
        meta["refs"] = .array(refs)
        let value = JSONValue.object(meta)
        try writeMeta(value, to: dir)
        return value
    }

    static func writeMeta(_ meta: JSONValue, to directory: URL) throws {
        try writeJSON(meta, to: directory.appendingPathComponent("meta.json"))
    }

    static func writeJSON(_ value: JSONValue, to file: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: jsonObject(value), options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: file)
    }

    static func jsonObject(_ value: JSONValue) -> Any {
        switch value {
        case .null: return NSNull()
        case .bool(let flag): return flag
        case .number(let number): return number
        case .string(let text): return text
        case .array(let items): return items.map(jsonObject)
        case .object(let object): return object.mapValues(jsonObject)
        }
    }

    // MARK: 读取与 Provenance（server/index.js + shared/provenance.js）

    /// 按 at 倒序读取全部 meta（historyList）。
    public static func list(in root: URL) -> [JSONValue] {
        guard let entries = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return [] }
        var metas: [JSONValue] = []
        for entry in entries where entry.lastPathComponent.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil {
            let metaURL = entry.appendingPathComponent("meta.json")
            guard let data = try? Data(contentsOf: metaURL),
                  let meta = try? JSONDecoder().decode(JSONValue.self, from: data) else { continue }
            metas.append(meta)
        }
        return metas.sorted { ($0["at"]?.stringValue ?? "") > ($1["at"]?.stringValue ?? "") }
    }

    public static func readMeta(historyId: String, in root: URL) -> JSONValue? {
        guard historyId.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil else { return nil }
        guard let data = try? Data(contentsOf: root.appendingPathComponent(historyId).appendingPathComponent("meta.json")),
              let meta = try? JSONDecoder().decode(JSONValue.self, from: data) else { return nil }
        return meta
    }

    /// server/index.js historyItemToJson：历史面板用的条目形状。
    public static func itemToJSON(_ meta: JSONValue, historyRoot: URL) -> JSONValue {
        let metaObject = meta.objectValue ?? [:]
        let kind = metaObject["kind"]?.stringValue ?? ""
        let id = metaObject["id"]?.stringValue ?? ""
        let workflowFallback = metaObject["workflowId"]?.stringValue ?? (kind == "m2" ? "27944" : "27565")
        let candidates: [JSONValue] = (metaObject["candidates"]?.arrayValue ?? []).map { candidate in
            var object = candidate.objectValue ?? [:]
            if object["provenance"] == nil {
                object["provenance"] = resolveProvenance(.object([
                    "historyId": .string(id),
                    "file": object["file"]?.stringValue.map(JSONValue.string) ?? .null,
                    "fileId": object["id"]?.stringValue.map(JSONValue.string) ?? .null,
                ]), historyRoot: historyRoot)
            }
            object["workflowId"] = object["workflowId"] ?? .string(workflowFallback)
            object["historyId"] = .string(id)
            if let file = object["file"]?.stringValue {
                object["url"] = .string("/api/history/" + encodePath(id) + "/" + encodePath(file))
            }
            return .object(object)
        }
        let refs: [JSONValue] = (metaObject["refs"]?.arrayValue ?? []).map { ref in
            var object = ref.objectValue ?? [:]
            if let file = object["file"]?.stringValue {
                object["url"] = .string("/api/history/" + encodePath(id) + "/" + encodePath(file))
            }
            return .object(object)
        }
        // 源是 `{...meta, candidates, refs}`：保留 meta 的全部键（plan/brief/count 等），只改写两个数组。
        var item = metaObject
        item["refs"] = .array(refs)
        item["candidates"] = .array(candidates)
        return .object(item)
    }

    static func encodePath(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.!~*'()")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }

    /// shared/provenance.js createProvenanceResolver 的 readRecord。
    private static func readRecord(_ source: JSONValue, historyRoot: URL) -> (meta: JSONValue, candidate: JSONValue)? {
        let sourceObject = source.objectValue ?? [:]
        let historyId = sourceObject["historyId"]?.stringValue ?? ""
        var meta = historyId.isEmpty ? nil : readMeta(historyId: historyId, in: historyRoot)
        if meta == nil, let fileId = sourceObject["fileId"]?.stringValue, !fileId.isEmpty {
            meta = list(in: historyRoot).first { item in
                item["candidates"]?.arrayValue?.contains { $0["id"]?.stringValue == fileId } ?? false
            }
        }
        guard let meta else { return nil }
        let sourceFile = sourceObject["file"]?.stringValue ?? ""
        let sourceFileId = sourceObject["fileId"]?.stringValue ?? ""
        guard let candidate = meta["candidates"]?.arrayValue?.first(where: { candidate in
            (sourceFile.isEmpty || candidate["file"]?.stringValue == sourceFile)
                && (sourceFileId.isEmpty || candidate["id"]?.stringValue == sourceFileId)
        }) else { return nil }
        return (meta, candidate)
    }

    /// shared/provenance.js resolve：source → 归一化 provenance（读不到记录时回退显式 provenance 或空）。
    public static func resolveProvenance(_ source: JSONValue?, historyRoot: URL) -> JSONValue {
        resolveProvenanceInner(source, historyRoot: historyRoot, seen: [])
    }

    private static func resolveProvenanceInner(_ source: JSONValue?, historyRoot: URL, seen: [String]) -> JSONValue {
        guard let source, source.objectValue != nil else { return Provenance.empty() }
        let key = JSStringify.stringify(.array([
            source["historyId"]?.stringValue.map(JSONValue.string) ?? .null,
            source["file"]?.stringValue.map(JSONValue.string) ?? .null,
            source["fileId"]?.stringValue.map(JSONValue.string) ?? .null,
        ]))
        if seen.count >= 64 || seen.contains(key) { return Provenance.empty() }
        var seen = seen
        seen.append(key)
        guard let (meta, candidate) = readRecord(source, historyRoot: historyRoot) else {
            if let provenance = source["provenance"], provenance["version"]?.doubleValue == 1 {
                return Provenance.normalize(provenance)
            }
            return Provenance.empty()
        }
        if let provenance = candidate["provenance"], provenance.objectValue != nil {
            return Provenance.normalize(provenance)
        }
        let kind = meta["kind"]?.stringValue ?? ""
        if kind == "m2" {
            let parent = resolveProvenanceInner(meta["source"], historyRoot: historyRoot, seen: seen)
            if parent["origins"]?.arrayValue?.isEmpty ?? true,
               let characterBrief = meta["characterRequest"]?["brief"]?.stringValue {
                return Provenance.originSnapshot(id: candidate["id"]?.stringValue ?? "", brief: characterBrief,
                                                 prompt: meta["prompt"]?.stringValue ?? "")
            }
            return Provenance.inherit(parent, change: .object([
                "kind": .string("refine"),
                "instruction": .string(meta["instruction"]?.stringValue ?? ""),
            ]))
        }
        if kind == "fusion" { return Provenance.empty() }
        return Provenance.originSnapshot(id: candidate["id"]?.stringValue ?? "",
                                         brief: meta["originalBrief"]?.stringValue ?? meta["brief"]?.stringValue ?? "",
                                         prompt: candidate["firstPrompt"]?.stringValue ?? "")
    }

    /// shared/refinement.js tagRefined：给 M2 结果补 provenance。
    public static func tagRefined(_ candidates: [JSONValue], source: JSONValue?, instruction: String,
                                  newBrief: String?, prompt: String?, historyRoot: URL) -> [JSONValue] {
        let parent = resolveProvenance(source, historyRoot: historyRoot)
        let hasOrigins = !(parent["origins"]?.arrayValue?.isEmpty ?? true)
        return candidates.map { candidate in
            var object = candidate.objectValue ?? [:]
            if hasOrigins || newBrief == nil {
                object["provenance"] = Provenance.inherit(parent, change: .object([
                    "kind": .string("refine"),
                    "instruction": .string(instruction),
                ]))
            } else {
                object["provenance"] = Provenance.originSnapshot(
                    id: candidate["id"]?.stringValue ?? "", brief: newBrief ?? "", prompt: prompt ?? "")
            }
            return .object(object)
        }
    }
}

/// shared/provenance.js 的纯函数部分。
enum Provenance {
    static func empty() -> JSONValue {
        .object(["version": .number(1), "origins": .array([]), "changes": .array([])])
    }

    static func originSnapshot(id: String, brief: String, prompt: String, role: String = "original") -> JSONValue {
        .object([
            "version": .number(1),
            "origins": .array([.object([
                "id": .string(id),
                "brief": .string(brief),
                "prompt": .string(prompt),
                "role": .string(role),
            ])]),
            "changes": .array([]),
        ])
    }

    static func inherit(_ provenance: JSONValue?, change: JSONValue?) -> JSONValue {
        let base = normalize(provenance ?? empty())
        var changes = base["changes"]?.arrayValue ?? []
        if let change, change.objectValue != nil { changes.append(change) }
        return .object([
            "version": .number(1),
            "origins": base["origins"] ?? .array([]),
            "changes": .array(Array(changes.suffix(20))),
        ])
    }

    static func normalize(_ value: JSONValue) -> JSONValue {
        let object = value.objectValue ?? [:]
        let origins: [JSONValue] = (object["origins"]?.arrayValue ?? []).compactMap { origin in
            guard let originObject = origin.objectValue else { return nil }
            return .object([
                "id": .string(originObject["id"]?.stringValue ?? ""),
                "brief": .string(originObject["brief"]?.stringValue ?? ""),
                "prompt": .string(originObject["prompt"]?.stringValue ?? ""),
                "role": .string(originObject["role"]?.stringValue ?? "original"),
            ])
        }
        let changes = object["changes"]?.arrayValue?.filter { $0.objectValue != nil } ?? []
        return .object(["version": .number(1), "origins": .array(origins), "changes": .array(changes.suffix(20).map { $0 })])
    }

    /// shared/refinement.js fusionProvenance：融合候选的合成 provenance。
    static func fusion(background: JSONValue, foreground: JSONValue, instruction: String) -> JSONValue {
        let origins = rewriteOrigins(background, role: "background")
            + rewriteOrigins(foreground, role: "foreground")
        return .object([
            "version": .number(1),
            "origins": .array(origins),
            "changes": .array([.object(["kind": .string("fusion"), "instruction": .string(instruction)])]),
        ])
    }

    private static func rewriteOrigins(_ source: JSONValue, role: String) -> [JSONValue] {
        (source["origins"]?.arrayValue ?? []).map { origin in
            .object([
                "id": .string(origin["id"]?.stringValue ?? ""),
                "brief": .string(origin["brief"]?.stringValue ?? ""),
                "prompt": .string(origin["prompt"]?.stringValue ?? ""),
                "role": .string(role),
            ])
        }
    }

    static func mode(_ provenance: JSONValue?) -> String {
        let origins = provenance?["origins"]?.arrayValue ?? []
        if origins.contains(where: { !($0["prompt"]?.stringValue ?? "").isEmpty }) { return "original_prompt" }
        if origins.contains(where: { !($0["brief"]?.stringValue ?? "").isEmpty }) { return "original_brief" }
        return "image_only"
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
