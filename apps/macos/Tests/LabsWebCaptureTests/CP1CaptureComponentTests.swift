import AppKit
import ImageIO
import XCTest
@testable import LabsWebCapture

final class CP1CaptureComponentTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let fixture = root.appendingPathComponent("tests/fixtures/capture/engine/long.html")

    @MainActor private func surface(_ viewport: CaptureViewport, scripts: Bool) throws -> (CaptureSurface, String) {
        _ = NSApplication.shared
        let url = try XCTUnwrap(Bundle.module.url(forResource: "capture-state", withExtension: "js", subdirectory: "Resources/scripts"))
        let source = try String(contentsOf: url, encoding: .utf8)
        let surface = CaptureSurface(viewport: viewport, scripts: scripts, source: source, dataStore: nil,
                                     resolver: { _ in XCTFail("离线 fixture 不应解析 DNS"); return [] }, fixture: Self.fixture)
        return (surface, source)
    }

    @MainActor private func load(_ surface: CaptureSurface) async throws {
        let url = try await CaptureDeadline<URL>().run(for: .seconds(15), failure: URLError(.timedOut), abort: { surface.close() }) {
            try await surface.navigation.load(Self.fixture, in: surface.web)
        }
        XCTAssertEqual(url, Self.fixture)
    }

    @MainActor func testDesktopLongPageRevealAndTilePixels() async throws {
        let (surface, source) = try surface(.pc, scripts: true)
        defer { surface.close() }
        try await load(surface)
        let initialWidth = try await surface.js("return document.getElementById('lazy').naturalWidth;") as? Int
        XCTAssertEqual(initialWidth, 0, "懒加载图片在预滚动之前尚未加载")
        let clipped = try await CaptureDeadline<Bool>().run(for: .seconds(50), failure: URLError(.timedOut), abort: { surface.close() }) {
            try await surface.stabilize(source: source, scripts: true)
            let state = try await surface.js("""
                const reveal = document.getElementById('reveal'), lazy = document.getElementById('lazy');
                const main = document.querySelector('main');
                return { reveal: +getComputedStyle(reveal).opacity,
                         y: reveal.getBoundingClientRect().top,
                         lazy: lazy.naturalWidth > 0, expanded: main.clientHeight > 16000,
                         fixed: getComputedStyle(document.getElementById('wall')).backgroundAttachment };
                """) as? [String: Any]
            let values = try XCTUnwrap(state)
            XCTAssertEqual(values["reveal"] as? Int, 1)
            XCTAssertEqual(values["lazy"] as? Bool, true)
            XCTAssertEqual(values["expanded"] as? Bool, true)
            XCTAssertEqual(values["fixed"] as? String, "scroll")
            let ticks = try await surface.js("return document.body.dataset.timerTicks;") as? String
            let shot = try await surface.screenshots()
            let laterTicks = try await surface.js("return document.body.dataset.timerTicks;") as? String
            XCTAssertNotNil(ticks)
            XCTAssertEqual(ticks, laterTicks)
            let scroll = try await surface.js("return scrollY;") as? Int
            XCTAssertEqual(scroll, 0)
            let image = try self.image(shot.full)
            XCTAssertEqual(image.width, 1440)
            XCTAssertEqual(image.height, 16_384)
            XCTAssertEqual(try self.image(shot.thumb).width, 400)
            XCTAssertEqual(try self.pixel(image, x: 2, y: 2), [195, 16, 47])
            XCTAssertNotEqual(try self.pixel(image, x: 2, y: 902), [195, 16, 47])
            XCTAssertNotEqual(try self.pixel(image, x: 2, y: 935), [22, 70, 45])
            let revealY = try XCTUnwrap(values["y"] as? Double)
            XCTAssertEqual(try self.pixel(image, x: 2, y: Int(revealY) + 5), [93, 40, 106])
            try self.evidence(shot.full, "桌面整页.png")
            try self.evidence(shot.thumb, "桌面首屏.png")
            return shot.clipped
        }
        XCTAssertTrue(clipped)
    }

    @MainActor func testMobileStaticStillRunsIsolatedScriptAndFreezesAnimation() async throws {
        let (surface, source) = try surface(.mobile, scripts: false)
        defer { surface.close() }
        try await load(surface)
        try await CaptureDeadline<Void>().run(for: .seconds(50), failure: URLError(.timedOut), abort: { surface.close() }) {
            try await surface.stabilize(source: source, scripts: false)
            let details = try await surface.js("""
                return { width: innerWidth, ua: navigator.userAgent, ran: 'pageScript' in document.body.dataset,
                         state: document.getAnimations()[0]?.playState };
                """) as? [String: Any]
            XCTAssertEqual(details?["width"] as? Int, 375)
            XCTAssertTrue((details?["ua"] as? String)?.contains("iPhone") == true)
            XCTAssertEqual(details?["ran"] as? Bool, false)
            XCTAssertEqual(details?["state"] as? String, "paused")
            let first = try await surface.screenshots()
            let second = try await surface.screenshots()
            XCTAssertEqual(first.thumb, second.thumb, "无限循环动画在两次首屏截图之间不能移动")
            XCTAssertEqual(try self.image(first.full).width, 375)
            XCTAssertEqual(try self.image(first.thumb).width, 195)
            try self.evidence(first.thumb, "移动首屏.png")
        }
    }

    @MainActor func testCancellationAndTimeoutCloseWindows() async throws {
        let (surface, _) = try surface(.mobile, scripts: false)
        let parked = expectation(description: "已进入抓取任务")
        let work = Task {
            try await CaptureDeadline<Void>().run(for: .seconds(30), failure: URLError(.timedOut), abort: { surface.close() }) {
                parked.fulfill()
                try await Task.sleep(for: .seconds(30))
            }
        }
        await fulfillment(of: [parked], timeout: 5)
        work.cancel()
        do { try await work.value; XCTFail("应取消") }
        catch { XCTAssertEqual(error as? CaptureError, .cancelled) }
        XCTAssertTrue(surface.isClosed)

        let (timed, _) = try self.surface(.mobile, scripts: false)
        do {
            try await CaptureDeadline<Void>().run(for: .milliseconds(20), failure: URLError(.timedOut), abort: { timed.close() }) {
                try await Task.sleep(for: .seconds(30))
            }
            XCTFail("应超时")
        } catch { XCTAssertEqual((error as? URLError)?.code, .timedOut) }
        XCTAssertTrue(timed.isClosed)
        XCTAssertFalse(NSApplication.shared.windows.contains { $0.identifier?.rawValue == "LabsWebCapture.CP1" })
    }

    @MainActor func testNetworkRuleRejectsAnyReservedAddress() async throws {
        _ = NSApplication.shared
        let surface = CaptureSurface(viewport: .mobile, scripts: false, source: "", dataStore: nil,
                                     resolver: { _ in ["93.184.216.34", "10.0.0.5"] }, fixture: nil)
        defer { surface.close() }
        let literal = try XCTUnwrap(URL(string: "http://192.168.1.10"))
        do {
            _ = try await surface.navigation.load(literal, in: surface.web)
            XCTFail("应先拒绝内网 IP 字面量")
        } catch {
            guard case .invalidURL = error as? CaptureError else { return XCTFail("收到意外错误：\(error)") }
        }
        let domain = try XCTUnwrap(URL(string: "https://example.com"))
        do {
            _ = try await surface.navigation.load(domain, in: surface.web)
            XCTFail("任一内网解析结果都应拦截")
        } catch { XCTAssertEqual(error as? CaptureError, .blocked("网页解析到非公开网络。")) }
        XCTAssertNil(surface.web.url)
        XCTAssertTrue(CaptureNavigation.retryable(URLError(.cannotFindHost)))
        XCTAssertTrue(CaptureNavigation.retryable(URLError(.networkConnectionLost)))
        XCTAssertFalse(CaptureNavigation.retryable(URLError(.serverCertificateUntrusted)))
    }

    private func image(_ png: Data) throws -> CGImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    private func pixel(_ image: CGImage, x: Int, y: Int) throws -> [UInt8] {
        let sample = try XCTUnwrap(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        let context = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: bytes, count: 3))
    }

    private func evidence(_ data: Data, _ name: String) throws {
        guard ProcessInfo.processInfo.environment["CP1_WRITE_EVIDENCE"] == "1" else { return }
        let folder = Self.root.appendingPathComponent("docs/evidence/CP1", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appendingPathComponent(name))
    }
}
