import Foundation
import LabsWebsiteCore
import WebKit
import XCTest
@testable import LabsDesign
@testable import LabsWebCapture

@MainActor final class WC12SourceCapturerTests: XCTestCase {
    private let address = URL(string: "example.com")!

    func testProgressRecordsPartialAndPersistsOnlyDesktop() async throws {
        let project = try wc12TestProject()
        defer { try? FileManager.default.removeItem(at: project.root) }
        let engine = Engine(output: mockOutput(.partial))
        let store = FileWebsiteSourceStore()
        let capturer = WKWebsiteSourceCapturer(engine: engine, store: store)
        var progress: [WebsiteSourceProgress] = []
        let source = try await capturer.capture(address, project: project) { progress.append($0) }
        XCTAssertEqual(progress, [.loading, .capturing, .extracting, .saving])
        XCTAssertEqual(engine.requests.count, 1)
        XCTAssertEqual(engine.requests.first?.sizes, .pc)
        XCTAssertEqual(engine.requests.first?.mode, .quick)
        XCTAssertEqual(engine.requests.first?.url.absoluteString, "https://example.com")
        XCTAssertTrue(engine.dataStoreWasNil)
        XCTAssertNotNil(source.record.id.range(of: "^src_[0-9a-f]{8}$", options: .regularExpression))
        XCTAssertEqual(source.record.url, "https://example.com")
        XCTAssertEqual(source.record.finalURL, "https://example.com/destination")
        XCTAssertEqual(source.record.title, "桌面标题")
        XCTAssertEqual(source.record.capturedAt, Date(timeIntervalSince1970: 1234))
        XCTAssertEqual(source.record.status, .partial)
        XCTAssertEqual(source.record.counts, .init(texts: 1, colors: 1, sections: 1))
        XCTAssertEqual(source.record.warnings, ["引擎提醒", "桌面提醒", "部分失败原因", "页面文字很少，可能只抓到登录页或空白页。"])
        XCTAssertEqual(try Data(contentsOf: source.screenshot), Data([1]))
        XCTAssertEqual(try Data(contentsOf: source.thumbnail), Data([2]))
        XCTAssertEqual(try store.list(project), [source])
        XCTAssertFalse(FileManager.default.fileExists(atPath: project.root.appendingPathComponent("抓取").path))
    }

    func testKeepsEngineReasonAndRejectsInvalidURLBeforeCallingEngine() async throws {
        let project = try wc12TestProject()
        defer { try? FileManager.default.removeItem(at: project.root) }
        let engine = Engine(output: mockOutput(.ok))
        engine.failure = .loadFailed("网页连接超时，自动重试后仍未能打开 example.com，请稍后重试")
        let store = FileWebsiteSourceStore()
        let capturer = WKWebsiteSourceCapturer(engine: engine, store: store)
        for url in [URL(string: "file:///no.html")!, address] {
            do { _ = try await capturer.capture(url, project: project) { _ in }; XCTFail("不应采集成功") }
            catch let error as CaptureError {
                if url == address { XCTAssertEqual(error, engine.failure) }
                else if case .invalidURL = error {} else { XCTFail("预期网址校验失败：\(error)") }
            }
        }
        XCTAssertEqual(engine.requests.count, 1)
        XCTAssertEqual(try store.list(project), [])
    }

