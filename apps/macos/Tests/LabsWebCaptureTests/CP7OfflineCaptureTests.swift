import AppKit
import ImageIO
import XCTest
@testable import LabsWebCapture

final class CP7OfflineCaptureTests: XCTestCase {
    @MainActor func testLocalInlineFramesKeepMainPageAndPixels() async throws {
        let fixture = CP7Smoke.repository.appendingPathComponent("tests/fixtures/capture/engine/cp7-iframes.html")
        let engine = WKWebCaptureEngine(serializer: WKPageSerializer(), resolver: { _ in ["93.184.216.34"] }, fixture: fixture)
        let url = try CaptureURLPolicy.normalize("example.com")
        let before = CP7Smoke.windows
        let output = try await engine.capture(.init(url: url, sizes: .pc), dataStore: nil) { _ in }
        XCTAssertEqual(CP7Smoke.windows, before)
        XCTAssertEqual(output.manifest.status, .ok)
        XCTAssertEqual(output.manifest.title, "子框架本地验收")
        XCTAssertEqual(output.manifest.headings, ["主页面仍可抓取"])
        XCTAssertEqual(output.manifest.views["pc"]?.stats["regions"], 2)
        let png = try XCTUnwrap(output.screenshots[.pc])
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(try pixel(image, y: 125), [223, 32, 48], "srcdoc 子框架背景须出现在整页截图中")
        XCTAssertEqual(try pixel(image, y: 225), [32, 160, 96], "about:blank 子框架的写入内容须出现在截图中")

        let root = CP7Smoke.repository.appendingPathComponent("apps/macos/.build/cp7-tmp/cp7-frames-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try CP7Smoke.persistAndValidate(output, at: root)
    }

    /// 系统为深色外观时，网页仍按浅色配色方案抓取（集成负责人修正，2026-12-11）。
    @MainActor func testCaptureUsesLightColorSchemeEvenWhenSystemIsDark() async throws {
        let previous = NSApp?.appearance
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        defer { NSApplication.shared.appearance = previous }
        let fixture = CP7Smoke.repository.appendingPathComponent("tests/fixtures/capture/engine/cp7-color-scheme.html")
        let engine = WKWebCaptureEngine(serializer: WKPageSerializer(), resolver: { _ in ["93.184.216.34"] }, fixture: fixture)
        let output = try await engine.capture(.init(url: try CaptureURLPolicy.normalize("example.com"), sizes: .pc),
                                              dataStore: nil) { _ in }
        let png = try XCTUnwrap(output.screenshots[.pc])
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(try pixel(image, y: 400), [240, 200, 40], "深色系统外观不得透给网页的 prefers-color-scheme")
    }

    func testInlineNavigationExceptionIsOnlyForTwoSubframeURLs() throws {
        for address in ["about:blank", "about:srcdoc", "about:other", "data:text/html,test", "file:///local.html"] {
            let url = try XCTUnwrap(URL(string: address))
            XCTAssertFalse(CaptureNavigation.isInlineFrame(url, isMainFrame: true))
            XCTAssertEqual(CaptureNavigation.isInlineFrame(url, isMainFrame: false),
                           address == "about:blank" || address == "about:srcdoc")
        }
    }

    private func pixel(_ image: CGImage, y: Int) throws -> [UInt8] {
        let sample = try XCTUnwrap(image.cropping(to: CGRect(x: 200, y: y, width: 1, height: 1)))
        let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Array(UnsafeBufferPointer(start: try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self), count: 3))
    }
}
