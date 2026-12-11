import AppKit
import CryptoKit
import ImageIO
import WebKit
import XCTest
@testable import LabsWebCapture

final class CP2PageSerializerTests: XCTestCase {
    @MainActor
    func testLocalPageRoundTrip() async throws {
        let fixture = try await CP2WebFixture.load("page.html", in: self)
        defer { fixture.close() }
        let before = try await styleState(fixture.view)
        let usesDrawSwitch = fixture.view.responds(to: NSSelectorFromString("_drawsBackground")) &&
            fixture.view.responds(to: NSSelectorFromString("_setDrawsBackground:"))
        let drawsBackground = usesDrawSwitch ? fixture.view.value(forKey: "drawsBackground") as? Bool : nil
        if !usesDrawSwitch { fixture.view.underPageBackgroundColor = .magenta }
        let result = try await WKPageSerializer().serialize(fixture.view, viewport: .pc)
        let after = try await styleState(fixture.view)
        XCTAssertEqual(before, after, "区域截取后必须恢复滚动、内联样式和原有标记")
        if usesDrawSwitch {
            XCTAssertEqual(fixture.view.value(forKey: "drawsBackground") as? Bool, drawsBackground)
        } else {
            XCTAssertEqual(fixture.view.underPageBackgroundColor, .magenta)
        }

        XCTAssertEqual(result.title, "网页归档测试")
        XCTAssertEqual(result.headings, ["主标题", "段落标题", "三级标题"])
        XCTAssertGreaterThan(result.pageSize.height, fixture.view.bounds.height)
        XCTAssertEqual(result.pageSize.width, fixture.view.bounds.width)
        XCTAssertTrue(result.fonts.contains("monospace"))
        XCTAssertEqual(result.warnings, ["1 个图片或背景无法归档，保留其他可编辑图层。"])
        let dom = try decode(result)
        let nodes = try flatten(dom)
        let typeCounts = Dictionary(grouping: nodes, by: { ($0["type"] as? String) ?? "" }).mapValues(\.count)
        XCTAssertEqual(typeCounts, ["element": 13, "text": 8, "transform": 1, "svg": 1, "image": 7, "region": 2])
        XCTAssertEqual(result.stats["images"], 7)
        XCTAssertEqual(result.stats["regions"], 2)
        XCTAssertEqual(result.stats, dom["stats"] as? [String: Int])
        XCTAssertEqual(result.fonts, dom["fonts"] as? [String])
        XCTAssertEqual(result.warnings, dom["warnings"] as? [String])
        XCTAssertEqual(Set(nodes.compactMap { $0["text"] as? String }),
                       ["主标题", "段落标题", "三级标题", "截断示例abcdefghijklmnop", "渐变与阴影", "旋转文字", "可编辑输入", "选项甲"])
        XCTAssertTrue(try XCTUnwrap(dom["assets"] as? [Any]).isEmpty)
        let typed = try XCTUnwrap(nodes.first { ($0["text"] as? String)?.hasPrefix("截断示例") == true }?["styles"] as? [String: Any])
        XCTAssertEqual(typed["fontFamily"] as? String, "monospace")
        XCTAssertEqual(typed["lineHeight"] as? Int, 26)
        XCTAssertEqual(typed["fontWeight"] as? String, "700")
        XCTAssertEqual(typed["ellipsis"] as? Bool, true)
        let vector = try XCTUnwrap(nodes.first { $0["type"] as? String == "svg" }?["svg"] as? String)
        XCTAssertTrue(vector.contains("<rect"))
        XCTAssertFalse(vector.contains("<script"))
        XCTAssertFalse(vector.contains("onclick"))
        XCTAssertFalse(vector.contains("onmouseover"))
        let gradient = try XCTUnwrap(named("div#gradient", in: nodes)["styles"] as? [String: Any])
        XCTAssertNotNil(gradient["gradient"] as? [String: Any])
        XCTAssertEqual((gradient["shadows"] as? [[String: Any]])?.count, 1)
        let flex = try XCTUnwrap(named("div#layout", in: nodes)["layout"] as? [String: Any])
        XCTAssertEqual(flex["mode"] as? String, "HORIZONTAL")
        XCTAssertEqual(flex["gap"] as? Int, 9)
        XCTAssertNotNil(try named("div#rotated", in: nodes)["rotation"] as? [String: Double])
        XCTAssertTrue(nodes.contains { $0["tag"] as? String == "input" })
        XCTAssertTrue(nodes.contains { $0["tag"] as? String == "select" })

        let png = try key(for: named("img PNG", in: nodes))
        XCTAssertEqual(try key(for: named("img 重复 PNG", in: nodes)), png)
        XCTAssertEqual((try named("div#background", in: nodes)["styles"] as? [String: Any])?["bgImage"] as? String,
                       "/web-assets/" + png)
        XCTAssertEqual(result.assets[png]?.mime, "image/png")
        XCTAssertEqual(result.assets[try key(for: named("img JPEG", in: nodes))]?.mime, "image/jpeg")
        XCTAssertEqual(result.assets[try key(for: named("img GIF", in: nodes))]?.mime, "image/gif")
        for (name, width) in [("img WebP", 2500), ("img SVG 图片", 21)] {
            let file = try key(for: named(name, in: nodes))
            XCTAssertEqual(result.assets[file]?.mime, "image/png")
            let image = try image(file, in: result)
            XCTAssertEqual(image.width, width)
            XCTAssertGreaterThan(image.height, 0)
        }
        for node in nodes where node["type"] as? String == "image" {
            XCTAssertNil(node["remote"])
            XCTAssertNil(node["asset"])
        }
        XCTAssertNil(try named("img 超限图片", in: nodes)["src"])

        let regions = try XCTUnwrap(dom["regions"] as? [[String: Any]])
        XCTAssertEqual(regions.compactMap { $0["reason"] as? String }, ["canvas", "iframe"])
        let canvas = try image(XCTUnwrap(regions.first?["file"] as? String), in: result)
        let frame = try image(XCTUnwrap(regions.last?["file"] as? String), in: result)
        for region in [canvas, frame] {
            XCTAssertEqual(region.width, 120)
            XCTAssertEqual(region.height, 56)
        }
        let red = try pixel(canvas, x: 20, y: 18), blank = try pixel(canvas, x: 95, y: 43)
        let blue = try pixel(frame, x: 20, y: 18)
        XCTAssertGreaterThan(red[0], 200)
        XCTAssertLessThan(red[1], 75, "强制可见的绿色覆盖层不应进入截图")
        XCTAssertGreaterThan(blue[2], 200)
        XCTAssertLessThan(blue[0], 70, "折叠线下方 iframe 应滚动后截取")
        if usesDrawSwitch { XCTAssertEqual(blank[3], 0, "支持绘制开关的 WebKit 应保留透明背景") }
        print("CP2 区域像素: canvas=\(red)，空白=\(blank)，iframe=\(blue)")
        XCTAssertEqual(result.assets.count, 7)
        for (key, asset) in result.assets.sorted(by: { $0.key < $1.key }) {
            let bytes = try XCTUnwrap(Data(base64Encoded: asset.data))
            XCTAssertEqual(asset.bytes, bytes.count)
            let sha = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            XCTAssertEqual(asset.sha256, sha)
            XCTAssertTrue(key.hasPrefix(sha + "."))
            print("CP2 素材: \(key) \(asset.mime) \(asset.bytes) 字节")
        }
        let stats = try JSONSerialization.data(withJSONObject: result.stats, options: .sortedKeys)
        let types = try JSONSerialization.data(withJSONObject: typeCounts, options: .sortedKeys)
        print("CP2 摘要: \(Int(result.pageSize.width))×\(Int(result.pageSize.height))；节点 \(String(decoding: types, as: UTF8.self))；统计 \(String(decoding: stats, as: UTF8.self))；字体 \(result.fonts)")
    }

