import Foundation
import LabsAlpha
import LabsGraphCore

public struct SlideStyleExecutor: NodeExecutor {
  public enum Mode { case library, auto }
  public let mode: Mode
  private let random: () -> Double
  public init(mode: Mode = .library, random: @escaping () -> Double = { Double.random(in: 0..<1) }) {
    self.mode = mode; self.random = random
  }
  private static let fields = ["name", "movement", "philosophy", "keywords", "palette", "heading_font", "body_font", "font_note", "design_md", "theme_css", "page_notes"]
  private static let pages = [("cover", "封面"), ("toc", "目录"), ("section", "章节页"), ("three", "三栏内容"), ("kpi", "指标页"), ("imageText", "图文页")]

  public func run(node: GraphNode, inputs: [String: [PortInput]], context: RunContext) async throws -> NodeOutput {
    let start = Date()
    if context.cancellation.isCancelled { throw CancellationError() }
    let extras = ExtraInputs(inputs)
    let refs = PresentationIO.inputValues(inputs, "refs") + extras.images
    let brief = JSONValue.string(extras.appending(to: try PresentationIO.brief(node, inputs: inputs).stringValue ?? ""))
    let requestBody: [String: JSONValue] = ["brief": brief, "refs": .array(refs), "palette": .null]
    try PresentationIO.checkBody(requestBody)
    let payload = try PresentationPure.validateSlideStyle(requestBody)
    let role = mode == .auto ? "slideStyleAuto" : "slideStyle"
    guard let credential = context.credentials.credential(role: role, project: context.projectId), PresentationIO.validCredential(credential) else {
      throw PresentationPure.ValidationError("此项目未配置 PPT 样式探索，请在后台环境配置 ALPHA_SLIDE_STYLE_WORKFLOW_ID 与 TOKEN。")
    }
    var images: [PresentationImage] = []
    for (index, ref) in refs.enumerated() {
      let image = try await PresentationIO.image(ref, index: index, context: context, credential: credential.credential)
      guard ["image/png", "image/jpeg", "image/webp"].contains(image.mime) else {
        throw PresentationPure.ValidationError("参考图仅支持 PNG、JPEG 或 WebP。")
      }
      images.append(image)
    }
    var uploaded: [JSONValue] = []
    for (index, image) in images.enumerated() {
      if context.cancellation.isCancelled { throw CancellationError() }
      let id = try await PresentationIO.upload(image, name: "ref-\(index + 1).\(image.ext)", workflow: credential.workflowId, credential: credential.credential, context: context)
      uploaded.append(.string(id))
    }
    let styles: [JSONValue]
    if mode == .auto { styles = (1...3).map { .object(["id": .string("auto-\($0)"), "label": ""]) } }
    else { styles = PresentationPure.pickStyles(try PresentationResources.library(), random: random) }
    var request: [String: JSONValue] = ["brief": payload["brief"] ?? "", "refs": .array(uploaded),
      "palette_json": .string(payload["palette"] == .null ? "" : try PresentationIO.paletteString(payload["palette"] ?? .null))]
    if mode == .library {
      for (index, style) in styles.enumerated() {
        let id = style["id"]?.stringValue ?? ""
        let doc = try String(contentsOf: RunnerResources.url("design-md/\(id).md"), encoding: .utf8)
        request["style_\(index + 1)"] = .string(doc)
      }
    }
    request.merge(try PresentationResources.skeletons()) { _, new in new }
    let stream = context.alpha.runStream(workflowId: credential.workflowId, input: request, credential: credential.credential)
    let response = try await PresentationStream.collect(stream, cancellation: context.cancellation)
    var resultMock = response.terminal.mock || (!refs.isEmpty && context.alpha.producesMockResults)
    let historyID = "slidestyle-" + UUID().uuidString.lowercased()
    let directory = context.historyDirectory.appendingPathComponent(historyID, isDirectory: true)
    let base = "/api/history/\(historyID)/"
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for (i, image) in images.enumerated() { try image.data.write(to: directory.appendingPathComponent("ref-\(i + 1).\(image.ext)")) }
    let error = response.terminal.status == .succeeded ? "" : (response.terminal.errorMessage ?? response.terminal.status.rawValue)
    let output = response.terminal.outputs
    let concept = response.nodes["concept"]?["fields"]
    var candidates: [JSONValue] = []
    for (index, style) in styles.enumerated() {
      if context.cancellation.isCancelled { throw CancellationError() }
      let n = index + 1, id = style["id"]?.stringValue ?? "auto-\(n)"
      let art = response.nodes["art_\(n)"]?["fields"]
      var fields: [String: JSONValue] = [:]
      for key in Self.fields { fields[key] = output["s\(n)_\(key)"] ?? art?[key] }
      let label = [style["label"]?.stringValue, concept?["style_\(n)_name"]?.stringValue, fields["name"]?.stringValue].compactMap { $0 }.first { !$0.isEmpty } ?? "风格 \(n)"
      let source = mode == .auto ? (concept?["style_\(n)_brief"] ?? "") : (style["description"] ?? .null)
      var candidate: [String: JSONValue] = ["id": .string(id), "slot": .number(Double(n)), "label": .string(label), "source": source]
      let written = Self.pages.compactMap { page -> (String, String, String)? in
        let text = output["s\(n)_\(page.0)"]?.stringValue ?? response.nodes["\(page.0)_\(n)"]?["text"]?.stringValue ?? ""
        let cleaned = PresentationIO.html(text)
        return cleaned.isEmpty ? nil : (page.0, page.1, cleaned)
      }
      if written.isEmpty {
        candidate["ok"] = false
        candidate["error"] = .string("该风格未完成：" + (error.isEmpty ? "没有返回页面。" : error))
        candidates.append(.object(candidate)); continue
      }
      do {
        let spec = PresentationPure.specFromFields(fields)
        let theme = fields["theme_css"]?.stringValue ?? ""
        let hero = output["s\(n)_hero"] ?? response.nodes["hero_\(n)"]?["files"]
        var assets: [(String, String)] = [], assetFiles: [JSONValue] = []
        if let file = hero?.arrayValue?.first, let fileID = file["id"]?.stringValue {
          let image = try await PresentationIO.download(fileID, workflow: credential.workflowId, credential: credential.credential, context: context)
          resultMock = resultMock || context.alpha.producesMockResults
          let name = "\(id)-hero.\(image.ext)"
          try image.data.write(to: directory.appendingPathComponent(name))
          assets.append(("hero", image.dataURL))
          assetFiles.append(["key": "hero", "file": .string(name), "url": .string(base + name)])
        }
        var plan = fields; plan["style"] = .string(id)
        try PresentationIO.write(.object(plan), to: directory.appendingPathComponent("\(id)-plan.json"))
        if let design = fields["design_md"]?.stringValue, !design.isEmpty {
          try design.write(to: directory.appendingPathComponent("\(id)-DESIGN.md"), atomically: false, encoding: .utf8)
          candidate["designMdUrl"] = .string(base + "\(id)-DESIGN.md")
        }
        var pages: [JSONValue] = []
        for (pageID, pageLabel, html) in written {
          let file = "\(id)-\(pageID).html"
          let title = (spec["name"]?.stringValue ?? "未命名风格") + " · " + pageLabel
          try PresentationPure.pageDocument(themeCss: theme, html: html, title: title, assets: assets, pageId: pageID).write(to: directory.appendingPathComponent(file), atomically: false, encoding: .utf8)
          pages.append(["id": .string(pageID), "label": .string(pageLabel), "file": .string(file), "url": .string(base + file)])
        }
        candidate.merge(["ok": true, "spec": spec, "movement": fields["movement"] ?? "", "philosophy": fields["philosophy"] ?? "", "notes": fields["page_notes"] ?? "", "pages": .array(pages), "assets": .array(assetFiles), "planUrl": .string(base + "\(id)-plan.json")]) { _, new in new }
      } catch {
        if error is CancellationError { throw error }
        candidate["ok"] = false; candidate["error"] = .string(PresentationIO.errorMessage(error))
      }
      candidates.append(.object(candidate))
    }
    guard let chosen = candidates.first(where: { $0["id"] == node.data.params["selectedDirection"] && $0["ok"] == true }) ?? candidates.first(where: { $0["ok"] == true }) else {
      let details = candidates.map { "\($0["label"]?.stringValue ?? "")：\($0["error"]?.stringValue ?? "")" }.joined(separator: "；")
      throw PresentationPure.ValidationError("PPT 样式探索失败：" + (error.isEmpty ? details : error))
    }
    var result: [String: JSONValue] = ["ok": true, "type": "slideStyle", "mode": .string(mode == .auto ? "auto" : "library"), "workflowId": .string(credential.workflowId), "historyId": .string(historyID), "candidates": .array(candidates), "mock": .bool(resultMock)]
    if mode == .auto { result["understanding"] = concept?["understanding"] ?? "" }
    if let elapsed = response.terminal.elapsedMs { result["elapsedMs"] = .number(Double(elapsed)) }
    if let requestID = response.terminal.requestId { result["requestId"] = .string(requestID) }
    if let usage = response.usage { result["usage"] = usage }
    var meta = result
    let metaBrief = payload["brief"]?.stringValue ?? ""
    meta.merge(["id": .string(historyID), "at": .string(PresentationIO.now()), "kind": "slideStyle", "projectId": .string(context.projectId), "brief": .string(metaBrief.isEmpty ? "PPT 样式探索" : metaBrief), "refs": .array(images.enumerated().map { i, image in ["file": .string("ref-\(i + 1).\(image.ext)"), "mime": .string(image.mime), "title": .string("参考图 \(i + 1)")] })]) { _, new in new }
    try PresentationIO.write(.object(meta), to: directory.appendingPathComponent("meta.json"))
    let value: JSONValue = ["module": .string(node.data.defId), "historyId": .string(historyID), "direction": chosen["id"] ?? "", "spec": chosen["spec"] ?? .null, "pages": chosen["pages"] ?? [], "notes": chosen["notes"] ?? ""]
    let successCount = candidates.filter { $0["ok"] == true }.count
    let failedCount = candidates.count - successCount
    let failureNote = failedCount > 0 ? "，\(failedCount) 个未完成" : ""
    let note = "PPT 样式探索 · \(successCount) 个风格生成成功\(failureNote)；请复核配色、字体与页面。" + (resultMock ? " 模拟回放。" : "")
    return NodeOutput(status: .done, ports: ["style": value], notes: note, mock: resultMock, durationMs: Int(Date().timeIntervalSince(start) * 1000), result: .object(result), resultType: .slideStyle)
  }
}
