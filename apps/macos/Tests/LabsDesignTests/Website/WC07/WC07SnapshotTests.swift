import AppKit
import SwiftUI
import XCTest
@testable import LabsDesign

@MainActor final class WC07SnapshotTests: XCTestCase {
    func testOffscreenEvidence() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        let model = f.model
        model.stage = .content
        try await capture(WebsiteContentInspector(model: model), "01-内容表单", size: CGSize(width: 390, height: 1100))
        try await capture(WebsiteGenerateSheet(model: model), "02-确认生成", size: CGSize(width: 520, height: 330))
        model.stage = .design
        f.pipeline.paused = true
        f.pipeline.failures = true
        let job = Task { await model.generate() }
        // 即使快照失败，也让测试替身恢复，避免留下挂起的生成任务。
        defer { f.pipeline.resume() }
        let deadline = ContinuousClock.now + .seconds(5)
        while !f.pipeline.isWaiting && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(model.renderState, .running(.rendering(width: 1440)))
        try await capture(WebsiteGenerateSheet(model: model), "03-生成中", size: CGSize(width: 520, height: 330))
        f.pipeline.resume()
        await job.value
        let failed = try XCTUnwrap(model.currentVersion)
        XCTAssertFalse(failed.exportable)
        try await capture(WebsiteCheckReport(version: failed), "04-检查报告", size: CGSize(width: 760, height: 575))
        f.pipeline.failures = false
        f.pipeline.paused = false
        XCTAssertTrue(model.apply(.setStyle("green")))
        await model.generate()
        try await capture(WebsiteVersionsSheet(model: model), "05-设计版本", size: CGSize(width: 520, height: 415))
        XCTAssertEqual(model.stage, .design)
        XCTAssertNotNil(WebsiteDeliveryActions.export(model: model))
        try await capture(WebsiteDeliveryView(model: model), "06-发布弹窗", size: CGSize(width: 1080, height: 870))
    }

    // 离屏宿主写法沿用 WebsitePreviewSnapshotTests，不启动应用壳或访问工作区。
    private func capture<V: View>(_ page: V, _ name: String, size: CGSize) async throws {
        _ = NSApplication.shared
        let view = VStack(spacing: 0) {
            Text("WC07 离屏测试 · 示例数据与渲染替身")
                .font(Labs.micro).foregroundStyle(Labs.warning).frame(maxWidth: .infinity)
                .padding(6).background(Labs.warningSoft)
            page.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Labs.paper)
        .environment(\.colorScheme, .light)
        .environment(\.locale, Locale(identifier: "zh_CN"))
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(650))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        XCTAssertEqual(bitmap.size.width, size.width)
        XCTAssertEqual(bitmap.size.height, size.height)
        if let directory = ProcessInfo.processInfo.environment["LABS_WC07_EVIDENCE"] {
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: directory).appendingPathComponent(name + ".png"), options: .atomic)
        }
    }
}
