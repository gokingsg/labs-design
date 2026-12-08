import AppKit
import Foundation
import LabsAlpha
import LabsGraphCore
@testable import LabsGraphRunner
import XCTest

private final class PresentationRetryTransport: AlphaTransport, @unchecked Sendable {
  let base: MockAlphaTransport
  private let lock = NSLock()
  private var attempts = 0
  var producesMockResults: Bool { true }
  init(_ base: MockAlphaTransport) { self.base = base }
  private func nextAttempt() -> Int { lock.lock(); defer { lock.unlock() }; attempts += 1; return attempts }
  var downloadAttempts: Int { lock.lock(); defer { lock.unlock() }; return attempts }
  func run(workflowId: String, input: [String: JSONValue], credential: AlphaCredential) async throws -> AlphaRunResult { try await base.run(workflowId: workflowId, input: input, credential: credential) }
  func runStream(workflowId: String, input: [String: JSONValue], credential: AlphaCredential) -> AsyncThrowingStream<AlphaStreamEvent, Error> { base.runStream(workflowId: workflowId, input: input, credential: credential) }
  func upload(workflowId: String, file: URL, credential: AlphaCredential) async throws -> String { try await base.upload(workflowId: workflowId, file: file, credential: credential) }
  func download(fileId: String, workflowId: String?, credential: AlphaCredential) async throws -> (Data, String) {
    if nextAttempt() == 1 { throw AlphaError.fileNotFound(fileId: fileId) }
    return try await base.download(fileId: fileId, workflowId: workflowId, credential: credential)
  }
  func access(workflowId: String, credential: AlphaCredential) async -> AlphaAccessStatus { await base.access(workflowId: workflowId, credential: credential) }
}

