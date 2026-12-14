import AppKit
import LabsWebsiteCore
import SwiftUI
import XCTest
@testable import LabsDesign

@MainActor
final class WC05SnapshotTests: XCTestCase {
    func testDesktopWireframe() async throws {
        let fixture = try WC05Fixture(test: self)
        _ = try fixture.basic()
        try await snapshot(fixture, name: "01-基础白模-桌面")
    }

    func testMobileWireframe() async throws {
        let fixture = try WC05Fixture(test: self)
        _ = try fixture.basic()
        fixture.model.viewport = WebsiteWidths.mobile
        fixture.model.zoom = 1
        try await snapshot(fixture, name: "02-基础白模-移动")
    }

    func testLayoutInspector() async throws {
        let fixture = try WC05Fixture(test: self)
        let hero = try fixture.basic()
        fixture.model.select(block: hero.id)
        try await snapshot(fixture, name: "03-图文首屏-结构检查器")
    }

    func testCenterAndAddButton() async throws {
        let fixture = try WC05Fixture(test: self)
        let hero = try fixture.basic()
        var layout = hero.layout; layout.align = .center
        XCTAssertTrue(fixture.model.apply(.setLayout(hero.id, layout)))
        XCTAssertTrue(fixture.model.apply(.addElement(block: hero.id, kind: .button, at: 5)))
        XCTAssertEqual(fixture.model.selectedElement?.kind, .button)
        try await snapshot(fixture, name: "04-居中对齐-新增按钮")
    }

    func testHighlightedInsertionGap() async throws {
        let fixture = try WC05Fixture(test: self)
        _ = try fixture.basic()
        try await snapshot(fixture, name: "05-插入位高亮", highlightedGap: 2)
    }

    func testContentWithThumbnail() async throws {
        let fixture = try WC05Fixture(test: self)
        let hero = try fixture.basic()
        let model = fixture.model
        let reference = try fixture.asset()
        for var element in hero.elements {
            switch element.kind {
            case .eyebrow: element.text = "设计开放日 · 本地验收样例"
            case .heading: element.text = "看见设计的另一面"
            case .text: element.text = "开放作品展、设计工作坊和从业者交流。带上你的问题，和团队见面。"
            case .button:
                if element.variant == "primary" { element.text = "查看活动议程"; element.href = "#agenda" }
            case .image: element.asset = reference; element.alt = "几何色块组成的验收主视觉"
            default: break
            }
            XCTAssertTrue(model.apply(.updateElement(block: hero.id, element)))
        }
        XCTAssertNotNil(model.image(for: reference))
        model.stage = .content
        model.select(block: hero.id)
        try await snapshot(fixture, name: "06-内容-部分文案与图片", expectThumbnail: true)
    }

    private func snapshot(_ fixture: WC05Fixture, name: String, highlightedGap: Int? = nil, expectThumbnail: Bool = false) async throws {
        let size = CGSize(width: 1600, height: 1000)
        let page = WebsiteCanvasPage(model: fixture.model, library: fixture.library, highlightedGap: highlightedGap)
            .environment(\.colorScheme, .light).environment(\.locale, Locale(identifier: "zh_CN"))
        let expectedStage = fixture.model.stage
        let expectedSelection = fixture.model.selection
        let host = NSHostingView(rootView: page)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil); window.contentView = nil; fixture.model.flushSave() }
        host.layoutSubtreeIfNeeded()
        let shots = expectThumbnail ? 20 : 1
        var thumbnailFound = false
        var bitmap: NSBitmapImageRep?
        for attempt in 0..<shots {
            try await Task.sleep(for: .milliseconds(attempt == 0 ? 500 : 150))
            host.layoutSubtreeIfNeeded()
            let shot = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: shot)
            bitmap = shot
            // 查找测试图里的橙色色块，避免只截到图片占位。
            if expectThumbnail, containsTestImage(shot) { thumbnailFound = true; break }
        }
        let shot = try XCTUnwrap(bitmap)
        XCTAssertEqual(shot.size, size)
        XCTAssertEqual(fixture.model.stage, expectedStage, "挂载画布不能重置已打开项目的阶段")
        XCTAssertEqual(fixture.model.selection, expectedSelection, "挂载画布不能清空同一项目的选择")
        if let gap = highlightedGap {
            let session = fixture.model.canvasDrag
            let blocks = fixture.model.draft.blocks
            let above = try XCTUnwrap(session.blockFrames[blocks[gap - 1].id])
            let below = try XCTUnwrap(session.blockFrames[blocks[gap].id])
            let offset = size.height - session.viewport.maxY
            XCTAssertTrue(containsInsertionStripe(shot, from: offset + above.maxY, to: offset + below.minY),
                          "插入位应在区块之间显示高亮线")
        }
        if expectThumbnail { XCTAssertTrue(thumbnailFound, "内容画板应解码并显示项目素材缩略图") }
        if let folder = ProcessInfo.processInfo.environment["LABS_WC05_EVIDENCE"] {
            let png = try XCTUnwrap(shot.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"), options: .atomic)
        }
    }

    private func containsInsertionStripe(_ shot: NSBitmapImageRep, from top: CGFloat, to bottom: CGFloat) -> Bool {
        // 只在实际插入间隙查找横跨画板的同一条强调色线。
        guard top.isFinite, bottom.isFinite, top >= 0, bottom > top, bottom <= shot.size.height else { return false }
        let scale = CGFloat(shot.pixelsHigh) / shot.size.height
        for y in Int(top * scale)..<Int(ceil(bottom * scale)) {
            let xs = [shot.pixelsWide / 4, shot.pixelsWide * 3 / 5]
            if xs.allSatisfy({ x in
                guard let color = shot.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return false }
                return color.blueComponent > 0.85 && color.redComponent < 0.25 && color.greenComponent < 0.55
            }) { return true }
        }
        return false
    }

    private func containsTestImage(_ shot: NSBitmapImageRep) -> Bool {
        for y in stride(from: shot.pixelsHigh / 5, to: 3 * shot.pixelsHigh / 4, by: 16) {
            for x in stride(from: shot.pixelsWide / 3, to: 4 * shot.pixelsWide / 5, by: 16) {
                guard let color = shot.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if color.redComponent > 0.84, (0.54..<0.84).contains(color.greenComponent),
                   (0.28..<0.64).contains(color.blueComponent), color.redComponent > color.greenComponent + 0.12 {
                    return true
                }
            }
        }
        return false
    }
}
