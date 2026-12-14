import AppKit
import SwiftUI
import Darwin
import LabsProjectStore
import LabsWebsiteCore
import XCTest
@testable import LabsDesign

@MainActor private final class WC27SuspendedRenderer: WebsiteRendering {
    var started = false
    func render(siteFolder: URL, widths: [Int]) async throws -> WebsiteRenderOutput {
        started = true
        try await Task.sleep(for: .seconds(10))
        throw WebsiteError("测试替身未收到取消")
    }
}

@MainActor final class WC27ResponsivenessTests: XCTestCase {
    private func underLock(_ url: URL, action: () throws -> Void) throws {
        let fd = open(url.path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { throw WebsiteError("测试目录无法打开") }
        defer { close(fd) }
        XCTAssertEqual(flock(fd, LOCK_EX | LOCK_NB), 0)
        let start = ContinuousClock.now
        try action()
        let delay = start.duration(to: .now)
        print("主线程锁冲突返回用时 \(delay)")
        XCTAssertLessThan(delay, .milliseconds(400))
    }

    func testProjectAndWebsiteContentionRetainDraft() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        try underLock(f.project.root) {
            XCTAssertThrowsError(try f.folder.assets.records()) {
                XCTAssertEqual(($0 as? ProjectStoreError)?.code, .locked)
            }
        }
        XCTAssertEqual(try f.folder.assets.records().count, 2)
        let m = f.model
        var block = m.draft.blocks[0]
        block.elements[0].text = "锁释放后仍能保存"
        XCTAssertTrue(m.apply(.replaceBlocks([block])))
        try underLock(f.project.root.appendingPathComponent(".labs/.website.lock")) {
            m.flushSave()
            XCTAssertTrue(m.hasUnsavedChanges)
            XCTAssertTrue(m.canEdit)
        }
        m.flushSave()
        XCTAssertFalse(m.hasUnsavedChanges)
        XCTAssertEqual(try f.store.loadDraft(f.project)?.blocks, [block])
    }

    func testCancelDuringSaveReleasesEditorAndReservation() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        let renderer = WC27SuspendedRenderer()
        let store = f.store
        let m = WebsiteCanvasModel(store: store, pipeline: { WebsitePipeline(store: store, renderer: renderer) },
                                   exporter: WebsiteExporter(store: store))
        m.open(f.project)
        defer { m.close() }
        let task = Task { await m.generate(designDraft: true) }
        for _ in 0..<100 where !renderer.started { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(renderer.started)
        task.cancel()
        await task.value
        XCTAssertTrue(m.canEdit)
        XCTAssertEqual(m.renderState, .idle)
        XCTAssertTrue(try store.versions(f.project).isEmpty)
        let slot = try store.reserveRender(f.project)
        store.discardRender(slot)
    }

    func testWorkspaceRouteSwitchesAfterCanvasMounted() async throws {
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let library = ProjectLibrary(locations: .scratch(scratch))
        let folder = try library.create(name: "切页测试", at: scratch.appendingPathComponent("页面"))
        let store = WorkspaceStore(projects: [])
        store.attach(library)
        let model = AppModel()
        let root = RootView().environmentObject(library).environmentObject(model).environmentObject(store)
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 1280, height: 840),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil); window.contentView = nil }
        var slowest = Duration.zero
        let routes: [Route] = [.canvas, .website, .assets, .project(folder.manifest.id), .projects]
        for _ in 0..<3 {
            for route in routes {
                let start = ContinuousClock.now
                model.route = route
                try await Task.sleep(for: .milliseconds(80))
                host.layoutSubtreeIfNeeded()
                XCTAssertEqual(model.route, route)
                XCTAssertNil(window.attachedSheet)
                slowest = max(slowest, start.duration(to: .now))
            }
        }
        print("连续切换 15 次页面，含 80 毫秒等待的最慢一次为 \(slowest)")
        XCTAssertLessThan(slowest, .seconds(3))
    }

    func testTemporaryWindowDoesNotFlushOtherPages() async throws {
        let frame = NSRect(x: 0, y: 0, width: 300, height: 200)
        let preview = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        let main = NSWindow(contentRect: frame, styleMask: [.titled,.closable,.resizable], backing: .buffered, defer: false)
        XCTAssertFalse(CanvasPageModel.shouldFlushOnClose(preview))
        XCTAssertTrue(CanvasPageModel.shouldFlushOnClose(main))
        XCTAssertEqual(UIStallMonitor.label(.project("私有项目编号")), "项目详情")
    }

    func testBatchPreviewResolvesMovedAndMissingFiles() async throws {
        let f = try WC07Fixture()
        defer { f.dispose() }
        let collection = f.folder.assets
        let original = try collection.previewImages()
        XCTAssertEqual(original.count, 2)
        let moved = original[0].url.deletingLastPathComponent().appendingPathComponent("已移动.png")
        try FileManager.default.moveItem(at: original[0].url, to: moved)
        try FileManager.default.removeItem(at: original[1].url)
        let images = try collection.previewImages()
        XCTAssertEqual(images.map(\.url), [moved])
        XCTAssertEqual(try collection.records().count, 2)
    }
}
