import AppKit
import XCTest
import LabsProjectStore
import LabsWebsiteCore
@testable import LabsDesign

/// WC18：AI 助手的模型契约（替身提示词构造 / 解析与替身 pi）。
@MainActor
final class WebsiteAgentModelTests: XCTestCase {
    private struct NoPipeline: WebsitePipelining {
        func generate(_ draft: WebsiteDraft, project: WebsiteProject,
                      progress: @escaping @MainActor (WebsiteRenderProgress) -> Void) async throws -> WebsiteVersionRecord {
            throw WebsiteError("未调用")
        }
    }
    private struct NoExporter: WebsiteExporting {
        func export(_ version: WebsiteVersionRecord, _ project: WebsiteProject) throws -> WebsiteExportRecord { throw WebsiteError("未调用") }
    }
    private struct OneSource: WebsiteSourceStoring {
        let source: WebsiteSource
        func list(_ project: WebsiteProject) throws -> [WebsiteSource] { [source] }
        func save(_ extraction: WebsiteSourceExtraction, record: WebsiteSourceRecord, screenshot: Data?, thumbnail: Data?,
                  _ project: WebsiteProject) throws -> WebsiteSource { source }
        func delete(_ sourceID: String, _ project: WebsiteProject) throws {}
    }

    /// 替身：generate 产出一个首屏（标题取回答文字，图片待填 img_1）；fill 把第一个标题改成回答文字。
    private struct FakePlanner: WebsiteAgentPlanning {
        func prompt(for request: WebsiteAgentRequest) throws -> WebsiteAgentPrompt {
            if case .generate(let brief) = request.task, brief.trimmingCharacters(in: .whitespaces).isEmpty {
                throw WebsiteAgentError(.invalidRequest, "请先写一句网站简述。")
            }
            return WebsiteAgentPrompt(system: "系统", user: "{\"source\":\"\(request.source?.id ?? "")\"}")
        }
        func parse(_ text: String, model: String, prompt: WebsiteAgentPrompt, request: WebsiteAgentRequest,
                   ids: inout WebsiteIDGenerator) throws -> WebsiteAgentResult {
            guard text != "坏" else { throw WebsiteAgentError(.invalidResponse, "Pi 的回答格式无效，请重试。") }
            switch request.task {
            case .generate:
                var block = BlockPresets.makeBlock("hero-split", ids: &ids)!
                let h = block.elements.firstIndex { $0.kind == .heading }!
                block.elements[h].text = text
                let image = block.elements.first { $0.kind == .image }!
                return WebsiteAgentResult(task: request.task, blocks: [block],
                                          pendingImages: request.source == nil ? [:] : ["\(block.id)/\(image.id)": "img_1"],
                                          model: model)
            case .fill:
                var blocks = request.draft.blocks
                let h = blocks[0].elements.firstIndex { $0.kind == .heading }!
                let before = blocks[0].elements[h].text
                blocks[0].elements[h].text = text
                return WebsiteAgentResult(task: request.task, blocks: blocks,
                                          changes: [WebsiteAgentChange(block: blocks[0].id, element: blocks[0].elements[h].id,
                                                                       field: "text", before: before, after: text)],
                                          model: model)
            }
        }
    }

    private final class FakeRunner: WebsiteAgentRunning, @unchecked Sendable {
        var reply = "新标题"
        var error: WebsiteAgentError?
        var delay: Duration = .zero
        var calls: [(model: String?, timeout: Duration)] = []
        func run(_ prompt: WebsiteAgentPrompt, model: String?, timeout: Duration) async throws -> WebsiteAgentReply {
            calls.append((model, timeout))
            if delay > .zero { try await Task.sleep(for: delay) }
            if let error { throw error }
            return WebsiteAgentReply(text: reply, model: "test/model")
        }
    }

