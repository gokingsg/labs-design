import ImageIO
import LabsWebsiteCore
import WebKit
import XCTest
@testable import LabsDesign

final class WC03RendererTests: XCTestCase {
    @MainActor private func renderer(rules: WC03Fixture, scripts: Bool = false,
                                    timeout: Duration = .seconds(15), observe: @escaping (WKWebView) -> Void = { _ in }) -> WKWebsiteRenderer {
        _ = NSApplication.shared
        return WKWebsiteRenderer(timeout: timeout, fixtureScripts: scripts, ruleStoreURL: rules.root, observeView: observe)
    }

    @MainActor func testPassingDualWidthAndScreenshotDimensions() async throws {
        let site = try WC03Fixture(), rules = try WC03Fixture()
        defer { site.remove(); rules.remove() }
        try site.file("assets/point.png", WC03Fixture.image)
        try site.html("""
            <main>
              <section data-block="intro"><p><img src="assets/point.png" alt="" loading="lazy"> 网站画布 · 离线验收夹具</p>
                <h1>由区块搭成的单页网站</h1><p>同一份页面，分别在桌面与移动宽度下检查。</p></section>
              <section data-block="details"><h2>双宽检查</h2><p>这张截图来自真实的 WebKit 离屏渲染。</p></section>
            </main>
            """, css: """
            *{box-sizing:border-box}body{margin:0;background:#f5f3eb;color:#18342d;font:18px -apple-system,sans-serif}
            main{height:1240px;padding:clamp(20px,6vw,90px)}section{padding:clamp(22px,5vw,70px);border-radius:18px;margin-bottom:24px;background:#10483c;color:#fff}
            section+section{background:#dbe9d6;color:#18342d} h1{font-size:clamp(38px,6vw,82px);line-height:1.1;max-width:14ch}p{line-height:1.6}img{width:8px;height:8px;border-radius:50%}
            """)
        let result = try await renderer(rules: rules).render(siteFolder: site.root, widths: WebsiteWidths.all)
        XCTAssertEqual(result.checks.count, 10)
        XCTAssertTrue(result.checks.allSatisfy(\.passed), "\(result)")
        XCTAssertTrue(result.warnings.isEmpty, "\(result.warnings)")
        for width in WebsiteWidths.all {
            let filename = try XCTUnwrap(result.screenshots[width])
            let url = site.root.appendingPathComponent(filename)
            let image = try png(url)
            XCTAssertEqual(image.width, width)
            XCTAssertEqual(image.height, 1240)
            XCTAssertEqual(result.pageHeights[width], image.height)
            if ProcessInfo.processInfo.environment["WC03_CAPTURE_EVIDENCE"] == "1" {
                let target = WC03Fixture.temporary.appendingPathComponent(filename)
                try Data(contentsOf: url).write(to: target, options: .atomic)
            }
        }
    }

    @MainActor func testEachPageCheckFailureIncludingBlockedExternalImage() async throws {
        let rules = try WC03Fixture(); defer { rules.remove() }
        let render = renderer(rules: rules, scripts: true)
        let scenarios: [(WebsiteCheck.Kind, String, [String])] = [
            (.sections, "<section data-block style='height:0'></section>", ["第 2 个区块"]),
            (.runtime, "<script>console.error('控制台测试'); Promise.reject(new Error('拒绝测试')); throw new Error('脚本报错测试');</script>",
             ["控制台测试", "拒绝测试", "脚本报错"]),
            (.overflow, "<div style='width:500px'>溢出</div>", ["溢出 125"]),
            (.resources, "<img src='assets/missing.png'>", ["assets/missing.png", "资源请求失败"]),
            (.resources, "<img src='https://example.com/x.png'>", ["https://example.com/x.png", "资源请求失败"]),
            (.placeholder, "<div data-placeholder>占位</div>", ["1 处残留占位"])
        ]
        for (kind, body, needles) in scenarios {
            let site = try WC03Fixture(); defer { site.remove() }
            try site.html("<section data-block>正常区块</section>" + body)
            let result = try await render.render(siteFolder: site.root, widths: [375])
            let failures = result.checks.filter { !$0.passed }
            XCTAssertEqual(failures.map(\.kind), [kind], "\(result)")
            for needle in needles { XCTAssertTrue(failures.first?.detail.contains(needle) == true, "\(result)") }
        }
    }

