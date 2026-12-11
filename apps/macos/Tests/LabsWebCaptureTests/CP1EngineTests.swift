import AppKit
import ImageIO
import WebKit
import XCTest
@testable import LabsWebCapture

final class CP1EngineTests: XCTestCase {
    private static let fixtureDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("tests/fixtures/capture/engine", isDirectory: true)
    private static let address = URL(string: "https://example.com/抓取?step=1#main")!
    // 桩故意使用不同空白、转义和键顺序，确保原样嵌入而非重编码。
    private static let dom = Data(#"{ "z" : 1.00, "root" : {"name":"\u7f51\u9875", "src":"/web-assets/a.png"}, "assets": [] }"#.utf8)

    @MainActor func testDualWidthOutputPreservesDOMAndUsesDesktopMetadata() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        var stages: [CaptureStage] = []
        var visited: [CaptureViewport] = []
        let engine = engine { web, viewport in
            XCTAssertTrue(web.configuration.websiteDataStore === store)
            let scroll = try await web.callAsyncJavaScript("return scrollY;", arguments: [:], in: nil, contentWorld: .defaultClient) as? Int
            XCTAssertEqual(scroll, 0)
            XCTAssertEqual(web.frame.size, viewport.size)
            visited.append(viewport)
            return Self.view(viewport)
        }
        let output = try await engine.capture(.init(url: Self.address, mode: .interactive), dataStore: store) {
            XCTAssertTrue(Thread.isMainThread)
            stages.append($0)
        }
        XCTAssertEqual(visited, [.pc, .mobile])
        XCTAssertEqual(stages, [.opening, .loading(.pc), .stabilizing(.pc), .screenshot(.pc), .serializing(.pc), .archiving(.pc),
                                    .loading(.mobile), .stabilizing(.mobile), .screenshot(.mobile), .serializing(.mobile), .archiving(.mobile), .saving])
        let manifest = output.manifest
        XCTAssertEqual(manifest.status, .ok, "素材警告不影响状态")
        XCTAssertEqual(manifest.mode, .interactive)
        XCTAssertEqual(manifest.url, Self.address.absoluteString)
        XCTAssertEqual(manifest.finalURL, Self.address.absoluteString)
        XCTAssertEqual(manifest.title, "桌面标题")
        XCTAssertEqual(manifest.headings, ["桌面小标题"])
        XCTAssertEqual(manifest.failures, [])
        XCTAssertEqual(manifest.warnings, ["1 个图片或背景无法归档，保留其他可编辑图层。"])
        XCTAssertEqual(manifest.notes, "使用内置浏览器的登录状态抓取，页面内的点击状态不保留。")
        XCTAssertEqual(UUID(uuidString: manifest.id)?.uuidString.lowercased(), manifest.id)
        XCTAssertTrue(manifest.engine.hasPrefix("WKWebView · macOS "))
        XCTAssertEqual(manifest.views["pc"]?.stats, ["nodes": 5])
        XCTAssertEqual(manifest.views["mobile"]?.fonts, ["PingFang SC"])
        XCTAssertEqual(manifest.views["mobile"]?.screenshot, "mobile.png")
        XCTAssertEqual(manifest.views["pc"]?.thumbnail, "pc-thumb.png")
        XCTAssertEqual(manifest.views["mobile"]?.assetCount, 1)
        XCTAssertEqual(Set(output.screenshots.keys), [.pc, .mobile])
        XCTAssertEqual(Set(output.thumbnails.keys), [.pc, .mobile])
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: output.figmaImport) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["format", "url", "title", "headings", "views"])
        XCTAssertEqual(json["format"] as? String, "labs-figma-capture/1")
        XCTAssertEqual(json["url"] as? String, manifest.finalURL)
        XCTAssertEqual(json["title"] as? String, manifest.title)
        XCTAssertEqual(json["headings"] as? [String], manifest.headings)
        let views = try XCTUnwrap(json["views"] as? [String: [String: Any]])
        XCTAssertEqual(Set(views.keys), ["pc", "mobile"])
        for key in ["pc", "mobile"] {
            let assets = views[key]?["assets"] as? [String: [String: Any]]
            XCTAssertEqual(assets?[Self.assetKey]?["bytes"] as? Int, 1)
            XCTAssertEqual(assets?[Self.assetKey]?["data"] as? String, "YQ==")
            XCTAssertEqual(assets?[Self.assetKey]?["mime"] as? String, "image/png")
        }
        let first = try XCTUnwrap(output.figmaImport.range(of: Self.dom))
        XCTAssertNotNil(output.figmaImport.range(of: Self.dom, in: first.upperBound..<output.figmaImport.endIndex))
        assertNoWindows()
    }

    @MainActor func testPartialKeepsSuccessfulWidthAndReportsFailure() async throws {
        let engine = engine { _, viewport in
            if viewport == .mobile { throw CaptureError.loadFailed("移动版图层不可用。") }
            return Self.view(viewport, title: " \n")
        }
        let output = try await engine.capture(.init(url: Self.address, scripts: false), dataStore: nil) { _ in }
        XCTAssertEqual(output.manifest.status, .partial)
        XCTAssertEqual(output.manifest.title, "example.com")
        XCTAssertEqual(output.manifest.failures, ["移动端：移动版图层不可用。"])
        XCTAssertEqual(output.manifest.notes, "静态捕获，脚本在本次抓取中关闭。")
        XCTAssertEqual(Set(output.screenshots.keys), [.pc])
        XCTAssertEqual(Set(output.thumbnails.keys), [.pc])
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: output.figmaImport) as? [String: Any])
        let views = try XCTUnwrap(json["views"] as? [String: [String: Any]])
        XCTAssertEqual(Set(views.keys), ["pc"])
        assertNoWindows()
    }

    @MainActor func testAllWidthsFailThrowsFirstFailureAndDoesNotSave() async throws {
        var widths: [CaptureViewport] = [], stages: [CaptureStage] = []
        let engine = engine { _, viewport in
            widths.append(viewport)
            throw CaptureError.loadFailed("\(viewport.title)图层不可用。")
        }
        do {
            _ = try await engine.capture(.init(url: Self.address), dataStore: nil) { stages.append($0) }
            XCTFail("全部失败不应返回产物")
        } catch { XCTAssertEqual(error as? CaptureError, .loadFailed("桌面图层不可用。")) }
        XCTAssertEqual(widths, [.pc, .mobile])
        XCTAssertFalse(stages.contains(.saving))
        assertNoWindows()
    }

    @MainActor func testLongPageWarningKeepsOKAndStructureHeight() async throws {
        let engine = engine(fixture: "long.html") { web, viewport in
            let height = try await web.callAsyncJavaScript("return document.documentElement.scrollHeight;",
                arguments: [:], in: nil, contentWorld: .defaultClient) as? Int
            return Self.view(viewport, height: CGFloat(try XCTUnwrap(height)))
        }
        let output = try await engine.capture(.init(url: Self.address, sizes: .mobile), dataStore: nil) { _ in }
        let summary = try XCTUnwrap(output.manifest.views["mobile"])
        XCTAssertEqual(output.manifest.status, .ok)
        XCTAssertGreaterThan(summary.height, 16_384)
        XCTAssertTrue(summary.warnings.contains(CaptureAssembly.clippingWarning))
        XCTAssertTrue(output.manifest.warnings.contains(CaptureAssembly.clippingWarning))
        XCTAssertEqual(output.manifest.notes, "匿名浏览器快照，保留实际页面结构、字体与素材。需登录的内容需先公开访问。")
        let data = try XCTUnwrap(output.screenshots[.mobile])
        let png = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let properties = CGImageSourceCopyPropertiesAtIndex(png, 0, nil) as? [String: Any]
        XCTAssertEqual(properties?[kCGImagePropertyPixelHeight as String] as? Int, 16_384)
        assertNoWindows()
    }

    @MainActor func testRetryOnceThenCapture() async throws {
        let dns = DNSProbe([.failure(URLError(.cannotFindHost)), .success(["93.184.216.34"])])
        let engine = engine(resolver: { try await dns.resolve($0) }) { _, viewport in Self.view(viewport) }
        var stages: [CaptureStage] = []
        let output = try await engine.capture(.init(url: Self.address, sizes: .mobile), dataStore: nil) { stages.append($0) }
        XCTAssertEqual(Array(stages.prefix(4)), [.opening, .loading(.mobile), .retrying, .stabilizing(.mobile)])
        XCTAssertEqual(output.manifest.status, .ok)
        XCTAssertEqual(output.manifest.headings, ["移动端小标题"])
        let calls = await dns.hosts
        XCTAssertEqual(calls, ["example.com", "example.com"])
    }

    @MainActor func testInitialTimeoutAndFailedRetryUseExactMessage() async throws {
        let dns = DNSProbe([.success([]), .failure(URLError(.cannotConnectToHost))], stallFirst: true)
        let engine = engine(resolver: { try await dns.resolve($0) },
                            timing: .init(initial: .milliseconds(60), retry: .seconds(3))) { _, _ in
            throw CaptureError.loadFailed("不应进入序列化。")
        }
        var stages: [CaptureStage] = []
        do {
            _ = try await engine.capture(.init(url: Self.address, sizes: .pc), dataStore: nil) { stages.append($0) }
            XCTFail("重试仍失败时应抛错")
        } catch {
            XCTAssertEqual(error as? CaptureError, .loadFailed("网页连接超时，自动重试后仍未能打开 example.com，请稍后重试"))
        }
        XCTAssertEqual(stages, [.opening, .loading(.pc), .retrying])
        let calls = await dns.hosts
        XCTAssertEqual(calls, ["example.com", "example.com"])
        assertNoWindows()
    }

    @MainActor func testRejectsPrivateDNSAndProductionFileURL() async throws {
        let serialize = Serializer { _, _ in throw CaptureError.loadFailed("不应进入序列化。") }
        let live = WKWebCaptureEngine(serializer: serialize)
        for url in [Self.fixtureDirectory.appendingPathComponent("short.html"), URL(string: "http://192.168.1.10")!] {
            do {
                _ = try await live.capture(.init(url: url), dataStore: nil) { _ in XCTFail("应在打开网页前拒绝") }
                XCTFail("生产入口必须拒绝文件和内网 IP")
            } catch {
                guard case .invalidURL = error as? CaptureError else { return XCTFail("收到意外错误：\(error)") }
            }
        }
        let dns = DNSProbe([.success(["93.184.216.34", "10.0.0.5"])])
        let checked = WKWebCaptureEngine(serializer: serialize, resolver: { try await dns.resolve($0) })
        var stages: [CaptureStage] = []
        do {
            _ = try await checked.capture(.init(url: Self.address), dataStore: nil) { stages.append($0) }
            XCTFail("任一内网解析结果都应拦截整个请求")
        } catch { XCTAssertEqual(error as? CaptureError, .blocked("网页解析到非公开网络。")) }
        XCTAssertEqual(stages, [.opening, .loading(.pc)])
        assertNoWindows()
    }

    @MainActor func testCancellationReleasesWindowWhileSerializerIsSuspended() async throws {
        let parked = expectation(description: "序列化器已挂起")
        let serializer = ParkedSerializer { parked.fulfill() }
        let engine = self.engine { try await serializer.serialize($0, viewport: $1) }
        var stages: [CaptureStage] = []
        let task = Task {
            try await engine.capture(.init(url: Self.address), dataStore: nil) { stages.append($0) }
        }
        await fulfillment(of: [parked], timeout: 20)
        defer { serializer.release() }
        XCTAssertTrue(hasWindows())
        task.cancel()
        do { _ = try await task.value; XCTFail("应抛取消错误") }
        catch { XCTAssertEqual(error as? CaptureError, .cancelled) }
        assertNoWindows()
        XCTAssertEqual(stages.last, .serializing(.pc))
    }

    @MainActor func testTotalTimeoutDoesNotReturnPartialAfterFirstWidth() async throws {
        let serializer = ParkedSerializer {}
        defer { serializer.release() }
        let engine = self.engine(timing: .init(total: .seconds(16))) { web, viewport in
            if viewport == .mobile { return try await serializer.serialize(web, viewport: viewport) }
            return Self.view(viewport)
        }
        var stages: [CaptureStage] = []
        do {
            _ = try await engine.capture(.init(url: Self.address), dataStore: nil) { stages.append($0) }
            XCTFail("整次超时不返回部分产物")
        } catch { XCTAssertEqual(error as? CaptureError, .loadFailed("网页抓取超时，请稍后重试。")) }
        XCTAssertTrue(stages.contains(.archiving(.pc)))
        XCTAssertEqual(stages.last, .serializing(.mobile))
        assertNoWindows()
    }

    @MainActor func testNonHTMLFileIsRejectedByWKDelegateWithoutRetry() async throws {
        let engine = engine(fixture: "lazy.svg") { _, _ in
            XCTFail("非 HTML 不应进入序列化")
            return Self.view(.pc)
        }
        var stages: [CaptureStage] = []
        do {
            _ = try await engine.capture(.init(url: Self.address, sizes: .pc), dataStore: nil) { stages.append($0) }
            XCTFail("非 HTML 不应返回产物")
        } catch { XCTAssertEqual(error as? CaptureError, .blocked("网址没有返回 HTML 页面。")) }
        XCTAssertEqual(stages, [.opening, .loading(.pc)])
        assertNoWindows()
    }

    func testHTTPResponsePoliciesWithSyntheticHeaders() throws {
        func response(_ code: Int, _ mime: String, attachment: Bool = false) throws -> HTTPURLResponse {
            var headers = ["Content-Type": mime]
            if attachment { headers["Content-Disposition"] = "Attachment; filename=sample.html" }
            return try XCTUnwrap(HTTPURLResponse(url: Self.address, statusCode: code, httpVersion: "HTTP/1.1", headerFields: headers))
        }
        XCTAssertNil(CaptureNavigation.mainResponseError(try response(304, "text/html"), canShow: true))
        XCTAssertNil(CaptureNavigation.mainResponseError(try response(200, "application/xhtml+xml"), canShow: true))
        XCTAssertEqual(CaptureNavigation.mainResponseError(try response(403, "text/html"), canShow: true),
                       .loadFailed("网页无法读取（HTTP 403）。"))
        for response in [try response(200, "image/png"), try response(200, "text/html", attachment: true)] {
            XCTAssertEqual(CaptureNavigation.mainResponseError(response, canShow: true), .blocked("网址没有返回 HTML 页面。"))
        }
    }

    @MainActor private func engine(fixture: String = "short.html", resolver: @escaping CaptureDNS.Resolver = { _ in ["93.184.216.34"] },
                                   timing: WKWebCaptureEngine.Timing = .init(),
                                   serialize: @escaping @MainActor (WKWebView, CaptureViewport) async throws -> SerializedView) -> WKWebCaptureEngine {
        _ = NSApplication.shared
        return WKWebCaptureEngine(serializer: Serializer(run: serialize), resolver: resolver,
                                  fixture: Self.fixtureDirectory.appendingPathComponent(fixture), timing: timing)
    }

    private static let assetKey = String(repeating: "a", count: 64) + ".png"

    private static func view(_ viewport: CaptureViewport, title: String? = nil, height: CGFloat? = nil) -> SerializedView {
        SerializedView(dom: dom, assets: [assetKey: CaptureAsset(sha256: String(repeating: "a", count: 64), mime: "image/png", data: "YQ==", bytes: 1)],
            title: title ?? " \(viewport.title)标题 ", headings: ["\(viewport.title)小标题"],
            pageSize: CGSize(width: viewport.size.width, height: height ?? viewport.size.height), stats: ["nodes": 5],
            fonts: ["PingFang SC"], warnings: ["1 个图片或背景无法归档，保留其他可编辑图层。"])
    }

    @MainActor private func hasWindows() -> Bool {
        NSApplication.shared.windows.contains { $0.identifier?.rawValue == "LabsWebCapture.CP1" }
    }

    @MainActor private func assertNoWindows(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(hasWindows(), file: file, line: line)
    }

    @MainActor private struct Serializer: PageSerializer {
        let run: @MainActor (WKWebView, CaptureViewport) async throws -> SerializedView
        func serialize(_ webView: WKWebView, viewport: CaptureViewport) async throws -> SerializedView { try await run(webView, viewport) }
    }

    @MainActor private final class ParkedSerializer: PageSerializer {
        private var pending: CheckedContinuation<SerializedView, Error>?
        let parked: @MainActor () -> Void
        init(parked: @escaping @MainActor () -> Void) { self.parked = parked }
        func serialize(_ webView: WKWebView, viewport: CaptureViewport) async throws -> SerializedView {
            try await withCheckedThrowingContinuation { pending = $0; parked() }
        }
        func release() { pending?.resume(throwing: CaptureError.cancelled); pending = nil }
    }

    private actor DNSProbe {
        private let responses: [Result<[String], URLError>]
        private let stallFirst: Bool
        private(set) var hosts: [String] = []
        init(_ responses: [Result<[String], URLError>], stallFirst: Bool = false) {
            self.responses = responses; self.stallFirst = stallFirst
        }
        func resolve(_ host: String) async throws -> [String] {
            let index = hosts.count
            hosts.append(host)
            if stallFirst && index == 0 { try await Task.sleep(for: .seconds(60)) }
            guard responses.indices.contains(index) else { throw URLError(.cannotFindHost) }
            return try responses[index].get()
        }
    }
}