    @MainActor
    func testStaticWorldHeadingLimitAndNoRootError() async throws {
        let fixture = try await CP2WebFixture.load("rotation.html", in: self, scripts: false)
        defer { fixture.close() }
        _ = try await CaptureScript.run(fixture.view, """
            for (let i = 1; i <= 34; ++i) {
              const title = document.createElement('h3');
              title.textContent = ` 补充标题 ${i} `;
              document.body.append(title);
            }
            """, world: CaptureScript.isolated)
        let serializer = WKPageSerializer()
        let result = try await serializer.serialize(fixture.view, viewport: .pc)
        let nodes = try flatten(decode(result))
        XCTAssertTrue(nodes.contains { $0["type"] as? String == "transform" })
        XCTAssertEqual(result.title, "旋转图层对照")
        XCTAssertEqual(result.headings, ["旋转图层对照"] + (1...31).map { "补充标题 \($0)" })
        let pageScript = try await CaptureScript.run(fixture.view, "return document.documentElement.getAttribute('data-page-script-ran');",
                                                     world: CaptureScript.isolated)
        XCTAssertNil(pageScript)
        _ = try await CaptureScript.run(fixture.view, "document.body.style.display = 'none';", world: CaptureScript.isolated)
        do {
            _ = try await serializer.serialize(fixture.view, viewport: .pc)
            XCTFail("空根节点必须报错")
        } catch let error as CaptureError {
            XCTAssertEqual(error, .loadFailed("浏览器没有捕获到可用页面内容。"))
        }
    }

