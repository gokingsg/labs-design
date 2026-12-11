#if DEBUG
import AppKit
import Combine
import LabsProjectStore
import LabsWebCapture
import WebKit
import XCTest
@testable import LabsDesign

@MainActor
final class CP6CaptureModelTests: XCTestCase {
    func testURLValidationAndQuickRequest() async throws {
        let fixture = try CP6Fixture()
        defer { fixture.cleanup() }
        let model = fixture.model
        await model.setScope(fixture.scope)
        for (input, message) in [("", "请输入网页地址。"), ("https://a.local", "请输入可公开访问的 HTTP 或 HTTPS 网页。"),
                                 ("file:///path", "请输入有效的网页地址。")] {
            model.address = input
            XCTAssertNil(model.startQuick())
            XCTAssertEqual(model.failure, message)
            XCTAssertFalse(model.canRetry)
        }
        XCTAssertNil(fixture.engine.lastRequest)
        model.address = "  example.com/notes?q=1  "
        model.scripts = false
        model.sizes = .mobile
        let task = try XCTUnwrap(model.startQuick())
        await task.value
        XCTAssertEqual(fixture.engine.lastRequest?.url.absoluteString, "https://example.com/notes?q=1")
        XCTAssertEqual(fixture.engine.lastRequest?.mode, .quick)
        XCTAssertEqual(fixture.engine.lastRequest?.sizes, .mobile)
        XCTAssertEqual(fixture.engine.lastRequest?.scripts, false)
        XCTAssertNil(fixture.engine.lastDataStore)
        XCTAssertEqual(model.rows.first?.record.views, [.mobile])
        XCTAssertEqual(model.detail?.manifest.notes.hasPrefix("示意数据"), true)
    }

    func testStageFlowSavesAndSelectsNewest() async throws {
        let fixture = try CP6Fixture()
        defer { fixture.cleanup() }
        let model = fixture.model
        await model.setScope(fixture.scope)
        model.address = "example.com"
        var trace: [CaptureStage?] = []
        let observe = model.$stage.sink { trace.append($0) }
        defer { observe.cancel() }
        try await XCTUnwrap(model.startQuick()).value
        XCTAssertEqual(trace, [nil, .opening, .loading(.pc), .stabilizing(.pc), .screenshot(.pc), .serializing(.pc), .archiving(.pc), .saving, nil])
        XCTAssertEqual(model.selectedID, model.rows.first?.id)
        XCTAssertEqual(model.detail?.manifest.views.count, 2)
        XCTAssertNil(model.failure)
    }

    func testCancelDoesNotSaveEvenIfEngineReturnsOutputThenRetry() async throws {
        let fixture = try CP6Fixture()
        defer { fixture.cleanup() }
        let model = fixture.model
        await model.setScope(fixture.scope)
        model.address = "example.com/one"
        let gate = CP6Gate()
        defer { gate.resume() }
        fixture.engine.beforeCompletion = { await gate.wait() }
        let task = try XCTUnwrap(model.startQuick())
        try await gate.awaitEntry()
        XCTAssertEqual(model.stage?.text, "正在等待桌面页面稳定")
        XCTAssertTrue(model.canCancel)
        model.cancel()
        XCTAssertTrue(model.cancelling)
        XCTAssertNil(model.startQuick())
        gate.resume()
        await task.value
        XCTAssertEqual(model.failure, "已取消抓取。")
        XCTAssertFalse(model.running)
        XCTAssertTrue(model.rows.isEmpty)
        XCTAssertTrue(try fixture.store.list(fixture.scope.location).isEmpty)
        XCTAssertTrue(model.canRetry)
        fixture.engine.beforeCompletion = {}
        model.address = "example.com/changed"
        try await XCTUnwrap(model.retry()).value
        XCTAssertEqual(model.rows.first?.record.url, "https://example.com/one")
        XCTAssertNil(model.failure)
    }

    func testFailureAndInteractiveReuseAndPartialReasons() async throws {
        let fixture = try CP6Fixture()
        defer { fixture.cleanup() }
        let model = fixture.model
        await model.setScope(fixture.scope)
        let webStore = WKWebsiteDataStore.nonPersistent()
        let url = try CaptureURLPolicy.normalize("example.com/interactive")
        fixture.engine.beforeCompletion = { throw CaptureError.loadFailed("网页加载超时。") }
        try await XCTUnwrap(model.startInteractive(url, dataStore: webStore)).value
        XCTAssertEqual(model.failure, "网页加载超时。")
        XCTAssertTrue(model.canRetry)
        XCTAssertTrue(model.interactiveRecords.isEmpty)
        fixture.engine.beforeCompletion = {}
        fixture.engine.partial = true
        try await XCTUnwrap(model.retry()).value
        XCTAssertEqual(fixture.engine.lastRequest?.mode, .interactive)
        XCTAssertTrue(fixture.engine.lastDataStore === webStore)
        XCTAssertEqual(model.interactiveRecords.first?.status, .partial)
        let detail = try XCTUnwrap(model.detail)
        XCTAssertEqual(detail.viewports, [.mobile])
        XCTAssertEqual(detail.partialReasons, ["示意：桌面网页连接超时，已保留移动端。", "示意：移动端长图到达截取上限。"])
        XCTAssertEqual(detail.manifest.views["mobile"]?.fonts, ["PingFang SC", "Inter"])
    }

