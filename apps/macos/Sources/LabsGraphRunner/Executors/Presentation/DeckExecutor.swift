import Foundation
import LabsAlpha
import LabsGraphCore

public struct DeckExecutor: NodeExecutor {
  public init() {}
  public func run(node: GraphNode, inputs: [String: [PortInput]], context: RunContext) async throws -> NodeOutput {
    let start = Date()
    if context.cancellation.isCancelled { throw CancellationError() }
    let extras = ExtraInputs(inputs)
    let brief = JSONValue.string(extras.appending(to: try PresentationIO.brief(node, inputs: inputs).stringValue ?? ""))
    let logos = PresentationIO.inputValues(inputs, "logo")
    if logos.count > 1 { throw PresentationPure.ValidationError("Logo 端口只接受一张图片，请将其放在独立图像输入节点。") }
    let attachments = PresentationIO.inputValues(inputs, "attachments") + extras.images
    let requestBody: [String: JSONValue] = [
      "brief": brief,
      "pageCount": node.data.params["pageCount"] ?? 10,
      "style": inputs["style"]?.first?.value ?? .null,
      "logo": logos.first ?? .null, "attachments": .array(attachments)
    ]
    try PresentationIO.checkBody(requestBody)
    let payload = try PresentationPure.validateDeck(requestBody)
    guard let credential = context.credentials.credential(role: "deck", project: context.projectId), PresentationIO.validCredential(credential) else {
      throw PresentationPure.ValidationError("此项目未配置整套 PPT 生成，请在后台环境配置 ALPHA_DECK_WORKFLOW_ID 与 TOKEN。")
    }
    let historyID = payload["style"]?["historyId"]?.stringValue ?? ""
    let direction = payload["style"]?["direction"]?.stringValue ?? ""
    let style = try PresentationStyleArchive.load(history: historyID, direction: direction, root: context.historyDirectory)
    var images: [(String, PresentationImage)] = []
    if let logo = logos.first {
      let image = try await PresentationIO.image(logo, context: context, credential: credential.credential)
      guard ["image/png", "image/jpeg", "image/webp"].contains(image.mime) else { throw PresentationPure.ValidationError("Logo 仅支持 PNG、JPEG 或 WebP。") }
      images.append(("logo", image))
    }
    for (i, attachment) in attachments.enumerated() {
      let image = PresentationIO.optimize(try await PresentationIO.image(attachment, index: i + 1, context: context, credential: credential.credential))
      guard ["image/png", "image/jpeg", "image/webp"].contains(image.mime) else { throw PresentationPure.ValidationError("图片附件仅支持 PNG、JPEG 或 WebP。") }
      images.append(("img-\(i + 1)", image))
    }
    var files: [JSONValue] = []
    for (key, image) in images {
      if context.cancellation.isCancelled { throw CancellationError() }
      files.append(.string(try await PresentationIO.upload(image, name: "\(key).\(image.ext)", workflow: credential.workflowId, credential: credential.credential, context: context)))
    }
    let assetsJSON: JSONValue = ["hero": .bool(style.hero != nil), "logo": .bool(!logos.isEmpty),
      "images": .array(images.filter { $0.0 != "logo" }.map { .string($0.0) }), "attached_in_order": .array(images.map { .string($0.0) })]
    let layoutMap = Dictionary(uniqueKeysWithValues: try PresentationResources.layouts().compactMap { layout -> (String, String)? in
      guard let example = layout["example"]?.stringValue, let id = layout["id"]?.stringValue else { return nil }
      return (example, id)
    })
    let examplePairs: [(String, JSONValue)] = style.examples.compactMap { kind, html in layoutMap[kind].map { ($0, .string(html)) } }
    let shared = ["three", "kpi"].compactMap { kind -> String? in
      style.examples.first(where: { $0.0 == kind }).map { "<!-- \(kind) -->\n\($0.1)" }
    }.joined(separator: "\n\n")
    let request: [String: JSONValue] = ["brief": payload["brief"] ?? "", "page_count": payload["pageCount"] ?? 10,
      "files": .array(files), "assets_json": .string(try PresentationIO.orderedObject([("hero", assetsJSON["hero"] ?? false), ("logo", assetsJSON["logo"] ?? false), ("images", assetsJSON["images"] ?? []), ("attached_in_order", assetsJSON["attached_in_order"] ?? [])])), "style_name": .string(style.name),
      "design_md": .string(style.designMd), "page_notes": .string(style.pageNotes), "theme_css": .string(style.themeCss),
      "style_examples": .string(shared), "examples_json": .string(try PresentationIO.orderedObject(examplePairs))]
    let response = try await PresentationStream.collect(context.alpha.runStream(workflowId: credential.workflowId, input: request, credential: credential.credential), cancellation: context.cancellation)
    let output = response.terminal.outputs
    guard response.terminal.status == .succeeded, let rawPages = output["pages"]?.arrayValue else {
      throw PresentationPure.ValidationError("整套 PPT 生成失败：" + (response.terminal.errorMessage ?? response.terminal.status.rawValue))
    }
    func parse(_ value: JSONValue?) -> JSONValue {
      guard let value else { return .null }
      if let string = value.stringValue { return (try? JSONValue.parse(Data(string.utf8))) ?? .null }
      return value
    }
    let plan = parse(output["plan"]), review = parse(output["review"])
    let planPages = plan["pages"]?.arrayValue ?? [], reviews = review["pages"]?.arrayValue ?? [], drafts = output["drafts"]?.arrayValue ?? []
    let deckID = "deck-" + UUID().uuidString.lowercased(), base = "/api/history/\(deckID)/"
    let directory = context.historyDirectory.appendingPathComponent(deckID, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var assets: [(String, String)] = []
    if let hero = style.hero { assets.append(("hero", hero.dataURL)) }
    assets.append(contentsOf: images.map { ($0.0, $0.1.dataURL) })
    let title = output["deck_title"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } ?? style.name
    var pageFiles: [JSONValue] = [], pageHTML: [String] = []
    for (index, raw) in rawPages.enumerated() {
      if context.cancellation.isCancelled { throw CancellationError() }
      let html = PresentationIO.html(raw.stringValue ?? "")
      guard !html.isEmpty else { continue }
      let pageID = String(format: "p%02d", index + 1)
      let draft = index < drafts.count ? PresentationIO.html(drafts[index].stringValue ?? "") : ""
      let pagePlan = index < planPages.count ? planPages[index] : .null
      let verdict = reviews.first { PresentationPure.jsNumber($0["n"]) == Double(index + 1) } ?? (index < reviews.count ? reviews[index] : .null)
      let file = "\(pageID).html"
      try PresentationPure.pageDocument(themeCss: style.themeCss, html: html, title: "\(title) · \(pageID)", assets: assets, pageId: pageID).write(to: directory.appendingPathComponent(file), atomically: false, encoding: .utf8)
      var record: [String: JSONValue] = ["id": .string(pageID), "layout": PresentationPure.truthy(pagePlan["layout"]) ? pagePlan["layout"]! : "", "title": PresentationPure.truthy(pagePlan["title"]) ? pagePlan["title"]! : "", "file": .string(file), "url": .string(base + file)]
      if PresentationPure.truthy(verdict) {
        let score = PresentationPure.jsNumber(verdict["score"]) ?? 0
        let issues = PresentationPure.truthy(verdict["issues"]) ? PresentationPure.jsString(verdict["issues"]!) : ""
        record["review"] = ["score": score == 0 || !score.isFinite ? .null : .number(score), "verdict": verdict["verdict"] == "revise" ? "revise" : "keep", "issues": .string(issues)]
      }
      if !draft.isEmpty && draft != html {
        let name = "\(pageID).draft.html"
        try PresentationPure.pageDocument(themeCss: style.themeCss, html: draft, title: "\(title) · \(pageID) · 初稿", assets: assets, pageId: pageID).write(to: directory.appendingPathComponent(name), atomically: false, encoding: .utf8)
        record["draftUrl"] = .string(base + name)
      }
      pageFiles.append(.object(record)); pageHTML.append(html)
    }
    guard !pageFiles.isEmpty else { throw PresentationPure.ValidationError("整套 PPT 生成失败：没有返回页面。") }
    try PresentationPure.deckDocument(themeCss: style.themeCss, pages: pageHTML, title: title, assets: assets).write(to: directory.appendingPathComponent("deck.html"), atomically: false, encoding: .utf8)
    try PresentationIO.write(["title": .string(title), "plan": plan, "review": review, "assets": assetsJSON], to: directory.appendingPathComponent("plan.json"))
    let mock = response.terminal.mock || (!images.isEmpty && context.alpha.producesMockResults)
    var result: [String: JSONValue] = ["ok": true, "type": "deck", "workflowId": .string(credential.workflowId), "historyId": .string(deckID), "title": .string(title), "style": ["name": .string(style.name), "label": .string(style.label), "historyId": .string(historyID), "direction": .string(direction)], "pages": .array(pageFiles), "deckUrl": .string(base + "deck.html"), "planUrl": .string(base + "plan.json"), "mock": .bool(mock)]
    if PresentationPure.truthy(review) {
      let scores = pageFiles.compactMap { $0["review"]?["score"]?.doubleValue }
      let deckNotes = PresentationPure.truthy(review["deck_notes"]) ? PresentationPure.jsString(review["deck_notes"]!) : ""
      result["review"] = ["notes": .string(deckNotes), "revised": .number(Double(pageFiles.filter { $0["draftUrl"] != nil }.count)), "flagged": .number(Double(pageFiles.filter { $0["review"]?["verdict"] == "revise" }.count)), "average": scores.isEmpty ? .null : .number((scores.reduce(0, +) / Double(scores.count) * 10).rounded() / 10)]
    }
    if let elapsed = response.terminal.elapsedMs { result["elapsedMs"] = .number(Double(elapsed)) }
    if let requestID = response.terminal.requestId { result["requestId"] = .string(requestID) }
    if let usage = response.usage { result["usage"] = usage }
    if !response.timing.isEmpty { result["timing"] = .object(response.timing.mapValues(JSONValue.number)) }
    var meta = result
    meta.merge(["id": .string(deckID), "at": .string(PresentationIO.now()), "kind": "deck", "projectId": .string(context.projectId), "brief": .string(String((payload["brief"]?.stringValue ?? "").prefix(200)))]) { _, new in new }
    try PresentationIO.write(.object(meta), to: directory.appendingPathComponent("meta.json"))
    let value = JSONValue.object(result)
    return NodeOutput(status: .done, ports: ["presentation": value], notes: "Alpha 工作流 \(credential.workflowId) · \(pageFiles.count) 页 · 请复核内容与版式。" + (mock ? " 模拟回放。" : ""), mock: mock, durationMs: Int(Date().timeIntervalSince(start) * 1000), result: value, resultType: .presentation)
  }
}
