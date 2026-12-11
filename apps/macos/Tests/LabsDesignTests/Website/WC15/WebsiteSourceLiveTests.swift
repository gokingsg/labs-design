import AppKit
import SwiftUI
import XCTest
import LabsProjectStore
import LabsWebsiteCore
@testable import LabsDesign

/// WC15 联调：应用同一份接线（WebsitePageHost）+ 真实网页采集 → 白模初稿 → 抽屉四阶段截图。
/// 需要联网，默认跳过；`LABS_WC15_LIVE=1` 启用，`LABS_WC15_URL` 换网址，`LABS_WC15_EVIDENCE=<目录>` 写截图。
@MainActor
final class WebsiteSourceLiveTests: XCTestCase {
    func testCaptureInferAndBrowseMaterials() async throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["LABS_WC15_LIVE"] == "1", "联网用例，设 LABS_WC15_LIVE=1 启用")
        let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let scratch = package.appendingPathComponent(".build/wc15-live/\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: scratch) }
        let folder = try ProjectFolder.create(at: scratch.appendingPathComponent("网页来源"), name: "网页来源")
        let library = ProjectLibrary(locations: .scratch(scratch))
        try library.open(folder: folder.root)
        let project = WebsiteProject(id: folder.manifest.id, name: folder.manifest.name, root: folder.root,
                                     style: nil, writable: true)

        let model = WebsitePageHost.makeModel()
        model.saveDelay = .zero
        model.open(project)
        XCTAssertTrue(model.canCaptureSources)
        try await shot(model, library, project.id, "来源-01-开始页")

        let url = URL(string: env["LABS_WC15_URL"] ?? "https://www.wikipedia.org")!
        let captured = await model.captureSource(url)
        let source = try XCTUnwrap(captured, "采集失败：\(model.sourceState)")
        XCTAssertGreaterThan(source.kit.texts.count, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.root.appendingPathComponent("抓取").path)
                       && ((try? FileManager.default.contentsOfDirectory(atPath: folder.root.appendingPathComponent("抓取").path))?.isEmpty == false),
                       "网站来源不得写进网页抓取目录")
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.folder.appendingPathComponent("source.json").path))

        XCTAssertTrue(model.startFromSource(source.record.id))
        XCTAssertFalse(model.draft.blocks.isEmpty)
        try await shot(model, library, project.id, "来源-02-白模初稿")
        model.drawer = .references
        try await shot(model, library, project.id, "来源-03-参考")
        model.stage = .content
        model.drawer = .assets
        try await shot(model, library, project.id, "来源-04-内容素材")
        model.stage = .design
        model.drawer = .assets
        try await shot(model, library, project.id, "来源-05-设计配色")
        if let dir = env["LABS_WC15_EVIDENCE"] {
            let lines = ["# WC15 · 真实网页联调", "", "- 网址：\(url.absoluteString)",
                         "- 数量：文案 \(source.kit.texts.count)、图标 \(source.kit.icons.count)、图片 \(source.kit.images.count)、配色 \(source.kit.colors.count)、分段 \(source.kit.sections.count)",
                         "- 推断区块：" + model.draft.blocks.map { "\($0.name)（\($0.preset)）" }.joined(separator: "、"),
                         "- 提醒：" + (source.record.warnings.isEmpty ? "无" : source.record.warnings.joined(separator: "；"))]
            try lines.joined(separator: "\n").appending("\n")
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent("真实网页联调.md"), atomically: true, encoding: .utf8)
        }
    }

    private func shot(_ model: WebsiteCanvasModel, _ library: ProjectLibrary, _ projectID: String, _ name: String) async throws {
        let size = CGSize(width: 1600, height: 1000)
        let page = WebsitePageHost.page(model: model, library: library, projectID: projectID)
            .environmentObject(library)
            .environment(\.colorScheme, .light).environment(\.locale, Locale(identifier: "zh_CN"))
        let host = NSHostingView(rootView: page)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil); window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(1200))
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        if let dir = ProcessInfo.processInfo.environment["LABS_WC15_EVIDENCE"] {
            try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"), options: .atomic)
        }
    }
}