    func testAssetMultiselectIncludesOnlySelectedScreenshotAndDeduplicatedImage() async throws {
        let fixture = try CP6Fixture()
        defer { fixture.cleanup() }
        let model = fixture.model
        try await fixture.capture()
        let detail = try XCTUnwrap(model.detail)
        let catalog = CaptureAssetCatalog.load(detail)
        XCTAssertNil(catalog.warning)
        XCTAssertEqual(catalog.items.count, 3)
        var selection = CaptureAssetSelection(items: catalog.items)
        selection.toggle(catalog.items[0].id)
        selection.toggle(catalog.items[1].id)
        selection.toggle(catalog.items[1].id)
        selection.toggle(catalog.items[2].id)
        let report = try await model.save(selection, to: .library)
        XCTAssertEqual(report, "已保存 1 项，1 项已存在。")
        XCTAssertEqual(fixture.saved.map(\.1), [.library, .library])
        XCTAssertEqual(fixture.saved.map { $0.0.origin }, [.capture(url: detail.manifest.url), .capture(url: detail.manifest.url)])
        XCTAssertTrue(fixture.saved.allSatisfy { $0.0.mock })
        guard case .file(let screenshot) = fixture.saved[0].0.payload, case .data(let image) = fixture.saved[1].0.payload else {
            return XCTFail("应提交整页截图文件与归档图片字节")
        }
        XCTAssertEqual(screenshot.lastPathComponent, "pc.png")
        XCTAssertTrue(image.starts(with: [137, 80, 78, 71]))
    }