final class PresentationExecutorTests: XCTestCase {
  private var root: URL { (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() } }
  private func context() throws -> (RunContext, MockAlphaTransport) {
    let transport = try MockAlphaTransport(directory: root.appendingPathComponent("tests/fixtures/alpha/presentation"))
    let dir = root.appendingPathComponent("apps/macos/.build/pc05b-tmp/history-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let entries = ["4076/slideStyle": "pc05b-style", "4076/slideStyleAuto": "pc05b-auto", "4076/deck": "pc05b-deck"]
      .mapValues { (workflowId: $0, credential: AlphaCredential.token("test")) }
    return (RunContext(projectId: "4076", historyDirectory: dir, alpha: transport, credentials: InMemoryCredentialStore(entries)), transport)
  }
  private func node(_ id: String, params: [String: JSONValue] = [:]) -> GraphNode {
    GraphNode(id: id, position: .zero, data: NodeData(defId: id, params: params))
  }
  private func input(_ value: JSONValue) -> [PortInput] { [PortInput(value: value, sourceNode: "测试", sourcePort: nil, mock: false)] }
  private let image: JSONValue = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+nmQAAAABJRU5ErkJggg=="

  func testLibraryReplayUploadsArchivesAndUsesExpectedInputs() async throws {
    let (context, transport) = try context(); defer { try? FileManager.default.removeItem(at: context.historyDirectory) }
    let output = try await SlideStyleExecutor(random: { 0 }).run(node: node("design.slideStyle", params: ["brief": " 品牌 "]), inputs: ["refs": input(image), "palette": input(["colors": [["hex": "#123456", "role": "primary"]]])], context: context)
    XCTAssertEqual(output.status, .review); XCTAssertTrue(output.mock)
    XCTAssertTrue(output.notes?.contains("模拟") == true)
    let value = try XCTUnwrap(output.ports["style"])
    XCTAssertEqual(value["direction"], "1win")
    let history = try XCTUnwrap(value["historyId"]?.stringValue)
    let dir = context.historyDirectory.appendingPathComponent(history)
    let meta = try JSONValue.parse(Data(contentsOf: dir.appendingPathComponent("meta.json")))
    XCTAssertEqual(meta["kind"], "slideStyle"); XCTAssertEqual(meta["projectId"], "4076"); XCTAssertEqual(meta["mock"], true)
    XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("1win-plan.json").path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("1win-cover.html").path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("1win-hero.png").path))
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["node", root.appendingPathComponent("tests/fixtures/alpha/presentation/check-archive.mjs").path, context.historyDirectory.path, history, "1win"]
    let pipe = Pipe(); process.standardOutput = pipe
    try process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    XCTAssertEqual(process.terminationStatus, 0)
    let sourceStyle = try JSONValue.parse(data)
    XCTAssertEqual(sourceStyle["name"], "示例风格")
    XCTAssertEqual(sourceStyle["heroMime"], "image/png")
    XCTAssertEqual(sourceStyle["hasDesign"], true)
    XCTAssertEqual(sourceStyle["examples"], ["cover", "three", "kpi"])
    let call = try XCTUnwrap(transport.calls.first { $0.operation == "runStream" })
    XCTAssertEqual(call.workflowId, "pc05b-style"); XCTAssertEqual(call.input["brief"], "品牌"); XCTAssertEqual(call.input["refs"], ["uploaded-ref"])
    let golden = try JSONValue.parse(Data(contentsOf: root.appendingPathComponent("tests/fixtures/alpha/presentation/golden/pure.json")))
    var expected = try XCTUnwrap(golden["skeletons"]?.objectValue)
    expected["brief"] = "品牌"; expected["refs"] = ["uploaded-ref"]
    expected["palette_json"] = "{\"colors\":[{\"hex\":\"#123456\",\"role\":\"primary\"}]}"
    for (index, id) in ["1win", "airbnb", "airtable"].enumerated() {
      expected["style_\(index + 1)"] = .string(try String(contentsOf: RunnerResources.url("design-md/\(id).md"), encoding: .utf8))
    }
    XCTAssertEqual(call.input, expected)
    XCTAssertTrue(transport.calls.contains { $0.operation == "download" && $0.input["fileId"] == "hero-1" })
  }

  func testAutoReplayIncludesDesignAndNoLibraryStyles() async throws {
    let (context, transport) = try context(); defer { try? FileManager.default.removeItem(at: context.historyDirectory) }
    let out = try await SlideStyleExecutor(mode: .auto).run(node: node("design.slideStyleAuto", params: ["brief": "自拟"]), inputs: [:], context: context)
    XCTAssertTrue(out.mock); XCTAssertEqual(out.ports["style"]?["direction"], "auto-1")
    let call = try XCTUnwrap(transport.calls.first { $0.operation == "runStream" })
    let golden = try JSONValue.parse(Data(contentsOf: root.appendingPathComponent("tests/fixtures/alpha/presentation/golden/pure.json")))
    var expected = try XCTUnwrap(golden["skeletons"]?.objectValue)
    expected["brief"] = "自拟"; expected["refs"] = []; expected["palette_json"] = ""
    XCTAssertEqual(call.input, expected)
    let history = try XCTUnwrap(out.ports["style"]?["historyId"]?.stringValue)
    XCTAssertEqual(try String(contentsOf: context.historyDirectory.appendingPathComponent("\(history)/auto-1-DESIGN.md"), encoding: .utf8), "# 自拟规范\n")
  }

  func testBrandTemplateReplayArchivesStyleThenReadsDeck() async throws {
    let (context, transport) = try context(); defer { try? FileManager.default.removeItem(at: context.historyDirectory) }
    let graph = try XCTUnwrap(GraphTemplates.template("labs-presentation")).makeDocument()
    var briefNode = try XCTUnwrap(graph.nodes.first { $0.data.defId == "io.brief" })
    let outputNode = try XCTUnwrap(graph.nodes.first { $0.data.defId == "io.output" })
    let styleNode = try XCTUnwrap(graph.nodes.first { $0.data.defId == "design.slideStyle" })
    var deckNode = try XCTUnwrap(graph.nodes.first { $0.data.defId == "design.presentation" })
    XCTAssertTrue(graph.edges.contains { $0.source == styleNode.id && $0.target == deckNode.id && $0.targetHandle == "style" })
    briefNode.data.params["value"] = "品牌内容"
    let brief = try await LocalNodeExecutor().run(node: briefNode, inputs: [:], context: context)
    let briefValue = try XCTUnwrap(brief.ports["text"])
    let style = try await SlideStyleExecutor(random: { 0 }).run(node: styleNode, inputs: ["brief": input(briefValue)], context: context)
    deckNode.data.params["pageCount"] = 2
    let deck = try await DeckExecutor().run(node: deckNode, inputs: ["brief": input(briefValue), "style": input(try XCTUnwrap(style.ports["style"]))], context: context)
    let final = try await LocalNodeExecutor().run(node: outputNode, inputs: ["result": input(try XCTUnwrap(deck.ports["presentation"]))], context: context)
    XCTAssertEqual(final.result, deck.ports["presentation"])
    XCTAssertTrue(deck.mock); XCTAssertEqual(deck.status, .review)
    let value = try XCTUnwrap(deck.ports["presentation"])
    XCTAssertEqual(value["pages"]?.arrayValue?.count, 2)
    let id = try XCTUnwrap(value["historyId"]?.stringValue)
    let dir = context.historyDirectory.appendingPathComponent(id)
    XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("deck.html").path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("p02.draft.html").path))
    let meta = try JSONValue.parse(Data(contentsOf: dir.appendingPathComponent("meta.json")))
    XCTAssertEqual(meta["kind"], "deck"); XCTAssertEqual(meta["mock"], true)
    let call = try XCTUnwrap(transport.calls.first { $0.operation == "runStream" && $0.workflowId == "pc05b-deck" })
    let three = "<section class=\"slide\" data-kind=\"three\">模拟样例三栏</section>"
    let kpi = "<section class=\"slide\" data-kind=\"kpi\">模拟样例指标</section>"
    let expected: [String: JSONValue] = [
      "brief": "品牌内容", "page_count": 2, "files": [],
      "assets_json": "{\"hero\":true,\"logo\":false,\"images\":[],\"attached_in_order\":[]}",
      "style_name": "示例风格", "design_md": .string(try String(contentsOf: RunnerResources.url("design-md/1win.md"), encoding: .utf8)),
      "page_notes": "注意对比",
      "theme_css": ".slide{background:#10253d;color:#ffffff;font:700 54px -apple-system,BlinkMacSystemFont,sans-serif;display:flex;align-items:center;justify-content:center}[data-kind=\"cover\"]{box-shadow:inset 0 -24px #34b8a2;background-image:linear-gradient(135deg,#10253d,#315d79),var(--asset-hero)}",
      "style_examples": .string("<!-- three -->\n\(three)\n\n<!-- kpi -->\n\(kpi)"),
      "examples_json": "{\"cover\":\"<section class=\\\"slide\\\" data-kind=\\\"cover\\\">模拟样例封面</section>\",\"content-three\":\"<section class=\\\"slide\\\" data-kind=\\\"three\\\">模拟样例三栏</section>\",\"kpi-number\":\"<section class=\\\"slide\\\" data-kind=\\\"kpi\\\">模拟样例指标</section>\"}"
    ]
    XCTAssertEqual(call.input, expected)
  }

  func testDeckUploadsLogoAndAttachmentsInOrder() async throws {
    let (context, transport) = try context(); defer { try? FileManager.default.removeItem(at: context.historyDirectory) }
    let style = try await SlideStyleExecutor(random: { 0 }).run(node: node("design.slideStyle", params: ["brief": "示例"]), inputs: [:], context: context)
    let deck = try await DeckExecutor().run(node: node("design.presentation", params: ["brief": "示例", "pageCount": 2]), inputs: ["style": input(try XCTUnwrap(style.ports["style"])), "logo": input(image), "attachments": input(image)], context: context)
    XCTAssertTrue(deck.mock)
    let call = try XCTUnwrap(transport.calls.first { $0.operation == "runStream" && $0.workflowId == "pc05b-deck" })
    XCTAssertEqual(call.input["files"], ["uploaded-deck-image", "uploaded-deck-image"])
    XCTAssertEqual(call.input["assets_json"], "{\"hero\":true,\"logo\":true,\"images\":[\"img-1\"],\"attached_in_order\":[\"logo\",\"img-1\"]}")
    let uploads = transport.calls.filter { $0.operation == "upload" && $0.workflowId == "pc05b-deck" }
    XCTAssertEqual(uploads.map { $0.input["file"] }, ["logo.png", "img-1.png"])
  }

  @MainActor func testReplayPagesRenderSnapshots() async throws {
    let (context, _) = try context(); defer { try? FileManager.default.removeItem(at: context.historyDirectory) }
    let style = try await SlideStyleExecutor(random: { 0 }).run(node: node("design.slideStyle", params: ["brief": "示例品牌"]), inputs: [:], context: context)
    let styleValue = try XCTUnwrap(style.ports["style"])
    let deck = try await DeckExecutor().run(node: node("design.presentation", params: ["brief": "示例品牌", "pageCount": 2]), inputs: ["style": input(styleValue)], context: context)
    let styleID = try XCTUnwrap(styleValue["historyId"]?.stringValue)
    let deckID = try XCTUnwrap(deck.ports["presentation"]?["historyId"]?.stringValue)
    let ruleDir = root.appendingPathComponent("apps/macos/.build/pc05b-tmp/snapshot-rules-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: ruleDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: ruleDir) }
    let renderer = PresentationWebRenderer(ruleStoreDirectory: ruleDir)
    let sources = [("\(styleID)/1win-cover.html", "样式封面.png"), ("\(deckID)/p01.html", "演示封面.png"), ("\(deckID)/p02.html", "演示内容.png")]
    for (path, name) in sources {
      let html = try String(contentsOf: context.historyDirectory.appendingPathComponent(path), encoding: .utf8)
      let png = try await renderer.snapshot(html: html, width: 960, height: 540)
      let bitmap = try XCTUnwrap(NSBitmapImageRep(data: png))
      XCTAssertEqual(bitmap.pixelsWide, 960); XCTAssertEqual(bitmap.pixelsHigh, 540)
      if ProcessInfo.processInfo.environment["PC05B_EVIDENCE"] == "1" {
        try png.write(to: root.appendingPathComponent("docs/evidence/PC05b/\(name)"))
      }
    }
  }

  func testIllustrationAssetAndCompositeReference() throws {
    let assets = try RunnerCatalogs.illustrations().assets
    let first = try XCTUnwrap(assets.first { $0["kind"] == "pose" })
    let second = try XCTUnwrap(assets.first { $0["kind"] == "pose" && $0["characterId"] != first["characterId"] })
    let single = try PresentationAssets.image(id: first["id"])
    XCTAssertEqual(single.mime, "image/png")
    let composite = try PresentationAssets.image(id: "poseboard_v1_" + first["id"] + "~" + second["id"])
    let pixels = try LocalImages.decode(composite.data)
    XCTAssertEqual(pixels.width, 1280); XCTAssertEqual(pixels.height, 704)
    var visible = 0
    for y in 16..<624 {
      for x in 16..<624 {
        let offset = (y * pixels.width + x) * 4
        if pixels.rgba[offset] < 230 || pixels.rgba[offset + 1] < 230 || pixels.rgba[offset + 2] < 230 { visible += 1 }
      }
    }
    XCTAssertGreaterThan(visible, 100, "合并参考图必须包含人物，不只是标签文字")
    XCTAssertThrowsError(try PresentationAssets.image(id: "poseboard_v1_" + first["id"] + "~" + first["id"]))
  }

  func testEmptyConnectedBriefHasSourceError() async throws {
    let (context, _) = try context(); defer { try? FileManager.default.removeItem(at: context.historyDirectory) }
    do { _ = try await SlideStyleExecutor().run(node: node("design.slideStyle", params: ["brief": "备用"]), inputs: ["brief": input("  ")], context: context); XCTFail("应拒绝空上游文本") }
    catch { XCTAssertEqual(error.localizedDescription, "已连接的文本内容尚不可用。") }
  }

  func testSourceRequestBodyLimit() throws {
    XCTAssertNoThrow(try PresentationIO.checkBody(["brief": "示例"], limit: 128))
    XCTAssertThrowsError(try PresentationIO.checkBody(["brief": "示例"], limit: 1)) {
      XCTAssertEqual($0.localizedDescription, "请求体过大")
    }
  }

  func testReadsLegacyFormatStyleArchive() throws {
    let old = try PresentationStyleArchive.load(history: "slidestyle-legacy", direction: "legacy", root: root.appendingPathComponent("tests/fixtures/alpha/presentation/golden/archive"))
    XCTAssertEqual(old.name, "旧格式风格")
    XCTAssertEqual(old.designMd, "# 旧格式示例规范")
    XCTAssertEqual(old.themeCss, "[data-kind=\"cover\"]{color:#112233}")
    XCTAssertEqual(old.examples.first?.1, "<section class=\"slide\" data-kind=\"cover\">旧格式示例</section>")
  }

  func testHistoricalImageFallbackAndFileOwner() async throws {
    let (context, transport) = try context(); defer { try? FileManager.default.removeItem(at: context.historyDirectory) }
    let dir = context.historyDirectory.appendingPathComponent("image-example")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let bytes = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+nmQAAAABJRU5ErkJggg==")!
    try bytes.write(to: dir.appendingPathComponent("ref.png"))
    let archived: JSONValue = ["kind": "file", "historyId": "image-example", "file": "ref.png", "fileId": "expired"]
    let owned: JSONValue = ["kind": "file", "fileId": "hero-1", "workflowId": "pc05b-style"]
    let result = try await SlideStyleExecutor(mode: .auto).run(node: node("design.slideStyleAuto", params: ["brief": "示例"]), inputs: ["refs": input([archived, owned])], context: context)
    XCTAssertTrue(result.mock)
    XCTAssertTrue(transport.calls.contains { $0.operation == "download" && $0.workflowId == "pc05b-style" && $0.input["fileId"] == "hero-1" })
    XCTAssertFalse(transport.calls.contains { $0.operation == "download" && $0.input["fileId"] == "expired" })
    XCTAssertEqual(transport.calls.filter { $0.operation == "upload" }.count, 2)
  }

  func testPartialFailureKeepsCompletedStyle() async throws {
    let (original, _) = try context(); defer { try? FileManager.default.removeItem(at: original.historyDirectory) }
    var ctx = original
    ctx.credentials = InMemoryCredentialStore(["4076/slideStyleAuto": (workflowId: "pc05b-partial", credential: .token("test"))])
    let out = try await SlideStyleExecutor(mode: .auto).run(node: node("design.slideStyleAuto", params: ["brief": "示例"]), inputs: [:], context: ctx)
    XCTAssertTrue(out.mock)
    XCTAssertEqual(out.ports["style"]?["direction"], "auto-1")
    let candidates = try XCTUnwrap(out.result?["candidates"]?.arrayValue)
    XCTAssertEqual(candidates[0]["ok"], true); XCTAssertEqual(candidates[1]["ok"], false)
    XCTAssertTrue(candidates[1]["error"]?.stringValue?.contains("其他分支失败") == true)
  }

  func testPlatformFailureMessages() async throws {
    let (original, _) = try context(); defer { try? FileManager.default.removeItem(at: original.historyDirectory) }
    for (role, mode, id) in [("slideStyle", SlideStyleExecutor.Mode.library, "design.slideStyle"), ("slideStyleAuto", .auto, "design.slideStyleAuto")] {
      var ctx = original
      ctx.credentials = InMemoryCredentialStore(["4076/\(role)": (workflowId: "pc05b-stream-example", credential: .token("test"))])
      do { _ = try await SlideStyleExecutor(mode: mode, random: { 0 }).run(node: node(id, params: ["brief": "示例"]), inputs: [:], context: ctx); XCTFail("应报告平台失败") }
      catch { XCTAssertEqual(error.localizedDescription, "PPT 样式探索失败：样例失败") }
    }
    let style = try await SlideStyleExecutor(random: { 0 }).run(node: node("design.slideStyle", params: ["brief": "示例"]), inputs: [:], context: original)
    var ctx = original
    ctx.credentials = InMemoryCredentialStore(["4076/deck": (workflowId: "pc05b-partial", credential: .token("test"))])
    do { _ = try await DeckExecutor().run(node: node("design.presentation", params: ["brief": "示例", "pageCount": 2]), inputs: ["style": input(try XCTUnwrap(style.ports["style"]))], context: ctx); XCTFail("应报告平台失败") }
    catch { XCTAssertEqual(error.localizedDescription, "整套 PPT 生成失败：其他分支失败") }
  }

  func testAssetDownloadRetriesOnce() async throws {
    let (original, base) = try context(); defer { try? FileManager.default.removeItem(at: original.historyDirectory) }
    let retry = PresentationRetryTransport(base)
    var context = original; context.alpha = retry
    let result = try await SlideStyleExecutor(random: { 0 }).run(node: node("design.slideStyle", params: ["brief": "示例"]), inputs: [:], context: context)
    XCTAssertTrue(result.mock); XCTAssertEqual(retry.downloadAttempts, 2)
  }

  func testStyleMissingCredential() async throws {
    let (original, _) = try context(); defer { try? FileManager.default.removeItem(at: original.historyDirectory) }
    var ctx = original; ctx.credentials = InMemoryCredentialStore()
    do { _ = try await SlideStyleExecutor().run(node: node("design.slideStyle", params: ["brief": "示例"]), inputs: [:], context: ctx); XCTFail("应拒绝缺少凭证") }
    catch { XCTAssertEqual(error.localizedDescription, "此项目未配置 PPT 样式探索，请在后台环境配置 ALPHA_SLIDE_STYLE_WORKFLOW_ID 与 TOKEN。") }
    ctx.credentials = InMemoryCredentialStore(["4076/slideStyle": (workflowId: "", credential: .token("test"))])
    do { _ = try await SlideStyleExecutor().run(node: node("design.slideStyle", params: ["brief": "示例"]), inputs: [:], context: ctx); XCTFail("应拒绝空工作流") }
    catch { XCTAssertEqual(error.localizedDescription, "此项目未配置 PPT 样式探索，请在后台环境配置 ALPHA_SLIDE_STYLE_WORKFLOW_ID 与 TOKEN。") }
  }
  func testAutoMissingCredential() async throws {
    let (original, _) = try context(); defer { try? FileManager.default.removeItem(at: original.historyDirectory) }
    var ctx = original; ctx.credentials = InMemoryCredentialStore()
    do { _ = try await SlideStyleExecutor(mode: .auto).run(node: node("design.slideStyleAuto", params: ["brief": "示例"]), inputs: [:], context: ctx); XCTFail("应拒绝缺少凭证") }
    catch { XCTAssertEqual(error.localizedDescription, "此项目未配置 PPT 样式探索，请在后台环境配置 ALPHA_SLIDE_STYLE_WORKFLOW_ID 与 TOKEN。") }
  }
  func testDeckMissingCredential() async throws {
    let (original, _) = try context(); defer { try? FileManager.default.removeItem(at: original.historyDirectory) }
    var ctx = original; ctx.credentials = InMemoryCredentialStore()
    let style: JSONValue = ["historyId": "slidestyle-example", "direction": "auto-1"]
    do { _ = try await DeckExecutor().run(node: node("design.presentation", params: ["brief": "示例", "pageCount": 2]), inputs: ["style": input(style)], context: ctx); XCTFail("应拒绝缺少凭证") }
    catch { XCTAssertEqual(error.localizedDescription, "此项目未配置整套 PPT 生成，请在后台环境配置 ALPHA_DECK_WORKFLOW_ID 与 TOKEN。") }
  }
}
