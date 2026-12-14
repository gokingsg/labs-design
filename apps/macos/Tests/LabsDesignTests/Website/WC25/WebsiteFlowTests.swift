import AppKit
import LabsWebsiteCore
import LabsWebsiteRender
import SwiftUI
import WebKit
import XCTest
@testable import LabsDesign

@MainActor final class WC25WebsiteFlowTests: XCTestCase {
    func testLegacyMigrationStyleAndSnapshot() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        var legacy = f.model.draft
        legacy.schemaVersion = 1
        legacy.style = nil
        try f.store.saveDraft(legacy, f.project)
        let url = f.project.root.appendingPathComponent(".labs/website.json")
        let data = try Data(contentsOf: url)
        f.model.open(f.project)
        XCTAssertEqual(f.model.draft.schemaVersion, 2)
        XCTAssertEqual(f.model.draft.blocks, legacy.blocks)
        XCTAssertNil(f.model.draft.appearance)
        XCTAssertEqual(try Data(contentsOf: url), data)
        var styled = f.model.draft
        var look = WebsiteAppearance()
        look.titleSize = 72
        look.accent = "#813954"
        look.bodySize = 19
        look.spacing = 24
        look.serif = true
        styled.appearance = look
        styled.blocks[0].layout.crop = .portrait
        XCTAssertTrue(f.model.applyDesign(styled))
        f.model.flushSave()
        f.model.open(f.project)
        XCTAssertTrue(f.model.draft.sameDesign(as: styled))
        await f.model.generate()
        let version = try XCTUnwrap(f.model.currentVersion)
        var project = f.project
        project.style = "ant-design-web"
        f.model.open(project)
        XCTAssertNil(f.model.currentVersion)
        f.model.restore(version.id)
        XCTAssertEqual(f.model.style?.id, "editorial")
        XCTAssertEqual(f.model.draft.appearance, look)
        XCTAssertEqual(f.model.draft.blocks[0].layout.crop, .portrait)
        XCTAssertEqual(f.model.currentVersion?.id, version.id)
        let files = SiteBuilder.files(draft: styled, style: try XCTUnwrap(f.model.style), projectName: "测试示例") { _ in nil }
        XCTAssertTrue(files.css.contains("--h1: 72.00px"))
        XCTAssertTrue(files.css.contains("--accent: #813954"))
        XCTAssertTrue(files.html.contains("crop--portrait"))
    }

    func testPreviewCanBeIncompleteWithoutCreatingVersions() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        let target = WebsiteContentTarget(block: f.blockID, element: f.buttonID)
        f.model.stage = .content
        let field = WebsiteContentField.element(.button)[1]
        f.model.contentEdits.input("", field: field, at: target, model: f.model)
        f.model.stage = .design
        let draft = f.model.draft
        XCTAssertFalse(f.model.blockingIssues.isEmpty)
        let project = f.project
        let site = try await Task.detached { try WebsitePreviewSite(draft, project: project) }.value
        let html = try String(contentsOf: site.folder.appendingPathComponent("index.html"), encoding: .utf8)
        XCTAssertTrue(html.contains("data-placeholder"))
        XCTAssertFalse(SiteBuilder.files(draft: draft, style: try XCTUnwrap(f.model.style), projectName: "测试示例") { _ in nil }.html.contains("data-placeholder"))
        XCTAssertTrue(try f.store.versions(project).isEmpty)
        await f.model.generate()
        XCTAssertTrue(f.model.versions.isEmpty)
        f.model.stage = .content
        f.model.contentEdits.input("错误链接", field: field, at: target, model: f.model)
        XCTAssertFalse(f.model.finishContentEditing())
        f.model.contentEdits.input("#" + f.blockID, field: field, at: target, model: f.model)
        XCTAssertTrue(f.model.finishContentEditing())
    }

    func testAnchorReorderDuplicateAndRemoval() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        let m = f.model
        XCTAssertTrue(m.apply(.duplicateBlock(f.blockID)))
        let copy = try XCTUnwrap(m.selectedBlock)
        XCTAssertEqual(copy.elements.first { $0.kind == .button }?.href, "#" + copy.id)
        m.stage = .content
        XCTAssertTrue(WebsiteCanvasDrop.moveBlock(copy.id, toGap: 0, model: m))
        XCTAssertTrue(m.apply(.renameBlock(copy.id, name: "新标题")))
        var link = try XCTUnwrap(m.block(f.blockID)?.elements.first { $0.kind == .button })
        link.href = "#" + copy.id
        XCTAssertTrue(m.apply(.updateElement(block: f.blockID, link)))
        XCTAssertTrue(m.draft.deliveryIssues.isEmpty)
        XCTAssertTrue(m.apply(.removeBlock(copy.id)))
        XCTAssertEqual(m.blockingIssues.first?.element, link.id)
        await m.generate()
        XCTAssertTrue(m.versions.isEmpty)
        m.undo()
        XCTAssertTrue(m.blockingIssues.isEmpty)
        let prev = m.draft
        let options = WebsiteDesignOption.builtins(prev)
        XCTAssertEqual(options.count, 3)
        XCTAssertTrue(m.applyDesign(options[1].draft, only: copy.id))
        XCTAssertEqual(m.draft.blocks[1], prev.blocks[1])
        XCTAssertEqual(m.draft.blocks[0].elements, prev.blocks[0].elements)
        XCTAssertNil(m.draft.appearance)
        m.undo()
        XCTAssertTrue(m.draft.sameDesign(as: prev))
    }

    func testHiddenContentIsReversible() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        var draft = f.model.draft
        let i = try XCTUnwrap(draft.blocks[0].elements.firstIndex { $0.id == f.groupID })
        draft.blocks[0].elements[i].items[0].href = "#missing"
        draft.blocks[0].elements[i].display = .gallery
        let files = SiteBuilder.files(draft: draft, style: try XCTUnwrap(f.model.style), projectName: "测试示例") { _ in nil }
        XCTAssertFalse(files.html.contains("展出作品"))
        XCTAssertFalse(files.html.contains("#missing"))
        XCTAssertEqual(draft.deliveryIssues.map(\.field), ["asset"])
        draft.blocks[0].elements[i].display = .cards
        XCTAssertEqual(draft.displayed.blocks[0].elements[i].items[0].title, "展出作品")
        XCTAssertEqual(draft.deliveryIssues.map(\.field), ["href"])
    }

    func testDesignResponseIsBoundToOriginalIDs() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        let draft = f.model.draft
        let layouts = ["stack", "split", "bar"].map {
            """
            {"title":"测试示例","layouts":[{"id":"\(f.blockID)","arrangement":"\($0)","align":"center","mediaSide":"end","columns":2,"width":"regular","spacing":"regular","surface":"plain"}]}
            """
        }
        let json = "[" + layouts.joined(separator: ",") + "]"
        let options = try WebsiteDesignOption.parse(json, draft: draft, selected: nil)
        XCTAssertEqual(options.count, 3)
        XCTAssertTrue(options.allSatisfy { $0.draft.blocks[0].elements == draft.blocks[0].elements })
        XCTAssertThrowsError(try WebsiteDesignOption.parse(json.replacingOccurrences(of: f.blockID, with: "missing"), draft: draft, selected: nil))
        XCTAssertThrowsError(try WebsiteDesignOption.parse(json.replacingOccurrences(of: ":2,", with: ":12,"), draft: draft, selected: nil))
    }

    func testLiveDesignOptions() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LABS_WC25_LIVE"] == "1", "未启用本机 pi 联调")
        let f = try WC07Fixture()
        defer { f.dispose() }
        let draft = f.model.draft
        let prompt = try WebsiteDesignOption.prompt(draft, instructions: "展览首屏，分别突出留白、竖版海报和通栏照片。", selected: f.blockID)
        let reply = try await PiAgentRunner().run(prompt, model: ProcessInfo.processInfo.environment["LABS_WC25_MODEL"], timeout: .seconds(120))
        let options = try WebsiteDesignOption.parse(reply.text, draft: draft, selected: f.blockID)
        XCTAssertEqual(options.count, 3)
        print("本机 pi 联调", reply.model, options.map(\.title))
    }
}