    func testBundleWriterCallAndAbsentBridge() async throws {
        let fixture = try CP6Fixture()
        defer { fixture.cleanup() }
        try await fixture.capture()
        let detail = try XCTUnwrap(fixture.model.detail)
        let destination = fixture.root.appendingPathComponent("导出.zip")
        try await fixture.model.export(detail, to: destination)
        XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "示意数据 · \(detail.folder.path)")
        XCTAssertFalse(fixture.model.canSendToFigma)
        XCTAssertNil(fixture.model.bridgeState)
        XCTAssertThrowsError(try fixture.model.sendToFigma(detail)) { error in
            XCTAssertEqual(error.localizedDescription, "实时投递服务不可用，可先导出图层包。")
        }
    }

    func testBridgeStartsThenReportsQueueAndConnection() async throws {
        let bridge = CP6Bridge()
        let fixture = try CP6Fixture(bridge: bridge)
        defer { fixture.cleanup() }
        try await fixture.capture()
        let detail = try XCTUnwrap(fixture.model.detail)
        XCTAssertTrue(fixture.model.canSendToFigma)
        try fixture.model.sendToFigma(detail)
        XCTAssertEqual(bridge.captureFolder, detail.folder)
        XCTAssertEqual(bridge.captureTitle, detail.manifest.title)
        XCTAssertEqual(fixture.model.queuedID, "示意队列-1")
        XCTAssertEqual(fixture.model.bridgeState, .listening(port: 9537))
        bridge.state = .connected(port: 9537, pluginVersion: "1.0")
        fixture.model.refreshBridge()
        XCTAssertEqual(fixture.model.bridgeState, .connected(port: 9537, pluginVersion: "1.0"))
    }

    func testScopeHistoryIsolationAndTrash() async throws {
        let fixture = try CP6Fixture()
        defer { fixture.cleanup() }
        try await fixture.capture()
        let model = fixture.model
        let row = try XCTUnwrap(model.rows.first)
        let project = CaptureScope(location: .project(root: fixture.root.appendingPathComponent("项目")), projectID: "cp6", writable: true)
        await model.setScope(project)
        XCTAssertTrue(model.rows.isEmpty)
        XCTAssertNil(model.detail)
        await model.setScope(fixture.scope)
        XCTAssertEqual(model.rows.map(\.id), [row.id])
        try await model.trash(row, in: fixture.scope)
        XCTAssertTrue(model.rows.isEmpty)
        XCTAssertNil(model.detail)
    }

    func testSwitchWhileCapturingKeepsOriginalStorageLocation() async throws {
        let fixture = try CP6Fixture()
        defer { fixture.cleanup() }
        let model = fixture.model
        await model.setScope(fixture.scope)
        model.address = "example.com/original"
        let gate = CP6Gate()
        fixture.engine.beforeCompletion = { await gate.wait() }
        let task = try XCTUnwrap(model.startQuick())
        do { try await gate.awaitEntry() } catch { gate.resume(); await task.value; throw error }
        let project = CaptureScope(location: .project(root: fixture.root.appendingPathComponent("项目")), projectID: "cp6", writable: true)
        await model.setScope(project)
        gate.resume()
        await task.value
        XCTAssertEqual(model.scope, project)
        XCTAssertTrue(model.rows.isEmpty)
        XCTAssertEqual(try fixture.store.list(fixture.scope.location).count, 1)
    }

    func testBrowserNavigationGateRejectsSchemeNewWindowAndDownloadWithoutNetwork() throws {
        let good = try XCTUnwrap(URL(string: "https://example.com/a"))
        XCTAssertNil(CaptureBrowser.actionBlockReason(url: good, hasTarget: true, isDownload: false))
        XCTAssertEqual(CaptureBrowser.actionBlockReason(url: good, hasTarget: false, isDownload: false), "已拦截新窗口。请在地址栏打开网页。")
        XCTAssertEqual(CaptureBrowser.actionBlockReason(url: good, hasTarget: true, isDownload: true), "内置浏览器不支持下载。")
        XCTAssertNil(CaptureBrowser.responseBlockReason(url: good, canShowMIMEType: true, disposition: nil))
        XCTAssertEqual(CaptureBrowser.responseBlockReason(url: good, canShowMIMEType: true, disposition: "Attachment; filename=test.png"), "内置浏览器不支持下载。")
        XCTAssertEqual(CaptureBrowser.responseBlockReason(url: good, canShowMIMEType: false, disposition: nil), "内置浏览器不支持下载。")
        for input in ["file:///fixture.html", "about:blank", "custom://example.com", "https://127.0.0.1", "https://user:pw@example.com", "https://example.com:8443"] {
            let url = try XCTUnwrap(URL(string: input))
            XCTAssertThrowsError(try CaptureBrowser.allowedURL(url), input)
            XCTAssertEqual(CaptureBrowser.responseBlockReason(url: url, canShowMIMEType: true, disposition: nil), "已拦截跳转：目标不是允许的网页地址。")
        }
    }

    func testCaptureFileRejectsTraversalAndSymlinkOutside() throws {
        let fixture = try CP6Fixture()
        defer { fixture.cleanup() }
        let folder = fixture.root.appendingPathComponent("capture", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let outside = fixture.root.appendingPathComponent("private.png")
        try Data([0]).write(to: outside)
        let link = folder.appendingPathComponent("pc.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        XCTAssertThrowsError(try CaptureFiles.file("../private.png", in: folder))
        XCTAssertThrowsError(try CaptureFiles.file("pc.png", in: folder))
    }
}

@MainActor
final class CP6Fixture {
    let root: URL
    let scope: CaptureScope
    let engine = CapturePreviewEngine()
    let store: CapturePreviewStore
    private(set) var saved: [(AssetDraft, AssetDestination)] = []
    private let bridge: (any FigmaBridge)?
    lazy var services = CaptureServices(engine: engine, store: store, bundleWriter: CP6Writer(), bridge: bridge, isPreview: true, saveAsset: { [weak self] draft, destination in
        guard let self else { throw CaptureError.io("示意素材接收器已释放。") }
        self.saved.append((draft, destination))
        return self.saved.count > 1
    })
    lazy var model = CaptureModel(services: services)

    nonisolated static var scratch: URL {
        (0..<3).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
            .appendingPathComponent(".build/cp7-tmp", isDirectory: true)
    }

    init(bridge: (any FigmaBridge)? = nil, scratch: URL = CP6Fixture.scratch) throws {
        self.bridge = bridge
        let folder = scratch.appendingPathComponent("cp6-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // 项目存储以真实路径为根；夹具不把别名路径传给项目索引。
        root = folder.resolvingSymlinksInPath().standardizedFileURL
        scope = .init(location: .unassigned(root: root), projectID: nil, writable: true)
        store = CapturePreviewStore(root: root)
    }

    func capture(address: String = "example.com/notes", partial: Bool = false) async throws {
        await model.setScope(scope)
        model.address = address
        engine.partial = partial
        try await XCTUnwrap(model.startQuick()).value
        XCTAssertNil(model.failure)
    }

    func cleanup() { try? FileManager.default.removeItem(at: root) }
}

@MainActor
final class CP6Gate {
    private var continuation: CheckedContinuation<Void, Never>?
    private var released = false
    func wait() async {
        guard !released else { return }
        await withCheckedContinuation { continuation = $0 }
    }
    func awaitEntry() async throws {
        for _ in 0..<400 where continuation == nil { try await Task.sleep(for: .milliseconds(10)) }
        if continuation == nil { throw CaptureError.loadFailed("未进入示意抓取阶段。") }
    }
    func resume() { released = true; continuation?.resume(); continuation = nil }
}

private struct CP6Writer: FigmaBundleWriting {
    func writeBundle(captureFolder: URL, to destination: URL) throws {
        try Data("示意数据 · \(captureFolder.path)".utf8).write(to: destination)
    }
}

@MainActor
private final class CP6Bridge: FigmaBridge {
    var state: FigmaBridgeState = .stopped
    var captureFolder: URL?
    var captureTitle: String?
    func start() throws { state = .listening(port: 9537) }
    func stop() { state = .stopped }
    func enqueue(captureFolder: URL, title: String) throws -> String {
        self.captureFolder = captureFolder; self.captureTitle = title
        return "示意队列-1"
    }
}
#endif
