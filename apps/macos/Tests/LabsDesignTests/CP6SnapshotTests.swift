#if DEBUG
import AppKit
import LabsWebCapture
import SwiftUI
import WebKit
import XCTest
@testable import LabsDesign

/// 整窗离屏验收；WebKit 只挂载空白视图，不发起导航。
@MainActor
final class CP6SnapshotTests: XCTestCase {
    func testSixCaptureWindowStates() async throws {
        let alias = CP6Fixture.scratch.appendingPathComponent("cp6-snapshot-link-\(UUID().uuidString)")
        let real = alias.appendingPathExtension("real")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: alias)
            try? FileManager.default.removeItem(at: real)
        }
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: real)
        let fixture = try CP6Fixture(scratch: alias)
        defer { fixture.cleanup() }
        let library = ProjectLibrary(locations: .scratch(fixture.root.appendingPathComponent("library-fixture")))
        _ = try library.create(name: "设计资料", id: "cp6-preview-project")
        let model = fixture.model
        let app = AppModel()
        app.route = .capture
        let store = WorkspaceStore(projects: [])
        let snapshotDirectory = ProcessInfo.processInfo.environment["LABS_CP6_EVIDENCE"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        if let snapshotDirectory { try FileManager.default.createDirectory(at: snapshotDirectory, withIntermediateDirectories: true) }
        await model.setScope(fixture.scope)
        XCTAssertTrue(model.rows.isEmpty)

        func shell(browser: CaptureBrowser? = nil) -> some View {
            HStack(spacing: 0) {
                SidebarView()
                Rectangle().fill(Labs.hairline).frame(width: Labs.hairlineWidth)
                CaptureWorkspace(projectID: nil, library: library, services: fixture.services, dataRoot: fixture.root,
                                 model: model, browser: browser)
            }.background(Labs.paper)
        }

        func take<V: View>(_ filename: String, @ViewBuilder _ content: () -> V) async throws {
            let size = CGSize(width: 1440, height: 940)
            let host = NSHostingView(rootView: content()
                .environmentObject(app).environmentObject(store)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .environment(\.colorScheme, .light))
            let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            window.orderFrontRegardless()
            defer { window.orderOut(nil) }
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(360))
            host.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            XCTAssertEqual(bitmap.size, size)
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            XCTAssertGreaterThan(png.count, 10_000)
            if let snapshotDirectory { try png.write(to: snapshotDirectory.appendingPathComponent(filename), options: .atomic) }
        }

        try await take("01-空态.png") { shell() }

        model.address = "example.com/notes"
        let gate = CP6Gate()
        fixture.engine.beforeCompletion = { await gate.wait() }
        let task = try XCTUnwrap(model.startQuick())
        do {
            try await gate.awaitEntry()
            XCTAssertEqual(model.stage, .stabilizing(.pc))
            try await take("02-抓取中.png") { shell() }
        } catch {
            gate.resume(); await task.value
            throw error
        }
        gate.resume()
        await task.value
        fixture.engine.beforeCompletion = {}
        let desktop = try XCTUnwrap(model.detail)
        XCTAssertEqual(desktop.viewports, [.pc, .mobile])
        try await take("03-详情-桌面.png") { shell() }

        try await fixture.capture(address: "example.com/mobile", partial: true)
        XCTAssertEqual(model.detail?.viewports, [.mobile])
        XCTAssertEqual(model.detail?.manifest.status, .partial)
        try await take("04-详情-移动端部分完成.png") { shell() }

        let browser = CaptureBrowser(dataStore: .nonPersistent(), scripts: false)
        XCTAssertNil(browser.currentURL)
        fixture.engine.partial = false
        let request = try CaptureURLPolicy.normalize("example.com/studio")
        try await XCTUnwrap(model.startInteractive(request, dataStore: browser.dataStore)).value
        XCTAssertEqual(model.interactiveRecords.count, 1)
        try await take("05-内置浏览器.png") { shell(browser: browser) }
        XCTAssertNil(browser.webView.url)

        let catalog = CaptureAssetCatalog.load(desktop)
        let selection = Set(catalog.items.prefix(2).map(\.id))
        XCTAssertEqual(selection.count, 2)
        try await take("06-存入素材选择.png") {
            // 离屏缓存不包含系统附加的 sheet 窗口；在同一宿主中合成实际 sheet 内容。
            shell().overlay {
                Labs.ink.opacity(0.16)
                CaptureAssetPicker(catalog: catalog, defaultProjectID: nil, library: library, model: model,
                                   initialSelection: selection, report: { _ in })
                    .clipShape(RoundedRectangle(cornerRadius: Labs.radiusXL))
            }
        }
    }
}
#endif
