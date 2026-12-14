import LabsWebsiteCore
import LabsWebsiteRender
import XCTest
import SwiftUI
@testable import LabsDesign

private struct WC26Runner: WebsiteAgentRunning {
    var result = #"{"0":"开放日","1":"一起走进设计现场","2":"https://example.org"}"#
    func run(_ prompt: WebsiteAgentPrompt, model: String?, timeout: Duration) async throws -> WebsiteAgentReply {
        try await Task.sleep(for: .milliseconds(40))
        return WebsiteAgentReply(text: result, model: "测试替身")
    }
}

@MainActor final class WC26DesignTests: XCTestCase {
    private func setupModel(_ f: WC07Fixture, runner: any WebsiteAgentRunning = WC26Runner()) -> WebsiteCanvasModel {
        let store = f.store
        let m = WebsiteCanvasModel(store: store, pipeline: { WebsitePipeline(store: store, renderer: WKWebsiteRenderer()) },
                                   exporter: WebsiteExporter(store: store), agentRunner: runner)
        m.open(f.project)
        var block = m.draft.blocks[0]
        block.elements[0].text = ""
        block.elements[1].text = ""
        block.elements[2].href = ""
        XCTAssertTrue(m.apply(.replaceBlocks([block])))
        m.stage = .design
        return m
    }

    func testMergeConcurrentChangesAndUndo() async throws {
        let f = try WC07Fixture()
        let m = setupModel(f)
        defer { m.close(); f.dispose() }
        let task = Task { await m.autoFillDesign() }
        await Task.yield()
        for _ in 0..<100 where !m.fillingDesign { await Task.yield() }
        XCTAssertTrue(m.fillingDesign)
        var block = m.draft.blocks[0]
        block.elements[0].text = "手写标题"
        block.layout.columns = 3
        XCTAssertTrue(m.apply(.replaceBlocks([block])))
        m.select(block: f.blockID)
        let before = m.draft.blocks
        await task.value
        let current = m.draft.blocks[0]
        XCTAssertEqual(current.elements[0].text, "手写标题")
        XCTAssertEqual(current.elements[1].text, "一起走进设计现场")
        XCTAssertEqual(current.elements[2].text, "查看安排")
        XCTAssertEqual(current.elements[2].href, "")
        XCTAssertEqual(current.layout, before[0].layout)
        XCTAssertEqual(m.selection.block, f.blockID)
        m.undo()
        XCTAssertEqual(m.draft.blocks, before)
    }

