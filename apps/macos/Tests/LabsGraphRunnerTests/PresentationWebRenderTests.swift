import AppKit
import Foundation
@testable import LabsGraphRunner
import WebKit
import XCTest

private final class PresentationProbe: NSObject, WKURLSchemeHandler, @unchecked Sendable {
  private let lock = NSLock()
  private var requests: [String] = []
  var count: Int { lock.lock(); defer { lock.unlock() }; return requests.count }
  func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
    let path = task.request.url?.path ?? ""
    lock.lock(); requests.append(path); lock.unlock()
    let css = Data("body{border:2px solid red}".utf8)
    let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+nmQAAAABJRU5ErkJggg==")!
    let data = path.hasSuffix(".css") ? css : png
    task.didReceive(URLResponse(url: task.request.url!, mimeType: path.hasSuffix(".css") ? "text/css" : "image/png", expectedContentLength: data.count, textEncodingName: nil))
    task.didReceive(data); task.didFinish()
  }
  func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

@MainActor private final class PresentationControl: NSObject, WKNavigationDelegate {
  private var pending: CheckedContinuation<Void, Error>?
  func load(_ web: WKWebView, html: String) async throws {
    web.navigationDelegate = self
    try await withCheckedThrowingContinuation { continuation in
      pending = continuation
      web.loadHTMLString(html, baseURL: nil)
    }
  }
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { pending?.resume(); pending = nil }
  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { pending?.resume(throwing: error); pending = nil }
}

@MainActor final class PresentationWebRenderTests: XCTestCase {
  private var root: URL { (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() } }
  func testRuleBlocksSubresourcesAndScriptWithUnblockedControl() async throws {
    let dir = root.appendingPathComponent("apps/macos/.build/pc05b-tmp/rules-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let html = """
    <!doctype html><html><head><link rel="stylesheet" href="pc05probe://host/external.css"><script src="pc05probe://host/external.js"></script></head>
    <body style="margin:0;background:rgb(20,40,60)"><img src="pc05probe://host/image.png"><a href="pc05probe://host/jump">跳转</a><script>document.body.style.background='rgb(255,0,0)'</script></body></html>
    """
    let controlProbe = PresentationProbe()
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent(); config.defaultWebpagePreferences.allowsContentJavaScript = false
    config.setURLSchemeHandler(controlProbe, forURLScheme: "pc05probe")
    let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 120, height: 80), configuration: config)
    let control = PresentationControl()
    try await control.load(web, html: html)
    XCTAssertGreaterThan(controlProbe.count, 0, "无规则对照必须真实触发子资源请求")
    let blocked = PresentationProbe()
    let renderer = PresentationWebRenderer(ruleStoreDirectory: dir, probe: blocked)
    let png = try await renderer.snapshot(html: html, width: 120, height: 80)
    XCTAssertEqual(blocked.count, 0)
    let bitmap = try XCTUnwrap(NSBitmapImageRep(data: png))
    XCTAssertEqual(bitmap.pixelsWide, 120); XCTAssertEqual(bitmap.pixelsHigh, 80)
    let color = try XCTUnwrap(bitmap.colorAt(x: 110, y: 70)?.usingColorSpace(.sRGB))
    XCTAssertLessThan(color.redComponent, 0.3, "脚本不得执行")
    XCTAssertGreaterThan(color.blueComponent, color.redComponent)
  }
}