    @MainActor func testRejectsSymlinkAndNonImageExternalResources() async throws {
        let site = try WC03Fixture(), outside = try WC03Fixture(), rules = try WC03Fixture()
        defer { site.remove(); outside.remove(); rules.remove() }
        try outside.file("outside.png", WC03Fixture.image)
        try site.file("assets/local.png", WC03Fixture.image)
        let link = site.root.appendingPathComponent("assets/link.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside.root.appendingPathComponent("outside.png"))
        try site.html("<section data-block><img src='assets/link.png'>离线</section>",
                      css: "section{background-image:url(https://example.com/x.png)}")
        let result = try await renderer(rules: rules).render(siteFolder: site.root, widths: [375])
        let failures = result.checks.filter { !$0.passed }
        XCTAssertEqual(failures.map(\.kind), [.resources], "\(result)")
        let detail = try XCTUnwrap(failures.first?.detail)
        XCTAssertTrue(detail.contains("assets/link.png"), detail)
        XCTAssertTrue(detail.contains("https://example.com/x.png"), detail)
        for path in ["assets/%2E%2E%2Foutside.png", "assets/..%2foutside.png", "assets/%5Coutside.png"] {
            XCTAssertNil(WebsiteRenderSession.localPath(try XCTUnwrap(URL(string: "labs-site://preview/" + path))))
        }
    }

    @MainActor func testLongPageClipsAndStitches() async throws {
        let site = try WC03Fixture(), rules = try WC03Fixture()
        defer { site.remove(); rules.remove() }
        try site.html("<section data-block style='height:20000px;background:linear-gradient(#ff0000,#0000ff)'>长页面</section>")
        let result = try await renderer(rules: rules).render(siteFolder: site.root, widths: [375])
        XCTAssertTrue(result.checks.allSatisfy(\.passed), "\(result)")
        XCTAssertEqual(result.pageHeights[375], 20000)
        XCTAssertEqual(result.warnings.count, 1)
        XCTAssertTrue(result.warnings.first?.contains("16384") == true, "\(result)")
        let image = try png(site.root.appendingPathComponent(try XCTUnwrap(result.screenshots[375])))
        XCTAssertEqual(image.height, 16384)
        let top = try pixel(image, y: 5), bottom = try pixel(image, y: 16000)
        XCTAssertGreaterThan(top[0], top[2], "顶部应为红色")
        XCTAssertGreaterThan(bottom[2], bottom[0], "靠近截断线应为蓝色，而非重复绘制首段")
    }

    @MainActor func testTenSequentialRendersReleaseEveryView() async throws {
        let site = try WC03Fixture(), rules = try WC03Fixture()
        defer { site.remove(); rules.remove() }
        try site.html("<section data-block>释放测试</section>")
        final class WeakView {
            weak var view: WKWebView?
            init(_ view: WKWebView) { self.view = view }
        }
        var views: [WeakView] = []
        let render = renderer(rules: rules) { views.append(WeakView($0)) }
        for _ in 0..<10 {
            let result = try await render.render(siteFolder: site.root, widths: WebsiteWidths.all)
            XCTAssertEqual(result.screenshots.count, 2, "\(result)")
        }
        XCTAssertEqual(views.count, 20)
        for _ in 0..<50 where views.contains(where: { $0.view != nil }) { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertTrue(views.allSatisfy { $0.view == nil })
    }

    @MainActor func testFailedViewportDoesNotPreventNextViewport() async throws {
        let site = try WC03Fixture(), rules = try WC03Fixture()
        defer { site.remove(); rules.remove() }
        let render = renderer(rules: rules) { view in
            if view.frame.width == 375 { try? site.html("<section data-block>正常加载</section>") }
        }
        let result = try await render.render(siteFolder: site.root, widths: WebsiteWidths.all)
        XCTAssertEqual(result.checks.filter { !$0.passed }.map(\.width), Array(repeating: 1440, count: 5), "\(result)")
        XCTAssertEqual(result.screenshots, [375: "preview-375.png"])
        XCTAssertTrue(result.warnings.first?.contains("无法加载") == true, "\(result)")
    }

    @MainActor func testCancelsNavigationAfterLoadingEntry() async throws {
        let site = try WC03Fixture(), rules = try WC03Fixture()
        defer { site.remove(); rules.remove() }
        try site.file("assets/point.png", WC03Fixture.image)
        try site.html("""
            <section data-block>初始页面</section>
            <script>addEventListener('load', () => { location.href = 'assets/point.png'; });</script>
            """)
        let output = try await renderer(rules: rules, scripts: true).render(siteFolder: site.root, widths: [375])
        XCTAssertEqual(output.screenshots[375], "preview-375.png", "\(output)")
        XCTAssertEqual(output.checks.filter { !$0.passed }.map(\.kind), [.resources], "\(output)")
        XCTAssertTrue(output.checks.first { $0.kind == .resources }?.detail.contains("assets/point.png") == true)
    }

    @MainActor func testDeadlineReturnsFailedChecks() async throws {
        let site = try WC03Fixture(), rules = try WC03Fixture()
        defer { site.remove(); rules.remove() }
        try site.html("<section data-block>超时夹具</section>")
        let result = try await renderer(rules: rules, timeout: .zero).render(siteFolder: site.root, widths: WebsiteWidths.all)
        XCTAssertEqual(result.checks.count, 10)
        XCTAssertTrue(result.checks.allSatisfy { !$0.passed && $0.detail.contains("超时") }, "\(result)")
        XCTAssertTrue(result.screenshots.isEmpty)
    }

    private func png(_ url: URL) throws -> CGImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    private func pixel(_ image: CGImage, y: Int) throws -> [UInt8] {
        let slice = try XCTUnwrap(image.cropping(to: CGRect(x: 350, y: y, width: 1, height: 1)))
        let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(slice, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Array(UnsafeRawBufferPointer(start: context.data, count: 4))
    }
}