    func testCancelDuringEngineMapsCancellationWithoutSaving() async throws {
        let project = try wc12TestProject()
        defer { try? FileManager.default.removeItem(at: project.root) }
        let engine = Engine(output: mockOutput(.ok))
        let entered = expectation(description: "进入抓取引擎")
        engine.onCapture = {
            entered.fulfill()
            do { try await Task.sleep(for: .seconds(10)) }
            catch { throw CaptureError.cancelled }
        }
        let store = FileWebsiteSourceStore()
        let capturer = WKWebsiteSourceCapturer(engine: engine, store: store)
        var progress: [WebsiteSourceProgress] = []
        let task = Task { try await capturer.capture(address, project: project) { progress.append($0) } }
        await fulfillment(of: [entered], timeout: 5)
        task.cancel()
        do { _ = try await task.value; XCTFail("采集应停止") }
        catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(progress, [.loading, .capturing])
        XCTAssertEqual(try store.list(project), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: project.root.appendingPathComponent(".labs/website-sources").path))
    }

    func testCancelAtSavingProgressDoesNotCreateDirectory() async throws {
        let project = try wc12TestProject()
        defer { try? FileManager.default.removeItem(at: project.root) }
        let capturer = WKWebsiteSourceCapturer(engine: Engine(output: mockOutput(.ok)), store: FileWebsiteSourceStore())
        var task: Task<WebsiteSource, Error>?
        task = Task {
            try await capturer.capture(address, project: project) { step in if step == .saving { task?.cancel() } }
        }
        do { _ = try await task?.value; XCTFail("取消后不应保存") }
        catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: project.root.path), [])
    }

    func testExistingCaptureSerializerFixtureFeedsExtractor() async throws {
        let project = try wc12TestProject()
        defer { try? FileManager.default.removeItem(at: project.root) }
        let fixture = Self.repository.appendingPathComponent("tests/fixtures/capture/serialize/page.html")
        let engine = WKWebCaptureEngine(serializer: WKPageSerializer(), resolver: { _ in ["93.184.216.34"] }, fixture: fixture)
        let source = try await WKWebsiteSourceCapturer(engine: engine, store: FileWebsiteSourceStore())
            .capture(address, project: project) { _ in }
        XCTAssertEqual(source.record.status, .complete)
        XCTAssertEqual(source.record.title, "网页归档测试")
        XCTAssertTrue(source.kit.texts.contains { $0.text == "主标题" })
        XCTAssertTrue(source.kit.texts.contains { $0.text == "旋转文字" })
        XCTAssertTrue(source.kit.icons.contains { $0.mime == "image/svg+xml" })
        XCTAssertTrue(source.kit.icons.contains { $0.mime == "image/png" })
        XCTAssertEqual(try FileWebsiteSourceStore().list(project).map(\.record.id), [source.record.id])
    }

    func testLivePublicSites() async throws {
        guard ProcessInfo.processInfo.environment["LABS_WC12_LIVE"] == "1" else { throw XCTSkip("未启用真实站点冒烟。") }
        let project = try wc12TestProject()
        defer { try? FileManager.default.removeItem(at: project.root) }
        let capturer = WKWebsiteSourceCapturer()
        var evidence = "# WC12 · 真实站点冒烟\n\n使用生产构造的 WKWebCaptureEngine，匿名采集 1440 宽度。以下为本机实际输出。\n"
        var failures: [String] = []
        for address in ["https://example.com", "https://www.wikipedia.org"] {
            evidence += "\n## \(address)\n\n"
            do {
                let source = try await capturer.capture(try XCTUnwrap(URL(string: address)), project: project) { step in
                    print("WC12 \(address) · \(step.title)")
                }
                let c = source.record.counts
                evidence += "- 标题：\(source.record.title)\n- 状态：\(source.record.status.rawValue)\n"
                evidence += "- 数量：文案 \(c.texts)、图标 \(c.icons)、图片 \(c.images)、配色 \(c.colors)、分段 \(c.sections)\n"
                for warning in source.record.warnings { evidence += "- 提醒：\(warning)\n" }
                evidence += "\n前 10 条文案（不足 10 条时全部展示）：\n\n"
                for text in source.kit.texts.prefix(10) { evidence += "- \(text.role.title)：\(text.text)\n" }
                evidence += "\n配色：\n\n"
                for color in source.kit.colors {
                    let percent = String(format: "%.1f", color.share * 100)
                    evidence += "- \(color.role.title)：`\(color.hex)`，\(percent)%\n"
                }
                XCTAssertGreaterThan(c.texts, 0)
                XCTAssertTrue(FileManager.default.fileExists(atPath: source.screenshot.path))
                XCTAssertTrue(FileManager.default.fileExists(atPath: source.thumbnail.path))
            } catch {
                evidence += "未取得真实采集结果：\(error.localizedDescription)\n"
                failures.append("\(address)：\(error.localizedDescription)")
            }
        }
        let file = Self.repository.appendingPathComponent("docs/evidence/WC12/真实站点.md")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try evidence.write(to: file, atomically: true, encoding: .utf8)
        XCTAssertTrue(failures.isEmpty, failures.joined(separator: "；"))
    }

    private static let repository = (0..<7).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }

    private func mockOutput(_ status: CaptureStatus) -> CaptureOutput {
        let view = CaptureViewSummary(width: 1440, height: 100, screenshot: "pc.png", thumbnail: "pc-thumb.png",
                                      stats: [:], fonts: [], assetCount: 0, warnings: ["引擎提醒", "桌面提醒"])
        let manifest = CaptureManifest(id: "测试", url: "https://example.com", finalURL: "https://example.com/destination", title: "引擎标题",
            headings: [], capturedAt: Date(timeIntervalSince1970: 1234), mode: .quick, scripts: true, status: status, views: ["pc": view],
            warnings: ["引擎提醒"], failures: status == .partial ? ["部分失败原因"] : [], notes: "测试替身", engine: "测试替身")
        let json = #"{"format":"labs-figma-capture/1","title":"桌面标题","views":{"pc":{"dom":{"root":{"type":"element","tag":"body","rect":{"x":0,"y":0,"w":1440,"h":100},"styles":{"background":{"r":255,"g":255,"b":255,"a":1}},"children":[{"type":"text","text":"桌面文案"}]}},"assets":{}}}}"#
        return CaptureOutput(manifest: manifest, figmaImport: Data(json.utf8), screenshots: [.pc: Data([1]), .mobile: Data([9])],
                             thumbnails: [.pc: Data([2]), .mobile: Data([9])])
    }

    private final class Engine: WebCaptureEngine {
        let output: CaptureOutput
        var requests: [CaptureRequest] = []
        var dataStoreWasNil = false
        var failure: CaptureError?
        var onCapture: (() async throws -> Void)?
        init(output: CaptureOutput) { self.output = output }

        func capture(_ request: CaptureRequest, dataStore: WKWebsiteDataStore?,
                     progress: @escaping @MainActor (CaptureStage) -> Void) async throws -> CaptureOutput {
            requests.append(request); dataStoreWasNil = dataStore == nil
            if let failure { throw failure }
            progress(.opening); progress(.loading(.pc)); progress(.stabilizing(.pc)); progress(.screenshot(.pc))
            try await onCapture?()
            return output
        }
    }
}
