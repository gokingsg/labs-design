import Foundation
import ImageIO
import LabsGraphCore
import LabsGraphRunner
import UniformTypeIdentifiers

/// Rebuild the archived group, not the old canvas nor unrecorded upstream nodes.
enum CanvasBodyHistoryRestore {
    struct Prepared: Sendable {
        let entry: CanvasBodyHistoryEntry
        let images: [String: String]
        let illustrations: [JSONValue]
        let illustrationRevision: String?
        let styleAssets: [JSONValue]
        let styleRevision: String?
    }

    static func prepare(_ entry: CanvasBodyHistoryEntry, history: URL) throws -> Prepared {
        guard entry.canRestore, let item = entry.item else {
            throw CanvasFileError(entry.problems.first ?? "此记录没有可恢复的结果。")
        }
        var images: [String: String] = [:]
        for ref in item["refs"]?.arrayValue ?? [] {
            guard let name = ref["file"]?.stringValue,
                  let url = CanvasBodyArchiveFile.file(name, id: entry.id, history: history),
                  let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 32 * 1024 * 1024 else {
                throw CanvasFileError("历史输入图片缺失或大小不受支持。")
            }
            let data = try Data(contentsOf: url)
            guard let image = CGImageSourceCreateWithData(data as CFData, nil),
                  let type = CGImageSourceGetType(image), let mime = UTType(type as String)?.preferredMIMEType,
                  mime.hasPrefix("image/") else { throw CanvasFileError("历史输入图片不可用：\(name)") }
            images[name] = "data:\(mime);base64,\(data.base64EncodedString())"
        }
        let illustrationIDs = item["illustrationIds"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let catalog = illustrationIDs.isEmpty ? nil : try? RunnerCatalogs.illustrations()
        let illustrations = illustrationIDs.compactMap { id -> JSONValue? in
            guard let catalog else { return nil }
            if let asset = catalog.assets.first(where: { $0["id"] == id }) {
                return .object(asset.fields.merging(["url": .string("/api/illustrations/assets/\(id)")]) { _, new in new })
            }
            let prefix = "poseboard_v1_"
            guard id.hasPrefix(prefix) else { return nil }
            let keys = id.dropFirst(prefix.count).split(separator: "~").map(String.init)
            let entries = keys.compactMap { key in catalog.assets.first { $0["id"] == key && $0["kind"] == "pose" } }
            guard (2...6).contains(keys.count), entries.count == keys.count,
                  Set(entries.map { $0["characterId"] }).count == entries.count else { return nil }
            return ["id": .string(id), "kind": "pose-composite", "name": .string(entries.map { $0["name"] }.joined(separator: " · ")),
                    "members": .array(entries.map { .object($0.fields) })]
        }
        let style = item["style"]
        // Native archiveRefine can retain either the IDs or the exact archived element records.
        let styleIDs = elementIDs(style)
        let styleCatalog = style?.objectValue == nil ? nil : try? RunnerCatalogs.styles()
        let matchingStyle = styleCatalog.flatMap { $0.id == style?["styleId"]?.stringValue ? $0 : nil }
        let assets = styleIDs.compactMap { id -> JSONValue? in
            guard let entry = matchingStyle?.assets.first(where: { $0["id"] == id }) else { return nil }
            return .object(entry.fields.merging(["url": .string("/api/styles/assets/\(id)")]) { _, new in new })
        }
        return Prepared(entry: entry, images: images,
                        illustrations: illustrations.count == illustrationIDs.count ? illustrations : [],
                        illustrationRevision: catalog?.revision, styleAssets: assets, styleRevision: matchingStyle?.revision)
    }

    @MainActor @discardableResult static func insert(_ prepared: Prepared, model: CanvasPageModel) throws -> String {
        let entry = prepared.entry
        guard !model.runs.isRunning, let item = entry.item, let definition = entry.definition else {
            throw CanvasFileError("请等待运行结束后再恢复。")
        }
        let old = model.document.nodes
        let origin = CGPoint(x: old.map { $0.position.x + ($0.width ?? $0.style?.width ?? NodeCatalog.standard.definition($0.data.defId)?.defaultWidth ?? 380) }
            .max().map { ceil($0 + 140) } ?? -600, y: old.map(\.position.y).min() ?? -200)
        let provenance: JSONValue = ["id": .string(entry.id), "at": .string(entry.at), "projectId": item["projectId"] ?? .null, "kind": .string(entry.kind)]
        var main = NodeCatalog.makeNode(definitionID: definition, position: CGPoint(x: origin.x + 440, y: origin.y))
        main.data.params["restoredFrom"] = provenance
        let target = main.id
        var inputs: [GraphNode] = [], outputs: [GraphNode] = [], edges: [GraphEdge] = [], warnings: [String] = []
        var inputY = origin.y
        func appendInput(_ definition: String, params: [String: JSONValue], from: String, to: String) {
            var node = NodeCatalog.makeNode(definitionID: definition, position: CGPoint(x: origin.x, y: inputY))
            inputY += 420
            node.data.params.merge(params) { _, new in new }
            node.data.params["restoredFrom"] = provenance
            inputs.append(node)
            edges.append(.init(id: GraphIDGenerator.shared.nextId("e"), source: node.id, sourceHandle: from, target: target,
                               targetHandle: to, extra: ["type": "default"]))
        }
        let refs = (item["refs"]?.arrayValue ?? []).compactMap { $0["file"]?.stringValue }
        @discardableResult func imageInput(_ files: [String], to: String) -> Bool {
            let images = files.compactMap { prepared.images[$0] }.map(JSONValue.string)
            guard !images.isEmpty else { return false }
            appendInput("io.image", params: ["images": .array(images)], from: "image", to: to)
            return true
        }
        let brief = item["brief"]?.stringValue ?? ""
        switch entry.kind {
        case "m1":
            if !brief.isEmpty { appendInput("io.brief", params: ["value": .string(brief)], from: "text", to: "brief") }
            else { warnings.append("需求文本未归档") }
            imageInput(refs, to: "refs")
            if let original = entry.candidates.first?["provenance"]?["origins"]?.arrayValue?.first?["brief"]?.stringValue, original != brief {
                main.data.params["restoredOriginalBrief"] = .string(original)
                warnings.append("未重建未归档的上游提示词节点")
            }
        case "m2":
            let request = item["characterRequest"]
            let instruction = item["instruction"]?.stringValue ?? request?["instruction"]?.stringValue ?? brief
            main.data.params["instruction"] = .string(instruction)
            let source = refs.first { $0.hasPrefix("source.") }
            let characters = prepared.illustrations
            var hasBase = false
            let characterBrief = request?["brief"]?.stringValue ?? brief
            if !characters.isEmpty {
                let members = characters.flatMap { $0["members"]?.arrayValue ?? [$0] }
                var characterIDs: [String] = []
                for id in members.compactMap({ $0["characterId"]?.stringValue }) where !characterIDs.contains(id) { characterIDs.append(id) }
                let context: JSONValue = ["brief": .string(characterBrief), "selectionReason": "已恢复原人物素材"]
                appendInput("io.character", params: ["selectionMode": characterIDs.count == 1 ? "single" : "multiple",
                    "characterIds": .array(characterIDs.map(JSONValue.string)), "brief": .string(characterBrief),
                    "referenceMode": characters.allSatisfy { $0["kind"] == "sheet" } ? "sheet" : "auto",
                    "referenceResult": ["ok": true, "assets": .array(characters), "reason": "已恢复原人物素材",
                                        "libraryRevision": .string(prepared.illustrationRevision ?? ""), "referenceContext": context]],
                    from: "image", to: "image")
                if source != nil { warnings.append("人物素材与单独底图不能同时接入") }
            } else {
                let fallback = refs.first { !$0.hasPrefix("element-") && !$0.hasPrefix("character-") }
                if let name = source ?? fallback { hasBase = imageInput([name], to: "image") }
                if hasBase || request?.objectValue == nil { main.data.params["referenceBehavior"] = "refine" }
                if !hasBase, request?.objectValue == nil { warnings.append("底图未归档") }
                if item["illustrationIds"]?.arrayValue?.isEmpty == false { warnings.append("原人物素材不在当前库中") }
                if source != nil && refs.count > 1 && item["style"]?.objectValue == nil { warnings.append("部分额外参考未重建") }
            }
            if let style = item["style"], style.objectValue != nil {
                let ids = elementIDs(style)
                let budget = max(0, 6 - characters.count - (hasBase ? 1 : 0))
                if let revision = prepared.styleRevision, ids.count <= budget, ids.count == prepared.styleAssets.count {
                    var paragraphs: [String] = []
                    for text in [characters.isEmpty ? "" : characterBrief, style["brief"]?.stringValue ?? "", instruction] {
                        for part in text.components(separatedBy: "\n\n") where !part.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !paragraphs.contains(part) {
                            paragraphs.append(part)
                        }
                    }
                    let scene = paragraphs.joined(separator: "\n\n")
                    var params: [String: JSONValue] = ["mode": "manual", "limit": .number(Double(max(1, ids.count))),
                        "elementIds": .array(ids.map(JSONValue.string)), "brief": .string(scene)]
                    var restored = style.objectValue ?? [:]
                    restored.merge(["ok": true, "brief": .string(scene), "assets": .array(prepared.styleAssets), "revision": .string(revision),
                        "signature": .string(StyleExecutor.signature(params: params, scene: scene, budget: budget,
                                                                     projectId: model.runs.projectId, revision: revision))]) { _, new in new }
                    params["styleResult"] = .object(restored)
                    appendInput("io.style", params: params, from: "style", to: "style")
                    if !hasBase && characters.isEmpty { main.data.params.removeValue(forKey: "referenceBehavior") }
                } else { warnings.append("原风格元素不在当前库中或超出参考图上限") }
            }
        case "fusion":
            main.data.params["instruction"] = item["prompt"] ?? ""
            let background = imageInput(refs.filter { $0.hasPrefix("background.") }, to: "background")
            let foreground = imageInput(refs.filter { $0.hasPrefix("foreground.") }, to: "foreground")
            if !background || !foreground { warnings.append("部分融合输入未归档") }
        default:
            if !imageInput(Array(refs.prefix(1)), to: "image") { warnings.append("原图未归档") }
            if entry.kind == "separation" {
                if let subjects = item["subjects"] ?? item["prompt"] { main.data.params["subjects"] = subjects }
                else { warnings.append("保留主体未归档") }
            }
        }

        var fields: [String: JSONValue] = ["real": true, "module": .string(definition), "plan": item["plan"] ?? item["prompt"] ?? "",
            "prompt": item["prompt"] ?? "", "titles": item["titles"] ?? [], "candidates": .array(entry.candidates),
            "historyId": .string(entry.id), "workflowId": item["workflowId"] ?? .null, "projectId": item["projectId"] ?? .null,
            "usage": item["usage"] ?? .null, "elapsedMs": item["elapsedMs"] ?? .null,
            "archiveMockKnown": .bool(entry.mock != nil), "mock": .bool(entry.mock == true)]
        if let report = item["report"] { fields["report"] = report }
        let value = JSONValue.object(fields)
        try store(value, on: &main, mock: entry.mock)
        main.data.params["selectedCand"] = 0
        main.data.params["restoreWarnings"] = .array(warnings.map(JSONValue.string))
        let ports = entry.kind == "separation" ? ["foreground", "background"] : [entry.kind == "m1" ? "candidates" : "image"]
        for (index, port) in ports.enumerated() {
            var out = NodeCatalog.makeNode(definitionID: "io.output", position: CGPoint(x: origin.x + 920, y: origin.y + Double(index) * 460))
            out.data.params["restoredFrom"] = provenance
            var layer = fields
            if entry.kind == "separation" {
                let candidates = entry.candidates.filter { $0["role"]?.stringValue == port }
                layer["module"] = "image.layer"
                layer["candidates"] = .array(candidates)
                layer["titles"] = .array(candidates.map { $0["title"] ?? .string(port) })
            }
            try store(.object(layer), on: &out, mock: entry.mock)
            outputs.append(out)
            edges.append(.init(id: GraphIDGenerator.shared.nextId("e"), source: target, sourceHandle: port,
                               target: out.id, targetHandle: "result", extra: ["type": "default"]))
        }
        model.bodyEdits.flush()
        guard model.apply(.batch([.addNodes([main] + inputs + outputs)] + edges.map(GraphCommand.connect))) else {
            throw CanvasFileError("无法插入历史节点组。")
        }
        model.runNodeToReveal = main.id; model.select([main.id])
        model.scheduleBodyHeights()
        model.showNotice("已恢复 \(1 + inputs.count + outputs.count) 个节点，保留现有画布，未重新生成。" + (warnings.isEmpty ? "" : " 部分旧设置无法恢复，请查看节点提示。"))
        return main.id
    }

    private static func store(_ value: JSONValue, on node: inout GraphNode, mock: Bool?) throws {
        let data = try JSONEncoder().encode(value)
        let text = JSONValue.string(String(decoding: data, as: UTF8.self))
        // Runner 的旧 value 回退不传播 mock。未知来源／回放只恢复展示，避免下游把记录当作真实新结果。
        node.data.params[mock == false ? "value" : "archivedResult"] = text
    }

    static func display(_ node: GraphNode?) -> NodeOutput? {
        guard let params = node?.data.params, let origin = params["restoredFrom"],
              let text = (params["archivedResult"] ?? params["value"])?.stringValue,
              let value = try? JSONValue.parse(Data(text.utf8)), let id = origin["id"]?.stringValue,
              value["historyId"]?.stringValue == id, value["candidates"]?.arrayValue != nil else { return nil }
        var notes = "历史恢复 · \(id)"
        let mock = value["mock"]?.boolValue == true
        if mock { notes += " · 模拟回放，仅恢复展示。" }
        if value["archiveMockKnown"] == false { notes += " · 来源未标注，仅恢复展示。" }
        for warning in params["restoreWarnings"]?.arrayValue ?? [] { if let text = warning.stringValue { notes += "\n\(text)" } }
        return .init(status: .review, notes: notes, mock: mock, result: value, resultType: .image)
    }

    private static func elementIDs(_ style: JSONValue?) -> [String] {
        style?["elementIds"]?.arrayValue?.compactMap(\.stringValue)
            ?? style?["elements"]?.arrayValue?.compactMap { $0["id"]?.stringValue } ?? []
    }
}
