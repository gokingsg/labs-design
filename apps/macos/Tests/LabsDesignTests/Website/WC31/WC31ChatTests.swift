import AppKit
import LabsWebsiteCore
import SwiftUI
import XCTest
@testable import LabsDesign

private actor WC31Runner: WebsiteAgentRunning {
    var replies: [String]
    var prompts: [String] = []
    init(_ replies: [String]) { self.replies = replies }
    func run(_ prompt: WebsiteAgentPrompt, model: String?, timeout: Duration) async throws -> WebsiteAgentReply {
        prompts.append(prompt.user)
        try await Task.sleep(for: .milliseconds(60))
        return .init(text: replies.removeFirst(), model: "测试替身")
    }
}

@MainActor final class WC31ChatTests: XCTestCase {
    private let change = ##"{"message":"修改首屏和风格","appearance":{"accent":"#006655","titleSize":72},"blocks":[{"id":"blk_00000001","layout":{"align":"center"},"fields":[{"element":1,"text":"欢迎来访"},{"element":5,"item":1,"title":"作品"}]},{"insert":"text","at":1,"fields":[{"element":1,"text":"新栏目"}]}]}"##
    private func setup(_ f: WC07Fixture, _ runner: any WebsiteAgentRunning) -> WebsiteCanvasModel {
        let store = f.store
        let model = WebsiteCanvasModel(store: store, pipeline: { WebsitePipeline(store: store, renderer: WKWebsiteRenderer()) },
                                       exporter: WebsiteExporter(store: store), agentPlanner: WebsiteAgentPlanner(), agentRunner: runner)
        model.open(f.project)
        model.stage = .design
        model.select(block: f.blockID)
        return model
    }