    func testOnlyKnownAnchorsAndProtectPendingInput() async throws {
        let f = try WC07Fixture()
        let m = setupModel(f)
        defer { m.close(); f.dispose() }
        var draft = m.draft
        var ids = WebsiteIDGenerator.sequential(start: 200)
        let next = try XCTUnwrap(BlockPresets.makeBlock("text", ids: &ids))
        draft.blocks.append(next)
        let plan = WebsiteAutoFill(draft: draft, project: "设计开放日")
        let bad = try plan.merge(#"{"2":"https://example.org"}"#, into: draft)
        XCTAssertEqual(bad.count, 0)
        let invented = try plan.merge(#"{"0":"2025 设计开放日","1":"上午 10:00"}"#, into: draft)
        XCTAssertEqual(invented.count, 0)
        let json = "{\"2\":\"#\(next.id)\"}"
        let good = try plan.merge(json, into: draft)
        XCTAssertEqual(good.blocks[0].elements[2].href, "#" + next.id)
        let skipped = try plan.merge(json, into: draft) { _, key in key == .href }
        XCTAssertEqual(skipped.count, 0)
    }

    func testLeaveAndFailure() async throws {
        let f = try WC07Fixture()
        let m = setupModel(f)
        defer { m.close(); f.dispose() }
        let before = m.draft.blocks
        let task = Task { await m.autoFillDesign() }
        await Task.yield()
        m.stage = .content
        await task.value
        XCTAssertEqual(m.draft.blocks, before)
        m.close()
        let failed = setupModel(f, runner: WC26Runner(result: "无结果"))
        defer { failed.close() }
        await failed.autoFillDesign()
        XCTAssertTrue(failed.canEdit)
        XCTAssertNil(failed.lastError)
        XCTAssertNotNil(failed.fillMessage)
        XCTAssertEqual(failed.stage, .design)
    }

    func testSaveIncompleteDesign() async throws {
        let f = try WC07Fixture()
        let m = setupModel(f)
        defer { m.close(); f.dispose() }
        await m.autoFillDesign()
        XCTAssertFalse(m.blockingIssues.isEmpty)
        await m.generate(designDraft: true)
        let version = try XCTUnwrap(m.currentVersion, "\(m.renderState)")
        XCTAssertFalse(version.exportable)
        XCTAssertEqual(version.widths, WebsiteWidths.all)
        let files = WebsiteVersionFiles(project: f.project, version: version)
        let html = try String(contentsOf: XCTUnwrap(files.folder).appendingPathComponent("index.html"), encoding: .utf8)
        XCTAssertTrue(html.contains("查看安排"))
        XCTAssertFalse(html.contains("待补"))
        for width in WebsiteWidths.all {
            let data = try files.screenshotData(width)
            XCTAssertGreaterThan(data.count, 1000)
            if let path = ProcessInfo.processInfo.environment["LABS_WC26_EVIDENCE"] {
                try data.write(to: URL(fileURLWithPath: path).appendingPathComponent("draft-\(width).png"))
            }
        }
        var block = m.draft.blocks[0]
        block.elements[2].href = "#" + block.id
        XCTAssertTrue(m.apply(.replaceBlocks([block])))
        await m.generate(designDraft: true)
        XCTAssertTrue(try XCTUnwrap(m.currentVersion).exportable)
    }

    func testDesignStageStartsFillWithInvalidInput() async throws {
        let f = try WC07Fixture()
        let m = setupModel(f)
        defer { m.close(); f.dispose() }
        m.stage = .content
        let target = WebsiteContentTarget(block: f.blockID, element: f.buttonID)
        m.contentEdits.input("暂未确定", field: WebsiteContentField.element(.button)[1], at: target, model: m)
        m.stage = .design
        let host = NSHostingView(rootView: WebsiteDesignStage(model: m))
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 900, height: 720),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil); window.contentView = nil }
        for _ in 0..<80 where m.fillMessage == nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(m.draft.blocks[0].elements[0].text, "开放日")
        XCTAssertNotNil(m.contentEdits.pendingIssue)
        XCTAssertNil(m.lastError)
        var proposal = m.draft
        proposal.blocks[0].layout.columns = 3
        XCTAssertTrue(m.applyDesign(proposal))
        await m.generate(designDraft: true)
        XCTAssertNotNil(m.currentVersion)
        XCTAssertNotNil(m.contentEdits.pendingIssue)
    }

    func testWireframeWithoutImageOrVerifiedNumbers() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        var draft = f.model.draft
        var ids = WebsiteIDGenerator.sequential()
        draft.blocks = BlockPresets.basicWireframe(ids: &ids)
        let plan = WebsiteAutoFill(draft: draft, project: f.project.name)
        XCTAssertFalse(plan.slots.contains { $0.field.id == .meta })
        let style = try XCTUnwrap(f.model.style)
        let preview = SiteBuilder.preview(draft: draft, style: style, projectName: "设计开放日") { _ in nil }
        let files = SiteBuilder.files(draft: draft, style: style, projectName: "设计开放日") { _ in nil }
        XCTAssertTrue(preview.html.contains("cover-art"))
        XCTAssertTrue(files.html.contains("cover-art"))
        XCTAssertEqual(preview.css, files.css)
    }

    func testLiveWireframe() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LABS_WC26_LIVE"] == "1")
        let f = try WC07Fixture()
        let m = setupModel(f, runner: PiAgentRunner())
        defer { m.close(); f.dispose() }
        var ids = WebsiteIDGenerator.sequential()
        let blocks = BlockPresets.basicWireframe(ids: &ids)
        XCTAssertTrue(m.apply(.replaceBlocks(blocks)))
        let before = WebsiteAutoFill(draft: m.draft, project: f.project.name).slots.count
        await m.autoFillDesign()
        let after = WebsiteAutoFill(draft: m.draft, project: f.project.name).slots.count
        print("基础白模补写 \(before - after) / \(before) 项")
        XCTAssertLessThan(after, before / 2)
        XCTAssertEqual(m.draft.blocks.map(\.id), blocks.map(\.id))
        await m.generate(designDraft: true)
        let version = try XCTUnwrap(m.currentVersion)
        XCTAssertEqual(version.widths, WebsiteWidths.all)
        if let path = ProcessInfo.processInfo.environment["LABS_WC26_EVIDENCE"] {
            let files = WebsiteVersionFiles(project: f.project, version: version)
            for width in WebsiteWidths.all {
                try files.screenshotData(width).write(to: URL(fileURLWithPath: path).appendingPathComponent("live-\(width).png"))
            }
        }
    }

    func testLiveFill() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LABS_WC26_LIVE"] == "1")
        let f = try WC07Fixture()
        let m = setupModel(f, runner: PiAgentRunner())
        defer { m.close(); f.dispose() }
        await m.autoFillDesign()
        XCTAssertFalse(m.draft.blocks[0].elements[0].text.isEmpty)
        XCTAssertFalse(m.draft.blocks[0].elements[1].text.isEmpty)
        XCTAssertEqual(m.draft.blocks[0].elements[2].text, "查看安排")
    }
}
