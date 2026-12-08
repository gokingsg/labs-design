import Foundation
import LabsAlpha
import LabsGraphCore

/// 编辑 · PNG 转 SVG（`src/flow/vectorize.js runVectorizeLive` + `server/vectorize.js`）。
/// 只收 PNG 且不超过 400 万像素；SVG 安全校验与尺寸校验照源；预览图用系统 SVG 渲染（PC09 LocalImages）。
public struct VectorizeExecutor: GraphNodeExecutor {
    /// shared/vectorize.js VECTORIZE_MAX_PIXELS。
    static let maxPixels = 4_000_000

    public init() {}

    public func run(node: GraphNode, inputs: [String: [PortInput]], graph: ExecutorGraph,
                    context: RunContext) async throws -> (output: NodeOutput, paramPatch: [String: JSONValue?]) {
        let params = node.data.params
        // vectorizeImage：连了线就用上游；否则取参数里的上传图。
        let imageValue: JSONValue
        if !graph.edgesInto(node.id, port: "image").isEmpty {
            guard let image = FlowGathering.upstreamImage(target: node, port: "image", graph: graph) else {
                throw RunnerError("请上传 PNG，或连接并运行上游图片节点。")
            }
            imageValue = image.value
        } else if let url = params["image"]?.stringValue, url.hasPrefix("data:image/") {
            imageValue = .string(url)
        } else {
            throw RunnerError("请上传 PNG，或连接并运行上游图片节点。")
        }
        // server/vectorize.js
        if let text = imageValue.stringValue,
           text.range(of: #"^data:image/png;base64,"#, options: .regularExpression) == nil {
            throw RunnerError("请上传 PNG 原图，或连接已有图片。")
        }
        let credential = try ImageSupport.requireCredential(
            role: "vectorize", message: "此项目未配置 PNG 转 SVG，请在项目菜单选择 Sea AI Design。", context: context)
        let image = try await ImageSupport.imageData(imageValue, context: context)
        let dimensions = try Self.pngDimensions(image.data)
        try context.cancellation.throwIfCancelled()
        let upload = ImageBytes(data: image.data, mime: "image/png", name: "source.png")
        let fileId = try await ImageSupport.upload(upload, credential: credential, context: context)
        let run = try await ImageSupport.runCall(workflowId: credential.workflowId,
                                                 input: ["image": .string(fileId)], credential: credential,
                                                 context: context,
                                                 requestPrefix: "矢量转换请求失败：", statusPrefix: "PNG 转 SVG 失败：",
                                                 statusFallback: "未返回成功状态")
        let svg = run.outputs["svg"]?.stringValue ?? ""
        let preview = try Self.renderVector(svg, dimensions: dimensions)
        let report: JSONValue
        let annotations: JSONValue
        do {
            guard let reportText = run.outputs["report"]?.stringValue,
                  let annotationsText = run.outputs["annotations"]?.stringValue else {
                throw RunnerError("转换缺少质量报告或区域信息，请重试。")
            }
            report = try JSONDecoder().decode(JSONValue.self, from: Data(reportText.utf8))
            annotations = try JSONDecoder().decode(JSONValue.self, from: Data(annotationsText.utf8))
        } catch let error as RunnerError {
            throw error
        } catch {
            throw RunnerError("转换缺少质量报告或区域信息，请重试。")
        }
        guard report.objectValue != nil, annotations["regions"]?.arrayValue != nil else {
            throw RunnerError("转换返回的质量报告格式不正确。")
        }
        // 存档：vector-<uuid>/（vectorized.svg、preview.png、source.png、quality.json、regions.json、meta.json）。
        let id = "vector-" + UUID().uuidString.lowercased()
        let dir = context.historyDirectory.appendingPathComponent(id, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(svg.utf8).write(to: dir.appendingPathComponent("vectorized.svg"))
        try preview.write(to: dir.appendingPathComponent("preview.png"))
        try image.data.write(to: dir.appendingPathComponent("source.png"))
        try HistoryArchive.writeJSON(report, to: dir.appendingPathComponent("quality.json"))
        try HistoryArchive.writeJSON(annotations, to: dir.appendingPathComponent("regions.json"))
        let base = "/api/history/" + id + "/"
        let candidate: JSONValue = .object([
            "id": .string(id),
            "workflowId": .string(credential.workflowId),
            "historyId": .string(id),
            "file": .string("preview.png"),
            "mime": .string("image/png"),
            "title": .string("SVG 预览"),
            "url": .string(base + "preview.png"),
            "svgUrl": .string(base + "vectorized.svg"),
            "svgFile": .string("vectorized.svg"),
            "reportUrl": .string(base + "quality.json"),
        ])
        var result: [String: JSONValue] = [
            "ok": .bool(true),
            "workflowId": .string(credential.workflowId),
            "historyId": .string(id),
            "titles": .array([.string("SVG 预览")]),
            "candidates": .array([candidate]),
            "report": report,
            "elapsedMs": run.elapsedMs.map { JSONValue.number(Double($0)) } ?? .null,
            "requestId": run.requestId.map(JSONValue.string) ?? .null,
            "usage": .null,
        ]
        var meta = result
        meta["id"] = .string(id)
        meta["at"] = .string(HistoryArchive.isoNow())
        meta["kind"] = .string("vectorize")
        meta["projectId"] = .string(context.projectId)
        meta["brief"] = .string("PNG 转 SVG")
        meta["refs"] = .array([.object(["file": .string("source.png"), "mime": .string("image/png"), "title": .string("PNG 原图")])])
        try HistoryArchive.writeMeta(.object(meta), to: dir)
        result["real"] = .bool(true)
        result["module"] = .string("image.vectorize")
        let value = JSONValue.object(result)
        let output = NodeOutput(status: .review,
                                notes: "转换已完成，请放大复核五官、手指和文字。",
                                mock: run.mock,
                                durationMs: run.elapsedMs ?? 0,
                                result: value, resultType: .image)
        return (output, ["value": .string(JSStringify.stringify(value))])
    }

    // MARK: server/vectorize.js pngDimensions

    static func pngDimensions(_ data: Data) throws -> (width: Int, height: Int) {
        let signature: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]
        guard data.count >= 33, data.prefix(8).elementsEqual(signature),
              data.count > 16, String(decoding: data[12..<16], as: UTF8.self) == "IHDR" else {
            throw RunnerError("请选择 PNG 原图；其他格式请先保存为 PNG。")
        }
        let width = Int(data[16]) << 24 | Int(data[17]) << 16 | Int(data[18]) << 8 | Int(data[19])
        let height = Int(data[20]) << 24 | Int(data[21]) << 16 | Int(data[22]) << 8 | Int(data[23])
        guard width > 0, height > 0, width * height <= maxPixels else {
            throw RunnerError("PNG 转 SVG 当前支持最多 400 万像素，请裁切后重试。")
        }
        return (width, height)
    }

