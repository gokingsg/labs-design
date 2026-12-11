import XCTest
import LabsProjectStore
import LabsWebsiteCore
@testable import LabsDesign

/// WC22 联调：真实 pi + WC19 规划器 + 模型，先生成白模与内容，再填写内容。需要本机 pi 与可用模型，默认跳过。
/// `LABS_WC22_LIVE=1` 启用；`LABS_WC22_MODEL` 指定模型（如 ais-switch/llm-gateway--gpt-6.2-sol）；
/// `LABS_WC22_EVIDENCE=<目录>` 写结果摘要。
@MainActor
final class WebsiteAgentLiveTests: XCTestCase {
    private struct NoPipeline: WebsitePipelining {
        func generate(_ draft: WebsiteDraft, project: WebsiteProject,
                      progress: @escaping @MainActor (WebsiteRenderProgress) -> Void) async throws -> WebsiteVersionRecord {
            throw WebsiteError("未调用")
        }
    }
    private struct NoExporter: WebsiteExporting {
        func export(_ version: WebsiteVersionRecord, _ project: WebsiteProject) throws -> WebsiteExportRecord { throw WebsiteError("未调用") }
    }

    func testGenerateThenFillWithRealPi() async throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["LABS_WC22_LIVE"] == "1", "需要本机 pi，设 LABS_WC22_LIVE=1 启用")
        let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let temp = package.appendingPathComponent(".build/wc22-live/\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: temp) }
        let previousModel = UserDefaults.standard.string(forKey: WebsiteCanvasModel.agentModelKey)
        addTeardownBlock { UserDefaults.standard.set(previousModel, forKey: WebsiteCanvasModel.agentModelKey) }
        let folder = try ProjectFolder.create(at: temp.appendingPathComponent("项目"), name: "城市展览馆")
        let project = WebsiteProject(id: folder.manifest.id, name: folder.manifest.name, root: folder.root, style: nil, writable: true)
        let runner = PiAgentRunner()
        let model = WebsiteCanvasModel(store: FileWebsiteStore(), pipeline: { NoPipeline() }, exporter: NoExporter(),
                                       agentPlanner: WebsiteAgentPlanner(), agentRunner: runner)
        model.saveDelay = .zero
        model.open(project)
        model.agentModel = env["LABS_WC22_MODEL"] ?? ""
        await model.loadAgentModels()
        XCTAssertFalse(model.agentModels.isEmpty, "应能读到 pi 的模型列表")

        var lines = ["# WC22 · 真实 pi 联调", "", "- 模型：\(model.agentModel.isEmpty ? "pi 默认" : model.agentModel)",
                     "- pi 可用模型数：\(model.agentModels.count)"]
        let clock = ContinuousClock()
        var start = clock.now
        let generated = await model.askAgent(.generate(brief: "城市展览馆官网：介绍常设展、临时展、参观信息与会员计划，面向周末带孩子的家庭。"),
                                             instructions: "语气亲切，标题简短。")
        let generateTime = clock.now - start
        let result = try XCTUnwrap(generated, "生成失败：\(model.agentState)")
        XCTAssertTrue(model.applyAgentSuggestion())
        XCTAssertFalse(model.draft.blocks.isEmpty)
        lines += ["", "## 生成白模与内容（\(generateTime)）", "", "模型回报：\(result.model)", ""]
        for block in model.draft.blocks {
            let heading = block.elements.first { $0.kind == .heading }?.text ?? ""
            lines.append("- \(block.name)（\(block.preset)）：\(heading)")
        }
        if !result.notes.isEmpty { lines += ["", "说明：" + result.notes.joined(separator: "；")] }

        start = clock.now
        let filled = await model.askAgent(.fill(blocks: [model.draft.blocks[min(1, model.draft.blocks.count - 1)].id]),
                                          instructions: "把这一块的文案改得更具体，突出亲子活动。")
        let fillTime = clock.now - start
        let fill = try XCTUnwrap(filled, "填写失败：\(model.agentState)")
        XCTAssertFalse(fill.changes.isEmpty)
        lines += ["", "## 填写内容（\(fillTime)）", ""]
        lines += fill.changes.prefix(12).map { "- \($0.field)：\($0.before) → \($0.after)" }
        XCTAssertTrue(model.applyAgentSuggestion())

        if let dir = env["LABS_WC22_EVIDENCE"] {
            try lines.joined(separator: "\n").appending("\n")
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent("真实 pi 联调.md"), atomically: true, encoding: .utf8)
        }
    }
}
