#if DEBUG
import AppKit
import LabsProjectStore
import LabsWebCapture
import SwiftUI
import XCTest
@testable import LabsDesign

@MainActor final class CP7CaptureIntegrationTests: XCTestCase {
    func testLiveServicesSaveCaptureAssetToProject() async throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = ProjectLibrary(locations: .scratch(root))
        let project = try library.create(name: "抓取素材验收")
        let services = CaptureLiveServices.make(library: library)
        let secondWindow = CaptureLiveServices.make(library: library)
        XCTAssertTrue(services.bridge === secondWindow.bridge)
        XCTAssertEqual(services.bridge?.state, .stopped)
        let png = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.representation(using: .png, properties: [:]))
        let item = CaptureAssetItem(id: "测试素材", title: "网页截图", sourceURL: "https://example.com/", example: false,
                                    payload: .screenshot(root.appendingPathComponent("pc.png")))
        try png.write(to: try XCTUnwrap(item.screenshot))
        let draft = try item.draft()
        let destination = AssetDestination.project(project.manifest.id)
        let first = try await services.saveAsset(draft, destination)
        let second = try await services.saveAsset(draft, destination)
        XCTAssertFalse(first)
        XCTAssertTrue(second)
        let record = try XCTUnwrap(library.collection(destination).records().first)
        XCTAssertEqual(record.origin, .capture(url: "https://example.com/"))
        XCTAssertTrue(record.path.hasPrefix("素材/参考/"))
        XCTAssertFalse(record.mock)
        XCTAssertNotNil(CaptureLiveServices.pluginDirectory(in: Bundle(for: Self.self)))
    }

    func testRealCaptureSnapshots() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let evidence = env["LABS_CP7_EVIDENCE"], let captures = env["LABS_CP7_CAPTURE_ROOT"] else {
            throw XCTSkip("未指定 CP7 证据路径和真实抓取产物。")
        }
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = URL(fileURLWithPath: captures, isDirectory: true)
        let evidenceFolder = URL(fileURLWithPath: evidence, isDirectory: true)
        try FileManager.default.createDirectory(at: evidenceFolder, withIntermediateDirectories: true)
        let history = root.appendingPathComponent("captures", isDirectory: true)
        try FileManager.default.createDirectory(at: history, withIntermediateDirectories: false)
        let store = FileCaptureStore()
        for site in ["example", "wikipedia", "mdn"] {
            let siteLocation = CaptureLocation.unassigned(root: source.appendingPathComponent(site, isDirectory: true))
            let record = try XCTUnwrap(store.list(siteLocation).first)
            let folder = try store.folderURL(for: record, in: siteLocation)
            try FileManager.default.copyItem(at: folder, to: history.appendingPathComponent(record.folder, isDirectory: true))
        }
        let library = ProjectLibrary(locations: .scratch(root))
        let services = CaptureLiveServices.make(library: library, resourceHost: Bundle(for: Self.self))
        let bridge = try XCTUnwrap(services.bridge)
        defer { bridge.stop() }
        let model = CaptureModel(services: services)
        let scope = CaptureScope(location: .unassigned(root: root), projectID: nil, writable: true)
        await model.setScope(scope)
        XCTAssertEqual(model.rows.count, 3)
        await model.select(try XCTUnwrap(model.rows.first { $0.domain == "www.wikipedia.org" }))
        let detail = try XCTUnwrap(model.detail)
        XCTAssertFalse(detail.isExample)
        XCTAssertEqual(detail.viewports, [.pc, .mobile])
        XCTAssertEqual(model.bridgeState, .stopped)
        XCTAssertTrue(model.canSendToFigma)

        func take(_ name: String, viewport: CaptureViewport) async throws {
            let app = AppModel()
            app.route = .capture
            let view = HStack(spacing: 0) {
                SidebarView()
                Rectangle().fill(Labs.hairline).frame(width: Labs.hairlineWidth)
                CaptureWorkspace(projectID: nil, library: library, services: services, dataRoot: root,
                                 model: model, initialViewport: viewport)
            }.background(Labs.paper)
                .environmentObject(app).environmentObject(WorkspaceStore(projects: []))
                .environment(\.locale, Locale(identifier: "zh_CN")).environment(\.colorScheme, .light)
            let host = NSHostingView(rootView: view)
            let window = NSWindow(contentRect: CGRect(x: -6000, y: -6000, width: 1440, height: 1000),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            window.orderFrontRegardless()
            defer { window.orderOut(nil) }
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(420))
            host.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            XCTAssertEqual(bitmap.size, CGSize(width: 1440, height: 1000))
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            XCTAssertGreaterThan(png.count, 10_000)
            try png.write(to: evidenceFolder.appendingPathComponent(name), options: .atomic)
        }

        try await take("界面-1-桌面.png", viewport: .pc)
        try await take("界面-2-移动.png", viewport: .mobile)
        try model.sendToFigma(detail)
        XCTAssertEqual(model.deliveryResult(for: detail), .queued)
        let deadline = ContinuousClock.now + .seconds(6)
        var port: UInt16?
        while port == nil, ContinuousClock.now < deadline {
            if case .listening(let bound) = model.bridgeState { port = bound }
            else if case .failed(let reason) = model.bridgeState { XCTFail(reason); return }
            else { try await Task.sleep(for: .milliseconds(15)) }
        }
        let endpoint = "http://127.0.0.1:\(try XCTUnwrap(port))/api/"
        try await take("界面-3-等待插件.png", viewport: .pc)

        // 回环上的协议客户端替身不调用 Figma。证据只保存真实桥接的等待状态，不伪造导入截图。
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 5
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        func get(_ path: String) async throws -> Data {
            let (data, response) = try await session.data(from: XCTUnwrap(URL(string: endpoint + path)))
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
            return data
        }
        func post(_ path: String, _ json: [String: Any]) async throws {
            var request = URLRequest(url: try XCTUnwrap(URL(string: endpoint + path)))
            request.httpMethod = "POST"
            request.httpBody = try JSONSerialization.data(withJSONObject: json)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let (data, response) = try await session.data(for: request)
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
            XCTAssertEqual(try JSONSerialization.jsonObject(with: data) as? [String: Bool], ["ok": true])
        }
        func takeTask() async throws -> [String: Any] {
            let data = try await get("pending?plugin=cp7-test")
            let pending = try XCTUnwrap((JSONSerialization.jsonObject(with: data) as? [String: Any])?["pending"] as? [String: String])
            let id = try XCTUnwrap(pending["id"]), rid = try XCTUnwrap(pending["requestId"])
            let downloaded = try await get("captures/\(id)?requestId=\(rid)")
            XCTAssertEqual(downloaded, try Data(contentsOf: detail.folder.appendingPathComponent("figma-import.json")))
            try await post("sync-start", pending)
            XCTAssertEqual(model.deliveryResult(for: detail), .taken)
            return pending
        }
        var first = try await takeTask()
        first["success"] = true
        first["imports"] = [["size": "pc", "frameId": "测试-1", "nodeCount": 12], ["size": "mobile", "frameId": "测试-2", "nodeCount": 9]]
        try await post("sync-done", first)
        XCTAssertEqual(model.deliveryResult(for: detail), .succeeded([.pc: 12, .mobile: 9]))
        let reopened = CaptureModel(services: services)
        await reopened.setScope(scope)
        XCTAssertEqual(reopened.deliveryResult(for: detail), .succeeded([.pc: 12, .mobile: 9]))
        try model.sendToFigma(detail)
        var second = try await takeTask()
        second["success"] = false
        second["imports"] = [] as [[String: String]]
        second["error"] = "测试用插件错误"
        try await post("sync-done", second)
        XCTAssertEqual(model.deliveryResult(for: detail), .failed("测试用插件错误"))
        XCTAssertEqual(model.bridgeState, .connected(port: try XCTUnwrap(port), pluginVersion: "cp7-test"))
    }

    private func scratch() throws -> URL {
        let root = CP6Fixture.scratch.appendingPathComponent("app-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root.resolvingSymlinksInPath()
    }
}
#endif
