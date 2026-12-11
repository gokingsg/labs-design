import AppKit
import SwiftUI
import XCTest
@testable import LabsDesign

/// 网站画布界面预览（docs/22）离屏快照：侧栏 + 网站画布各阶段与弹层。
/// 设置 LABS_WEBSITE_PREVIEW_EVIDENCE=<目录> 时写出 PNG；不读用户数据、不联网、不启动 .app。
@MainActor
final class WebsitePreviewSnapshotTests: XCTestCase {
    private func snapshot<V: View>(_ page: V, name: String, size: CGSize = CGSize(width: 1600, height: 1000)) async throws {
        let project = Project(id: "wc-preview", name: WebsitePreviewData.projectName, brief: "", style: "editorial", updatedAt: nil,
                              sectionCount: 7, websiteVersion: 3, nodeCount: 0, edgeCount: 0, isSample: true)
        let app = AppModel()
        app.route = .website
        let view = HStack(spacing: 0) {
            SidebarView()
            Rectangle().fill(Labs.hairline).frame(width: Labs.hairlineWidth)
            page.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Labs.paper)
        .environmentObject(WorkspaceStore(projects: [project]))
        .environmentObject(app)
        .environment(\.colorScheme, .light)
        .environment(\.locale, Locale(identifier: "zh_CN"))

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
        XCTAssertEqual(bitmap.size.width, size.width)
        if let folder = ProcessInfo.processInfo.environment["LABS_WEBSITE_PREVIEW_EVIDENCE"] {
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"), options: .atomic)
        }
    }

    func testStructureStage() async throws {
        try await snapshot(WebsitePreviewPage(stage: .structure), name: "01-白模-大纲")
    }
    func testModuleLibrary() async throws {
        try await snapshot(WebsitePreviewPage(stage: .structure, libraryOpen: true), name: "02-白模-模块库")
    }
    func testStructureMobile() async throws {
        try await snapshot(WebsitePreviewPage(stage: .structure, width: .mobile), name: "03-白模-移动宽度")
    }
    func testContentStage() async throws {
        try await snapshot(WebsitePreviewPage(stage: .content), name: "04-内容-表单")
    }
    func testPlanDialog() async throws {
        try await snapshot(WebsitePreviewPage(stage: .content, dialog: .plan), name: "05-内容-确认生成计划")
    }
    func testDesignStage() async throws {
        try await snapshot(WebsitePreviewPage(stage: .design), name: "06-设计-检查")
    }
    func testDesignMobile() async throws {
        try await snapshot(WebsitePreviewPage(stage: .design, width: .mobile), name: "07-设计-移动宽度")
    }
    func testReportDialog() async throws {
        try await snapshot(WebsitePreviewPage(stage: .design, dialog: .report), name: "08-设计-检查报告")
    }
    func testVersionsDialog() async throws {
        try await snapshot(WebsitePreviewPage(stage: .design, dialog: .versions), name: "09-设计版本")
    }
    func testDelivery() async throws {
        try await snapshot(WebsitePreviewPage(stage: .design, delivery: true), name: "10-交付与导出")
    }
}