    @MainActor
    func testRegionBudgetAndFailureStop() async throws {
        let fixture = try await CP2WebFixture.load("rotation.html", in: self)
        defer { fixture.close() }
        _ = try await CaptureScript.run(fixture.view, """
            for (let i = 0; i < 26; i++) {
              const canvas = document.createElement('canvas');
              canvas.style.display = 'block';
              canvas.width = i === 0 ? 2400 : 10;
              canvas.height = i === 0 ? 2000 : 10;
              document.body.append(canvas);
            }
            """, world: CaptureScript.isolated)
        var attempts: [Int] = []
        let serializer = WKPageSerializer(network: .live, pageFetch: CapturePageImageFetch.load) { _, region in
            attempts.append(region.index)
            throw CaptureImageError.unavailable
        }
        let result = try await serializer.serialize(fixture.view, viewport: .pc)
        XCTAssertEqual(result.stats["regions"], 26)
        XCTAssertEqual(attempts, [1], "跳过超面积的区域；第一次截图失败后不再尝试")
        XCTAssertEqual(result.warnings, ["部分视频、画布或嵌入区域无法保留截图。", "动效区域已达到截图上限，文字和其他图层仍可编辑。"])
        XCTAssertTrue(result.assets.isEmpty)

        let bitmap = try XCTUnwrap(CaptureArchiveImage.context(width: 10, height: 10))
        let png = try XCTUnwrap(CaptureArchiveImage.encodePNG(XCTUnwrap(bitmap.makeImage())))
        attempts = []
        let limited = WKPageSerializer(network: .live, pageFetch: CapturePageImageFetch.load) { _, region in
            attempts.append(region.index)
            return png
        }
        let limitedResult = try await limited.serialize(fixture.view, viewport: .pc)
        XCTAssertEqual(attempts, Array(1...23))
        XCTAssertEqual(limitedResult.warnings, result.warnings)
        XCTAssertEqual(limitedResult.assets.count, 1, "同字节的区域截图也去重")
    }

    @MainActor
    func testRegionCanSpanBothViewportAxes() async throws {
        let fixture = try await CP2WebFixture.load("rotation.html", in: self)
        defer { fixture.close() }
        _ = try await CaptureScript.run(fixture.view, """
            const canvas = document.createElement('canvas');
            canvas.width = 860;
            canvas.height = 720;
            document.body.append(canvas);
            const context = canvas.getContext('2d');
            context.fillStyle = '#ff1616';
            context.fillRect(0, 0, 100, 100);
            context.fillStyle = '#1644ff';
            context.fillRect(800, 650, 60, 70);
            """, world: .page)
        let view = try await WKPageSerializer().serialize(fixture.view, viewport: .pc)
        XCTAssertTrue(view.warnings.isEmpty)
        let region = try XCTUnwrap((decode(view)["regions"] as? [[String: Any]])?.first)
        let canvas = try image(XCTUnwrap(region["file"] as? String), in: view)
        XCTAssertEqual(canvas.width, 860)
        XCTAssertEqual(canvas.height, 720)
        XCTAssertGreaterThan(try pixel(canvas, x: 50, y: 50)[0], 240)
        XCTAssertLessThan(try pixel(canvas, x: 50, y: 50)[2], 50)
        XCTAssertGreaterThan(try pixel(canvas, x: 830, y: 700)[2], 240)
        XCTAssertLessThan(try pixel(canvas, x: 830, y: 700)[0], 50)
    }