    private func png() throws -> Data {
        let image = NSImage(size: CGSize(width: 64, height: 48))
        image.lockFocus(); NSColor.systemTeal.setFill(); NSRect(x: 0, y: 0, width: 64, height: 48).fill(); image.unlockFocus()
        return try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation))?.representation(using: .png, properties: [:]))
    }

    private func setUp(runner: FakeRunner, agent: Bool = true) throws -> (WebsiteCanvasModel, WebsiteProject) {
        UserDefaults.standard.removeObject(forKey: WebsiteCanvasModel.agentModelKey)
        addTeardownBlock { UserDefaults.standard.removeObject(forKey: WebsiteCanvasModel.agentModelKey) }
        let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let temp = package.appendingPathComponent(".build/wc18-tmp/\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: temp) }
        let folder = try ProjectFolder.create(at: temp.appendingPathComponent("项目"), name: "AI 网站")
        let project = WebsiteProject(id: folder.manifest.id, name: folder.manifest.name, root: folder.root, style: nil, writable: true)
        let sourceFolder = temp.appendingPathComponent("src_0001", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceFolder.appendingPathComponent("images"), withIntermediateDirectories: true)
        try png().write(to: sourceFolder.appendingPathComponent("images/b.png"))
        let kit = WebsiteSourceKit(texts: [SourceText(id: "txt_1", role: .heading, level: 1, text: "来源标题")],
                                   images: [SourceImage(id: "img_1", file: "images/b.png", mime: "image/png",
                                                        width: 64, height: 48, alt: "主图", bytes: 100)])
        let record = WebsiteSourceRecord(id: "src_0001", url: "https://example.com", finalURL: "https://example.com",
                                         title: "示例", capturedAt: Date(), status: .complete,
                                         counts: .init(texts: 1, icons: 0, images: 1, colors: 0))
        let model = WebsiteCanvasModel(store: FileWebsiteStore(), pipeline: { NoPipeline() }, exporter: NoExporter(),
                                       ids: .sequential(), sources: OneSource(source: WebsiteSource(record: record, kit: kit, folder: sourceFolder)),
                                       agentPlanner: agent ? FakePlanner() : nil, agentRunner: agent ? runner : nil)
        model.saveDelay = .zero
        model.open(project)
        return (model, project)
    }

    func testGenerateWithSourcePreviewsThenAppliesInOneUndo() async throws {
        let runner = FakeRunner()
        let (model, _) = try setUp(runner: runner)
        XCTAssertTrue(model.canUseAgent)
        model.stage = .content
        let result = await model.askAgent(.generate(brief: "城市展览官网"), instructions: "语气克制", sourceID: "src_0001")
        XCTAssertNotNil(result)
        XCTAssertEqual(runner.calls.first?.timeout, .seconds(180))
        XCTAssertNil(runner.calls.first?.model, "未设模型时用 pi 默认模型")
        XCTAssertEqual(model.agentState, .idle)
        XCTAssertEqual(model.agentSuggestion?.model, "test/model")
        XCTAssertTrue(model.draft.blocks.isEmpty, "采用前草稿不变")

        XCTAssertTrue(model.applyAgentSuggestion())
        XCTAssertNil(model.agentSuggestion)
        XCTAssertEqual(model.stage, .wireframe, "生成后回到白模")
        XCTAssertEqual(model.draft.blocks.count, 1)
        let image = try XCTUnwrap(model.draft.blocks[0].elements.first { $0.kind == .image })
        XCTAssertNotNil(image.asset, "来源图片导入项目素材并填回")
        XCTAssertTrue(model.availableAssets.contains(image.asset!))
        model.undo()
        XCTAssertTrue(model.draft.blocks.isEmpty, "一次撤销还原")
    }

    func testFillKeepsStructureAndUsesModelAndTimeout() async throws {
        let runner = FakeRunner()
        let (model, _) = try setUp(runner: runner)
        XCTAssertTrue(model.apply(.insertBlock(preset: "hero-split", at: 0)))
        let original = model.draft.blocks
        model.agentModel = "anthropic/claude"
        runner.reply = "填好的标题"
        let result = await model.askAgent(.fill(blocks: []))
        XCTAssertEqual(result?.changes.first?.after, "填好的标题")
        XCTAssertEqual(runner.calls.first?.model, "anthropic/claude")
        XCTAssertEqual(runner.calls.first?.timeout, .seconds(120))
        XCTAssertTrue(model.applyAgentSuggestion())
        XCTAssertEqual(model.draft.blocks.map(\.id), original.map(\.id), "填写不改结构")
        XCTAssertEqual(model.stage, .content, "在白模里填写后进入内容阶段")
    }

    func testFailuresDiscardAndUnavailable() async throws {
        let runner = FakeRunner()
        let (model, _) = try setUp(runner: runner)
        _ = await model.askAgent(.generate(brief: "  "))
        XCTAssertEqual(model.agentState, .failed("请先写一句网站简述。"))
        XCTAssertTrue(runner.calls.isEmpty, "请求不合法时不启动 pi")
        model.clearAgentFailure()
        XCTAssertEqual(model.agentState, .idle)

        runner.error = WebsiteAgentError(.notInstalled, "没有找到本机 Pi。")
        _ = await model.askAgent(.generate(brief: "官网"))
        XCTAssertEqual(model.agentState, .failed("没有找到本机 Pi。"))

        runner.error = nil; runner.reply = "坏"
        _ = await model.askAgent(.generate(brief: "官网"))
        XCTAssertEqual(model.agentState, .failed("Pi 的回答格式无效，请重试。"))
        XCTAssertNil(model.agentSuggestion)

        runner.reply = "好"
        _ = await model.askAgent(.generate(brief: "官网"))
        XCTAssertNotNil(model.agentSuggestion)
        model.discardAgentSuggestion()
        XCTAssertNil(model.agentSuggestion)
        XCTAssertTrue(model.draft.blocks.isEmpty)

        let (plain, _) = try setUp(runner: FakeRunner(), agent: false)
        XCTAssertFalse(plain.canUseAgent)
        let none = await plain.askAgent(.generate(brief: "官网"))
        XCTAssertNil(none)
    }

    func testCancelReturnsToIdle() async throws {
        let runner = FakeRunner()
        runner.delay = .seconds(5)
        let (model, _) = try setUp(runner: runner)
        let task = Task { await model.askAgent(.generate(brief: "官网")) }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(model.agentState, .running(.generate(brief: "官网")))
        model.cancelAgent()
        let result = await task.value
        XCTAssertNil(result)
        XCTAssertEqual(model.agentState, .idle)
        XCTAssertNil(model.agentSuggestion)
    }

    func testPiModelTableParsing() {
        let table = """
        provider    model                             context  max-out  thinking  images
        ais-switch  llm-gateway--gpt-6.2-sol          262.1K   32.8K    no        yes
        anthropic   claude-fable-5                    1M       128K     yes       yes
        ais-switch  llm-gateway--gpt-6.2-sol          262.1K   32.8K    no        yes
        """
        XCTAssertEqual(PiAgentRunner.parseModelTable(table), ["ais-switch/llm-gateway--gpt-6.2-sol", "anthropic/claude-fable-5"])
        XCTAssertTrue(PiAgentRunner.parseModelTable("").isEmpty)
    }
}
