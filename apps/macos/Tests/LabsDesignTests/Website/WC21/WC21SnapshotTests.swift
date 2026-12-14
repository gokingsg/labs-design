import AppKit
import LabsWebsiteCore
import SwiftUI
import XCTest
@testable import LabsDesign

@MainActor
final class WC21SnapshotTests: XCTestCase {
    func testGeneratedPreviewProtectsLaterEdits() async throws {
        let fixture = try WC21Fixture()
        defer { fixture.clean() }
        let (model, session) = (fixture.model, fixture.session)
        XCTAssertTrue(session.open(.start, in: model))
        session.brief = "城市设计展"
        await fixture.runner.setOutcome(.paused)
        let request = Task { await session.submit(in: model) }
        try await fixture.waitForCalls(1)
        session.hide()
        XCTAssertTrue(model.apply(.insertBlock(preset: "text", at: 0)))
        let edits = model.draft.blocks
        await fixture.runner.finishPausedRequest()
        await request.value
        session.resume(in: model)
        XCTAssertNotNil(session.adoptionUnavailable(in: model))
        XCTAssertFalse(session.adopt(in: model))
        XCTAssertFalse(model.applyAgentSuggestion())
        XCTAssertEqual(model.draft.blocks, edits)
        try await snapshot("09-保护手动编辑") { WebsiteAgentPanel(model: model, session: session) }

        await fixture.runner.setOutcome(.success)
        await session.repeatRequest(in: model)
        XCTAssertTrue(session.adopt(in: model))
        model.undo()
        XCTAssertEqual(model.draft.blocks, edits)
    }

    func testAgentSurfaces() async throws {
        let fixture = try WC21Fixture()
        defer { fixture.clean() }
        let (model, session) = (fixture.model, fixture.session)
        try await snapshot("01-开始页") {
            WebsiteStartView(model: model).modifier(WebsiteAgentPresentation(model: model))
        }
        XCTAssertTrue(session.open(.start, in: model))
        session.brief = "为城市设计展制作展览官网，介绍策展主题与参观指南。"
        session.sourceID = WC21Fixture.sourceID
        session.instructions = "语气简洁，突出街区里的公共设计。"
        try await snapshot("02-生成表单") { WebsiteAgentPanel(model: model, session: session) }

        await fixture.runner.setOutcome(.waitForCancellation)
        let running = Task { await session.submit(in: model) }
        defer { session.cancel(in: model) }
        try await fixture.waitForCalls(1)
        try await Task.sleep(for: .seconds(1))
        try await snapshot("03-生成中") { WebsiteAgentPanel(model: model, session: session) }
        session.cancel(in: model)
        await running.value

        await fixture.runner.setOutcome(.success)
        await session.submit(in: model)
        try await snapshot("04-生成预览") { WebsiteAgentPanel(model: model, session: session) }
        XCTAssertTrue(session.adopt(in: model))
        model.stage = .content
        model.selection = .init(block: model.draft.blocks.first?.id)
        XCTAssertTrue(session.open(.content, in: model))
        session.scope = .selected
        session.sourceID = WC21Fixture.sourceID
        session.instructions = "按网页已有文案填写，不编造展期。"
        try await snapshot("05-填写表单") { WebsiteAgentPanel(model: model, session: session) }
        await session.submit(in: model)
        try await snapshot("06-填写预览") { WebsiteAgentPanel(model: model, session: session) }
        session.discard(in: model)

        await fixture.runner.setOutcome(.failure(.init(.notInstalled, "没有找到本机 Pi。")))
        await session.submit(in: model)
        try await snapshot("07-失败-未找到Pi") { WebsiteAgentPanel(model: model, session: session) }

        model.stage = .wireframe
        XCTAssertTrue(session.open(.wireframe, in: model))
        session.brief = "设计一版突出展览导览的新首页。"
        try await snapshot("08-白模-替换提示") { WebsiteAgentPanel(model: model, session: session) }
    }

    private func snapshot<Surface: View>(_ name: String, @ViewBuilder surface: () -> Surface) async throws {
        let size = CGSize(width: 820, height: 650)
        let view = ZStack(alignment: .topLeading) {
            Labs.wash
            Text("网站画布 · AI 助手（测试示例）").font(Labs.bodyMedium).foregroundStyle(Labs.muted)
                .padding(Labs.pagePadding)
            surface().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(\.colorScheme, .light)
        .environment(\.locale, Locale(identifier: "zh_CN"))
        _ = NSApplication.shared
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(400))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        XCTAssertEqual(bitmap.size, size)
        if let path = ProcessInfo.processInfo.environment["LABS_WC21_EVIDENCE"] {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: folder.appendingPathComponent(name + ".png"), options: .atomic)
        }
    }
}