    private func send(_ text: String, _ model: WebsiteCanvasModel) async throws {
        let chat = model.designChat
        chat.input = text
        chat.send(model)
        for _ in 0..<2500 {
            if !chat.running { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        chat.cancel()
        throw WebsiteError("等待回复超时")
    }

    func testWholePageFollowUpAndUndo() async throws {
        let f = try WC07Fixture()
        let pi = WC31Runner([change, #"{"message":"保留布局，仅调整标题","blocks":[{"id":"blk_00000001","fields":[{"element":1,"text":"再次来访"}]}]}"#])
        let m = setup(f, pi)
        defer { m.close(); f.dispose() }
        let initial = m.draft
        try await send("添加栏目，调整首屏", m)
        XCTAssertNil(m.designChat.failure)
        XCTAssertEqual(m.draft.blocks.first?.elements.first?.text, "新栏目")
        XCTAssertEqual(m.block(f.blockID)?.elements.last?.items.first?.title, "作品")
        XCTAssertEqual(m.block(f.blockID)?.elements[3].asset, f.imageReference)
        XCTAssertEqual(m.draft.appearance?.titleSize, 72)
        XCTAssertEqual(m.selection.block, f.blockID)
        XCTAssertTrue(m.designChat.messages.last?.note.contains("主标题 72 px") == true)
        m.designChat.local = true
        try await send("再改一下标题", m)
        XCTAssertEqual(m.block(f.blockID)?.elements.first?.text, "再次来访")
        let prompts = await pi.prompts
        XCTAssertTrue(prompts.last?.contains("添加栏目，调整首屏") == true)
        XCTAssertTrue(prompts.last?.contains("欢迎来访") == true)
        XCTAssertFalse(prompts.joined().contains("asset:"))
        m.designChat.undo(m)
        XCTAssertEqual(m.block(f.blockID)?.elements.first?.text, "欢迎来访")
        m.undo()
        XCTAssertEqual(m.draft.blocks, initial.blocks)
        XCTAssertEqual(m.draft.appearance, initial.appearance)
    }

    func testInvalidScopeOrFieldIsAtomic() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        let draft = f.model.draft
        XCTAssertThrowsError(try WebsiteChatEdit.decode(change).applying(to: draft, scope: f.blockID))
        for bad in [#"{"message":"错","appearance":{"bodySize":333}}"#,
                    #"{"message":"错","blocks":[{"id":"blk_00000001","layout":{"columns":10}}]}"#,
                    #"{"message":"错","blocks":[{"id":"blk_00000001","fields":[{"element":3,"href":"https://example.org"}]}]}"#,
                    #"{"message":"错","blocks":[{"id":"not-found"}]}"#, "无效输出"] {
            XCTAssertThrowsError(try WebsiteChatEdit.decode(bad).applying(to: draft, scope: nil))
        }
    }

    func testCancellationManualChangeAndProjectReset() async throws {
        let f = try WC07Fixture()
        let m = setup(f, WC31Runner([change, change, change]))
        defer { m.close(); f.dispose() }
        let c = m.designChat
        c.input = "改版"
        c.send(m)
        XCTAssertTrue(m.apply(.renameBlock(f.blockID, name: "手动名称")))
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNotNil(c.failure)
        XCTAssertEqual(m.draft.blocks.first?.name, "手动名称")
        c.retry(m)
        c.cancel()
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(m.draft.blocks.count, 1)
        c.input = "重试"
        c.send(m)
        m.open(f.project)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertTrue(c.messages.isEmpty)
        XCTAssertNil(m.draft.appearance)
    }

    func testRemovalRequiresConfirmation() async throws {
        let f = try WC07Fixture()
        let m = setup(f, WC31Runner([#"{"message":"已删除","blocks":[{"id":"blk_00000001","remove":true}]}"#]))
        defer { m.close(); f.dispose() }
        try await send("删除首屏", m)
        XCTAssertNotNil(m.designChat.pending)
        XCTAssertEqual(m.draft.blocks.count, 1)
        m.designChat.confirm(m)
        XCTAssertTrue(m.draft.blocks.isEmpty)
        m.undo()
        XCTAssertEqual(m.draft.blocks.count, 1)
    }

    func testCompactModelMenu() async throws {
        XCTAssertEqual(WebsiteChatSidebar.modelLabel(""), "本机默认模型")
        XCTAssertEqual(WebsiteChatSidebar.modelLabel("minimax-cn/MiniMax-M4"), "MiniMax-M4")
        XCTAssertEqual(WebsiteChatSidebar.modelLabel("local"), "local")
        guard let dir = ProcessInfo.processInfo.environment["LABS_WC32_EVIDENCE"] else { return }
        let f = try WC07Fixture()
        let m = setup(f, WC31Runner([]))
        let original = m.agentModel
        defer { m.agentModel = original; m.close(); f.dispose() }
        let view = WebsiteChatSidebar(model: m, chat: m.designChat).frame(width: 300, height: 560).environment(\.colorScheme, .light)
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 300, height: 560),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil); window.contentView = nil }
        for id in ["minimax-cn/MiniMax-M4", "provider/" + String(repeating: "long-model-", count: 8)] {
            m.agentModel = id
            try await Task.sleep(for: .milliseconds(850))
            XCTAssertEqual(m.agentModel, id)
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            let file = id.hasPrefix("minimax") ? "模型选择.png" : "长名称.png"
            try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent(file))
        }
    }

    func testLivePiAndPreviewToZIP() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LABS_WC31_LIVE"] == "1")
        let f = try WC07Fixture(includeWarning: false)
        let m = setup(f, PiAgentRunner())
        defer { m.close(); f.dispose() }
        let library = ProjectLibrary(locations: nil)
        let page = WebsitePageHost.page(model: m, library: library, projectID: f.project.id)
            .environmentObject(library).environment(\.colorScheme, .light)
        let host = NSHostingView(rootView: page)
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 1280, height: 800),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil); window.contentView = nil }
        func capture(_ title: String) async throws {
            try await Task.sleep(for: .milliseconds(900))
            guard let dir = ProcessInfo.processInfo.environment["LABS_WC31_EVIDENCE"] else { return }
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent(title + ".png"))
        }
        try await capture("设计对话")
        try await send("把主标题改为「走进设计现场」，标题字号调到 72，首屏整体居中。", m)
        XCTAssertNil(m.designChat.failure, m.designChat.failure ?? "")
        XCTAssertEqual(m.draft.appearance?.titleSize, 72)
        XCTAssertEqual(m.draft.blocks.first?.layout.align, .center)
        XCTAssertEqual(m.draft.blocks.first?.elements.first?.text, "走进设计现场")
        try await send("保留刚才的排版，把主标题字号再减小 8，强调色改为 #156A59。", m)
        XCTAssertNil(m.designChat.failure, m.designChat.failure ?? "")
        XCTAssertEqual(m.draft.appearance?.titleSize, 64)
        XCTAssertEqual(m.draft.appearance?.accent?.uppercased(), "#156A59")
        try await capture("两轮修改")
        await m.generate(designDraft: true)
        let file = try await m.exportCurrentVersion()
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        m.open(f.project)
        XCTAssertEqual(m.draft.appearance?.titleSize, 64)
        XCTAssertEqual(m.draft.blocks.first?.elements.first?.text, "走进设计现场")
    }
}
