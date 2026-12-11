import AppKit
import SwiftUI
import XCTest
@testable import LabsDesign

@MainActor
final class WC14SnapshotTests: XCTestCase {
    func testDrawerAndStartSnapshots() async throws {
        let fixture = try WC14Fixture()
        defer { fixture.base.clean() }
        let model = fixture.model
        model.drawer = .blocks
        try await snapshot("01-白模-模块", stage: "白模") { WebsiteDrawer(model: model) }
        try await snapshot("10-开始页", stage: "白模") { WebsiteStartView(model: model) }

        let captured = try await fixture.capture()
        let source = try XCTUnwrap(captured)
        _ = try await fixture.capture("example.org/exhibit")
        model.drawer = .references
        try await snapshot("02-白模-参考", stage: "白模") { WebsiteDrawer(model: model) }

        fixture.capturer.outcome = .waitForCancellation
        let running = Task { try await fixture.capture("example.net") }
        defer { model.cancelSourceCapture() }
        try await fixture.waitForCapture()
        try await snapshot("03-参考-采集中", stage: "白模") { WebsiteDrawer(model: model) }
        model.cancelSourceCapture()
        _ = try await running.value

        let archive = WebsiteAssetArchive(project: fixture.base.project, enabled: true)
        let projectFile = try fixture.base.image("已归档的主视觉", seed: 126)
        try archive.importFile(projectFile, group: "主视觉")
        try archive.importFile(fixture.base.image("活动配图", seed: 226), group: nil)
        model.refreshImages()
        model.stage = .content
        model.drawer = .assets
        try await snapshot("04-内容-素材文案", stage: "内容") { WebsiteDrawer(model: model) }
        for (page, name) in [(WebsiteAssetsPanel.Page.icon, "05-内容-素材图标"), (.image, "06-内容-素材图片"), (.color, "07-内容-素材配色")] {
            try await assetsSnapshot(name, model: model, page: page, source: source.record.id)
        }
        model.stage = .design
        model.drawer = .styles
        try await snapshot("08-设计-风格", stage: "设计") { WebsiteDrawer(model: model) }
        model.drawer = .assets
        try await assetsSnapshot("09-设计-素材配色", model: model, page: .color, source: source.record.id)
    }

    private func assetsSnapshot(_ name: String, model: WebsiteCanvasModel, page: WebsiteAssetsPanel.Page, source: String) async throws {
        try await snapshot(name, stage: model.stage.title) {
            WebsiteAssetsPanel(model: model, actions: WebsiteArchiveActions(), sourceID: .constant(source), page: .constant(page))
                .frame(width: Labs.canvasPanelWidth).background(Labs.paper)
        }
    }

    private func snapshot<Surface: View>(_ name: String, stage: String, @ViewBuilder surface: () -> Surface) async throws {
        let size = CGSize(width: 820, height: 900)
        let view = ZStack(alignment: .topLeading) {
            Labs.wash
            VStack(alignment: .trailing, spacing: .zero) {
                Text("网站画布 · \(stage)（测试示例）").font(Labs.bodyMedium).foregroundStyle(Labs.muted)
                Spacer(minLength: 0)
            }
            .padding(Labs.pagePadding)
            .frame(maxWidth: .infinity, alignment: .trailing)
            surface()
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
        if let path = ProcessInfo.processInfo.environment["LABS_WC14_EVIDENCE"] {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: folder.appendingPathComponent(name + ".png"), options: .atomic)
        }
    }
}
