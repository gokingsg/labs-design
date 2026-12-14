import AppKit
import SwiftUI
import XCTest
import LabsProjectStore
import LabsWebsiteCore
@testable import LabsDesign

/// WC10 联调：用应用里的同一份接线（WebsitePageHost.page）+ 真实存储、WebKit 双宽渲染与导出，
/// 依次截取白模 / 内容 / 设计 / 交付四个阶段。设 LABS_WC10_EVIDENCE=<目录> 写出截图。
@MainActor
final class WebsiteWiredPageTests: XCTestCase {
    func testStagesThroughShippedWiring() async throws {
        let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let scratch = package.appendingPathComponent(".build/wc10-wired/\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: scratch) }
        let folder = try ProjectFolder.create(at: scratch.appendingPathComponent("设计开放日"), name: "设计开放日")
        let library = ProjectLibrary(locations: .scratch(scratch))
        try library.open(folder: folder.root)
        let picture = try folder.assets.add(AssetDraft(payload: .data(try png()), mime: "image/png", suggestedName: "主视觉",
                                                       origin: .upload(filename: "主视觉.png"), mock: false))
        let project = WebsiteProject(id: folder.manifest.id, name: folder.manifest.name, root: folder.root,
                                     style: "editorial", writable: true)

        let model = WebsitePageHost.makeModel()
        model.saveDelay = .zero
        model.open(project)

        // 白模：基础白模，首屏居中并加一个按钮。
        var ids = WebsiteIDGenerator.sequential(start: 1000)
        XCTAssertTrue(model.apply(.replaceBlocks(BlockPresets.basicWireframe(ids: &ids))))
        let hero = try XCTUnwrap(model.draft.blocks.first { $0.preset == "hero-split" })
        var layout = hero.layout; layout.align = .center
        XCTAssertTrue(model.apply(.setLayout(hero.id, layout)))
        XCTAssertTrue(model.apply(.addElement(block: hero.id, kind: .button, at: nil)))
        model.select(block: hero.id)
        try await shot(model, library, project.id, "联调-01-白模")

        // 内容：逐元素填写。
        for block in model.draft.blocks {
            for element in block.elements {
                WebsiteEndToEndTests.fill(element, in: block.id, model: model, image: picture.record.id, projectID: project.id)
            }
        }
        XCTAssertEqual(model.blockingIssues, [])
        model.stage = .content
        model.select(block: hero.id)
        try await shot(model, library, project.id, "联调-02-内容")

        // 设计：真实双宽渲染。
        await model.generate()
        guard case .finished = model.renderState else { return XCTFail("生成失败：\(model.renderState)") }
        model.stage = .design
        try await shot(model, library, project.id, "联调-03-设计", settle: 2_000)

        // 交付：门禁放行并真实导出。
        let version = try XCTUnwrap(model.currentVersion)
        XCTAssertTrue(version.exportable, "\(version.exportBlockers)")
        XCTAssertEqual(model.stage, .design)
        try await shot(model, library, project.id, "联调-04-发布", publish: true)
        let zip = try XCTUnwrap(model.export(version))
        XCTAssertTrue(FileManager.default.fileExists(atPath: zip.path))
    }

    private func png() throws -> Data {
        let size = CGSize(width: 640, height: 420)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor(calibratedRed: 0.12, green: 0.24, blue: 0.42, alpha: 1).setFill(); NSRect(origin: .zero, size: size).fill()
        NSColor(calibratedRed: 0.98, green: 0.72, blue: 0.45, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 220, y: 110, width: 200, height: 200)).fill()
        image.unlockFocus()
        let rep = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation)))
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }

    private func shot(_ model: WebsiteCanvasModel, _ library: ProjectLibrary, _ projectID: String, _ name: String,
                      settle: Int = 700, publish: Bool = false) async throws {
        let size = CGSize(width: 1600, height: 1000)
        let page = (publish ? AnyView(WebsiteDeliveryView(model: model)) :
            AnyView(WebsitePageHost.page(model: model, library: library, projectID: projectID)))
            .environmentObject(library)
            .environment(\.colorScheme, .light).environment(\.locale, Locale(identifier: "zh_CN"))
        let host = NSHostingView(rootView: page)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil); window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(settle))
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        XCTAssertEqual(model.project?.id, projectID)
        if let dir = ProcessInfo.processInfo.environment["LABS_WC10_EVIDENCE"] {
            try XCTUnwrap(rep.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"), options: .atomic)
        }
    }
}