    private func decode(_ view: SerializedView) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: view.dom) as? [String: Any])
    }

    private func flatten(_ dom: [String: Any]) throws -> [[String: Any]] {
        var list = [try XCTUnwrap(dom["root"] as? [String: Any])]
        var offset = 0
        while offset < list.count {
            list += list[offset]["children"] as? [[String: Any]] ?? []
            offset += 1
        }
        return list
    }

    private func named(_ name: String, in nodes: [[String: Any]]) throws -> [String: Any] {
        try XCTUnwrap(nodes.first { $0["name"] as? String == name }, name)
    }

    private func key(for node: [String: Any]) throws -> String {
        let url = try XCTUnwrap(node["src"] as? String)
        XCTAssertTrue(url.hasPrefix("/web-assets/"))
        return String(url.dropFirst("/web-assets/".count))
    }

    private func image(_ key: String, in result: SerializedView) throws -> CGImage {
        let asset = try XCTUnwrap(result.assets[key], key)
        let data = try XCTUnwrap(Data(base64Encoded: asset.data))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    private func pixel(_ image: CGImage, x: Int, y: Int) throws -> [UInt8] {
        let crop = try XCTUnwrap(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        let bitmap = try XCTUnwrap(CaptureArchiveImage.context(width: 1, height: 1))
        bitmap.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Array(UnsafeBufferPointer(start: try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self), count: 4))
    }

    @MainActor
    private func styleState(_ view: WKWebView) async throws -> String? {
        try await CaptureScript.run(view, """
            return JSON.stringify([scrollX, scrollY, ...Array.from(document.querySelectorAll('*'), element =>
              ['style', 'data-dw-region', 'data-dw-rotation'].map(name => element.getAttribute(name)))]);
            """, world: CaptureScript.isolated)
    }
}

@MainActor
final class CP2WebFixture: NSObject, WKNavigationDelegate {
    let view: WKWebView
    private let window: NSWindow
    private let loaded: XCTestExpectation
    private var navigationResult: Result<Void, Error>?

    static func load(_ name: String, in test: XCTestCase, scripts: Bool = true) async throws -> CP2WebFixture {
        let root = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        let file = root.appendingPathComponent("tests/fixtures/capture/serialize/\(name)")
        let fixture = CP2WebFixture(scripts: scripts, loaded: test.expectation(description: "加载本地测试页"))
        fixture.view.loadFileURL(file, allowingReadAccessTo: file)
        await test.fulfillment(of: [fixture.loaded], timeout: 15)
        do { try XCTUnwrap(fixture.navigationResult).get() }
        catch { fixture.close(); throw error }
        return fixture
    }

    private init(scripts: Bool, loaded: XCTestExpectation) {
        _ = NSApplication.shared
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = scripts
        view = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        window = NSWindow(contentRect: NSRect(x: -2500, y: -2500, width: 800, height: 600),
                          styleMask: [.borderless], backing: .buffered, defer: false)
        self.loaded = loaded
        super.init()
        view.navigationDelegate = self
        window.contentView = view
        window.orderFrontRegardless()
    }

    func close() { view.stopLoading(); window.orderOut(nil) }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(.success(())) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(.failure(error)) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(.failure(error)) }

    private func finish(_ result: Result<Void, Error>) {
        guard navigationResult == nil else { return }
        navigationResult = result
        loaded.fulfill()
    }
}