extension WC25WebsiteFlowTests {
    func testRealWebViewRefreshWidthAndPageContent() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        let m = f.model
        m.stage = .design
        let host = NSHostingView(rootView: WebsiteDesignStage(model: m))
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 900, height: 720),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil); window.contentView = nil }
        func find(_ view: NSView) -> WKWebView? {
            if let web = view as? WKWebView { return web }
            for child in view.subviews { if let web = find(child) { return web } }
            return nil
        }
        func evaluate(_ web: WKWebView, _ code: String) async throws -> Any? {
            try await withCheckedThrowingContinuation { continuation in
                web.callAsyncJavaScript(code, arguments: [:], in: nil, in: .defaultClient) {
                    continuation.resume(with: $0.map(Optional.some))
                }
            }
        }
        func waitUntilVisible(_ expected: String) async throws -> WKWebView {
            for _ in 0..<100 {
                try await Task.sleep(for: .milliseconds(100))
                if let web = find(host), !web.isLoading, web.url != nil,
                   let title = try? await evaluate(web, "return document.querySelector('h1')?.textContent") as? String,
                   title == expected { return web }
            }
            throw WebsiteError("未能载入最新网页预览")
        }
        let web = try await waitUntilVisible("设计开放日")
        let width = try await evaluate(web, "return window.innerWidth")
        XCTAssertEqual(try XCTUnwrap(width as? Int), 1440, accuracy: 2)
        XCTAssertFalse(web.configuration.defaultWebpagePreferences.allowsContentJavaScript)
        var heading = try XCTUnwrap(m.draft.blocks.first?.elements.first)
        for title in ["第一版", "第二版", "最终标题"] {
            heading.text = title
            XCTAssertTrue(m.apply(.updateElement(block: f.blockID, heading)))
        }
        let updated = try await waitUntilVisible("最终标题")
        XCTAssertTrue(m.versions.isEmpty)
        if let dir = ProcessInfo.processInfo.environment["LABS_WC25_EVIDENCE"] {
            let shot = try await updated.takeSnapshot(configuration: nil)
            let data = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(shot.tiffRepresentation))?.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: dir).appendingPathComponent("实时预览-测试示例.png"))
        }
    }
}

extension WC25WebsiteFlowTests {
    func testCompareLoadsBothDesignsWithoutSaving() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        let input = f.model.draft
        let view = WebsiteDesignComparison(model: f.model, project: f.project, original: input, width: 1440)
            .environment(\.colorScheme, .light).environment(\.locale, Locale(identifier: "zh_CN"))
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 1080, height: 700),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil); window.contentView = nil }
        func previews(_ node: NSView) -> [WKWebView] {
            if let web = node as? WKWebView { return [web] }
            return node.subviews.flatMap { previews($0) }
        }
        var pages = [WKWebView]()
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(100))
            pages = previews(host).filter { !$0.isLoading && $0.url != nil }
            if pages.count == 2 { break }
        }
        XCTAssertEqual(pages.count, 2)
        XCTAssertEqual(f.model.draft, input)
        XCTAssertTrue(f.model.versions.isEmpty)
        if let dir = ProcessInfo.processInfo.environment["LABS_WC25_EVIDENCE"] {
            try await Task.sleep(for: .milliseconds(500))
            let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent("方案对比-测试示例.png"))
        }
    }
}
