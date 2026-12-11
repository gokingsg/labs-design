import AppKit
import LabsWebsiteCore
import SwiftUI
import XCTest
@testable import LabsDesign

@MainActor
final class WC06DrawerSnapshotTests: XCTestCase {
    func testModuleStyleAndProjectImageArchiveStates() async throws {
        let fixture = try WC06Fixture()
        defer { fixture.clean() }
        let model = fixture.model
        for (index, preset) in ["nav", "hero-split", "metrics", "gallery", "cta", "footer"].enumerated() {
            XCTAssertTrue(model.apply(.insertBlock(preset: preset, at: index)))
        }
        model.select(block: model.draft.blocks[1].id)
        let archive = WebsiteAssetArchive(project: fixture.project, enabled: true)
        let lead = try archive.importFile(fixture.image("主视觉", seed: 205), group: "主视觉")
        try archive.importFile(fixture.image("人物照片", seed: 40), group: "人物")
        try archive.importFile(fixture.image("产品插画", seed: 180), group: "产品")
        try archive.importFile(fixture.image("备选图片", seed: 123), group: nil)
        model.refreshImages()
        let block = model.draft.blocks[1]
        var element = try XCTUnwrap(block.elements.first { $0.kind == .image })
        element.asset = model.images.first { $0.id == lead.id }?.reference
        XCTAssertNotNil(element.asset)
        XCTAssertTrue(model.apply(.updateElement(block: block.id, element)))
        try await snapshot(model: model, name: "02-模块") { WebsiteDrawer(model: model) }
        model.stage = .design
        try await snapshot(model: model, name: "05-风格") { WebsiteDrawer(model: model) }
        model.stage = .content
        for highlighted in [false, true] {
            try await snapshot(model: model, name: highlighted ? "06-素材拖入高亮" : "03-项目图片", highlighted: highlighted) {
                WebsiteAssetsPanel(model: model, actions: WebsiteArchiveActions(), sourceID: .constant(nil), page: .constant(.image))
                    .frame(width: Labs.canvasPanelWidth).background(Labs.paper)
            }
        }
    }

    private func snapshot<Panel: View>(model: WebsiteCanvasModel, name: String, highlighted: Bool = false,
                                       @ViewBuilder panel: () -> Panel) async throws {
        let size = CGSize(width: 840, height: 945)
        let view = ZStack(alignment: .topLeading) {
            // 测试背景展示画板位置；真正的画板由集成阶段挂载。
            VStack(alignment: .leading, spacing: Labs.radiusL) {
                Text("网站白模 · 设计开放日（测试示例）").font(Labs.title).foregroundStyle(Labs.ink)
                ForEach(model.draft.blocks) { block in
                    VStack(alignment: .leading, spacing: Labs.radiusM) {
                        Text(block.name).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                        Capsule().fill(Labs.active).frame(width: Labs.searchWidth, height: Labs.radiusS)
                    }
                    .padding(Labs.radiusXL)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Labs.paper, in: RoundedRectangle(cornerRadius: Labs.radiusM))
                }
                Spacer()
            }
            .padding(Labs.pagePadding)
            .padding(.leading, Labs.canvasRailWidth + Labs.canvasPanelWidth)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Labs.wash)
            panel()
        }
        .environment(\.colorScheme, .light)
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .environment(\.websiteArchiveDropHighlighted, highlighted)

        _ = NSApplication.shared
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(700))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        XCTAssertEqual(bitmap.size, size)
        if let folder = ProcessInfo.processInfo.environment["LABS_WC06_EVIDENCE"] {
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"), options: .atomic)
        }
    }
}