    // MARK: server/vectorize.js renderVector（安全校验 + 尺寸一致 + 预览渲染）

    static func renderVector(_ svg: String, dimensions: (width: Int, height: Int)) throws -> Data {
        guard svg.utf8.count <= 20_000_000,
              svg.range(of: #"^\s*(?:<\?xml[^>]*>\s*)?<svg\b"#, options: .regularExpression) != nil else {
            throw RunnerError("转换未返回有效的 SVG。")
        }
        if svg.range(of: #"<!DOCTYPE|<!ENTITY|<(?:script|foreignObject|image|iframe|style|use)\b|\son\w+\s*=|(?:href|src)\s*=|url\s*\("#,
                     options: [.regularExpression, .caseInsensitive]) != nil {
            throw RunnerError("SVG 包含不支持的外部内容，未保存结果。")
        }
        guard let png = try? LocalImages.svgToPNG(Data(svg.utf8)) else {
            throw RunnerError("转换未返回有效的 SVG。")
        }
        let rendered = try pngDimensionsLoose(png)
        guard rendered.width == dimensions.width, rendered.height == dimensions.height else {
            throw RunnerError("SVG 尺寸与 PNG 原图不一致。")
        }
        return png
    }

    /// 读 PNG 尺寸（不校验像素上限；渲染结果自身的大小检查）。
    static func pngDimensionsLoose(_ data: Data) throws -> (width: Int, height: Int) {
        let signature: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]
        guard data.count >= 24, data.prefix(8).elementsEqual(signature) else {
            throw RunnerError("转换未返回有效的 SVG。")
        }
        let width = Int(data[16]) << 24 | Int(data[17]) << 16 | Int(data[18]) << 8 | Int(data[19])
        let height = Int(data[20]) << 24 | Int(data[21]) << 16 | Int(data[22]) << 8 | Int(data[23])
        return (width, height)
    }
}
