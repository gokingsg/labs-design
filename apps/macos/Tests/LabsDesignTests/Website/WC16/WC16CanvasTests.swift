import AppKit
import LabsWebsiteCore
import SwiftUI
import XCTest
@testable import LabsDesign

@MainActor
final class WC16CanvasTests: XCTestCase {
    func testInsertionIndexUsesLocalBlockHalves() {
        XCTAssertEqual(WebsiteCanvasDrop.insertionIndex(blockIndex: 0, dropY: 0, blockHeight: 100), 0)
        XCTAssertEqual(WebsiteCanvasDrop.insertionIndex(blockIndex: 0, dropY: 49.9, blockHeight: 100), 0)
        XCTAssertEqual(WebsiteCanvasDrop.insertionIndex(blockIndex: 0, dropY: 50, blockHeight: 100), 1)
        XCTAssertEqual(WebsiteCanvasDrop.insertionIndex(blockIndex: 2, dropY: 100, blockHeight: 100), 3)
    }

    func testPresetInsertionOnBlockHalvesAndBlankBoardWithUndo() throws {
        let fixture = try WC05Fixture(test: self)
        let model = fixture.model
        let preset = WebsiteDragPayload.preset("faq").string
        XCTAssertTrue(WebsiteCanvasDrop.apply(preset, to: .end, model: model))
        XCTAssertEqual(model.draft.blocks.map(\.preset), ["faq"])
        model.undo()
        XCTAssertTrue(model.draft.blocks.isEmpty)

        let hero = try fixture.insert("hero-split")
        XCTAssertTrue(hero.elements.contains { $0.kind == .image })
        let original = model.draft.blocks
        for (target, expected) in [
            (WebsiteBoardDropRegion.block(hero.id).target(y: 30, height: 100), ["faq", "hero-split"]),
            (WebsiteBoardDropRegion.block(hero.id).target(y: 70, height: 100), ["hero-split", "faq"]),
            (.end, ["hero-split", "faq"]),
            (.gap(0), ["faq", "hero-split"]),
        ] {
            XCTAssertTrue(WebsiteCanvasDrop.apply(preset, to: target, model: model))
            XCTAssertEqual(model.draft.blocks.map(\.preset), expected)
            model.undo()
            XCTAssertEqual(model.draft.blocks, original)
        }
        XCTAssertFalse(WebsiteCanvasDrop.apply(preset, to: .blockEdge("不存在", after: true), model: model))
        XCTAssertEqual(model.draft.blocks, original)
    }

    func testReorderOnBlockHalvesAndRejectStructuralDropsOutsideWireframe() throws {
        let fixture = try WC05Fixture(test: self)
        let model = fixture.model
        let nav = try fixture.insert("nav")
        let hero = try fixture.insert("hero-split")
        let footer = try fixture.insert("footer")
        let original = model.draft.blocks
        XCTAssertTrue(WebsiteCanvasDrop.moveBlock(nav.id, to: .blockEdge(hero.id, after: true), model: model))
        XCTAssertEqual(model.draft.blocks.map(\.id), [hero.id, nav.id, footer.id])
        model.undo()
        XCTAssertTrue(WebsiteCanvasDrop.moveBlock(footer.id, to: .blockEdge(hero.id, after: false), model: model))
        XCTAssertEqual(model.draft.blocks.map(\.id), [nav.id, footer.id, hero.id])
        for after in [false, true] {
            XCTAssertFalse(WebsiteCanvasDrop.moveBlock(hero.id, to: .blockEdge(hero.id, after: after), model: model))
        }
        model.undo()
        XCTAssertEqual(model.draft.blocks, original, "落到本区块不改变顺序或新增撤销步骤")

        let preset = WebsiteDragPayload.preset("faq").string
        for stage in [WebsiteCanvasModel.Stage.content, .design] {
            model.stage = stage
            for target in [WebsiteCanvasDrop.Target.blockEdge(hero.id, after: true), .end, .gap(1)] {
                XCTAssertFalse(WebsiteCanvasDrop.apply(preset, to: target, model: model))
                XCTAssertFalse(WebsiteCanvasDrop.moveBlock(nav.id, to: target, model: model))
            }
            XCTAssertEqual(model.draft.blocks, original)
        }
    }

    func testOpeningAndSwitchingProjectsCollapseDrawerAndKeepEmptyStartPage() throws {
        let fixture = try WC05Fixture(test: self)
        let other = try WC05Fixture(test: self, projectID: "00000000-0000-0000-0000-000000000016")
        let model = fixture.model
        XCTAssertNil(WebsitePageHost.makeModel().drawer)
        XCTAssertNil(model.drawer)
        XCTAssertTrue(WebsiteStartView.isVisible(for: model))
        WebsiteSourceFlow.startBlank(model)
        XCTAssertEqual(model.drawer, .blocks)
        XCTAssertTrue(WebsiteStartView.isVisible(for: model))
        _ = try fixture.insert("nav")
        XCTAssertFalse(WebsiteStartView.isVisible(for: model))
        model.undo()
        XCTAssertTrue(WebsiteStartView.isVisible(for: model))

        model.open(fixture.project)
        XCTAssertNil(model.drawer, "重开同一个项目也收起")
        model.drawer = .references
        model.stage = .content
        model.open(other.project)
        model.stage = .wireframe
        XCTAssertNil(model.drawer, "切换项目并回到白模时仍收起")
        XCTAssertTrue(WebsiteStartView.isVisible(for: model))
        model.close()
        XCTAssertFalse(WebsiteStartView.isVisible(for: model))
    }

    func testWireframeDrawerAndInsertionSnapshots() async throws {
        let fixture = try WC05Fixture(test: self)
        let hero = try fixture.basic()
        let model = fixture.model
        XCTAssertNil(model.drawer)
        try await snapshot("01-白模默认收起", fixture: fixture)
        model.drawer = .blocks
        try await snapshot("02-展开模块", fixture: fixture)
        let target = WebsiteBoardDropRegion.block(hero.id).target(y: 75, height: 100)
        let index = try XCTUnwrap(WebsiteCanvasDrop.insertionIndex(for: target, in: model.draft.blocks))
        model.drawer = .blocks
        try await snapshot("03-首屏下半悬停", fixture: fixture, highlightedGap: index)
    }

    private func snapshot(_ name: String, fixture: WC05Fixture, highlightedGap: Int? = nil) async throws {
        let size = CGSize(width: 1600, height: 1000)
        let view = WebsiteCanvasPage(model: fixture.model, library: fixture.library, projectID: fixture.project.id,
                                     drawer: { AnyView(WebsiteDrawer(model: $0)) }, highlightedGap: highlightedGap)
            .environment(\.colorScheme, .light).environment(\.locale, Locale(identifier: "zh_CN"))
        _ = NSApplication.shared
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil); window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(400))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        XCTAssertEqual(bitmap.size, size)
        if let path = ProcessInfo.processInfo.environment["LABS_WC16_EVIDENCE"] {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: folder.appendingPathComponent(name + ".png"), options: .atomic)
        }
    }
}
