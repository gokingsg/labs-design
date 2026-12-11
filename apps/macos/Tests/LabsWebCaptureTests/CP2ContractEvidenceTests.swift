@testable import LabsWebCapture
import AppKit
import WebKit
import XCTest

final class CP2ContractEvidenceTests: XCTestCase {
    @MainActor
    func testUpstreamSerializerEmitsTransformInBothWorlds() async throws {
        let root = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in
            url.deletingLastPathComponent()
        }
        let fixture = root.appendingPathComponent("tests/fixtures/capture/serialize/rotation.html")
        let upstream = root.appendingPathComponent("packages/capture/upstream/dom-serializer.cjs")
        let source = try String(contentsOf: upstream, encoding: .utf8)
        let export = try XCTUnwrap(source.range(of: "module.exports = { serializeDOM };"))
        XCTAssertEqual(try CaptureScript.serializerSource(), source.replacingOccurrences(of: "module.exports = { serializeDOM };\n", with: ""))
        let script = String(source[..<export.lowerBound]) + """

        const dom = await serializeDOM({externalAssets: true, mode: 'absolute'});
        return JSON.stringify({dom, pageScriptRan: document.documentElement.hasAttribute('data-page-script-ran')});
        """

        _ = NSApplication.shared
        for scriptsEnabled in [true, false] {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            config.defaultWebpagePreferences.allowsContentJavaScript = scriptsEnabled
            let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: config)
            let window = NSWindow(contentRect: NSRect(x: -2500, y: -2500, width: 800, height: 600),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = webView
            window.orderFrontRegardless()
            defer { window.orderOut(nil) }

            let loaded = expectation(description: "本地旋转测试页加载")
            let navigation = CP2FixtureNavigation(loaded: loaded)
            webView.navigationDelegate = navigation
            webView.loadFileURL(fixture, allowingReadAccessTo: fixture)
            await fulfillment(of: [loaded], timeout: 10)
            guard navigation.finished else { return }

            let world = scriptsEnabled ? WKContentWorld.page : .world(name: "CP2 验收")
            let jsonValue: String? = try await withCheckedThrowingContinuation { continuation in
                webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: world) { result in
                    continuation.resume(with: result.map { $0 as? String })
                }
            }
            let json = try XCTUnwrap(jsonValue)
            let result = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
            XCTAssertEqual(result["pageScriptRan"] as? Bool, scriptsEnabled)
            let dom = try XCTUnwrap(result["dom"] as? [String: Any])
            var pending = [try XCTUnwrap(dom["root"] as? [String: Any])]
            var counts: [String: Int] = [:]
            var texts: Set<String> = []
            while let node = pending.popLast() {
                counts[try XCTUnwrap(node["type"] as? String), default: 0] += 1
                if let text = node["text"] as? String { texts.insert(text) }
                pending += node["children"] as? [[String: Any]] ?? []
            }
            XCTAssertEqual(counts, ["element": 3, "text": 2, "transform": 1])
            XCTAssertEqual(texts, ["旋转图层对照", "旋转后仍应可编辑"])
            XCTAssertTrue(try XCTUnwrap(dom["assets"] as? [Any]).isEmpty)
            let countsJSON = try JSONSerialization.data(withJSONObject: counts, options: .sortedKeys)
            print("CP2 DOM: 网页脚本=\(scriptsEnabled)，节点=\(String(decoding: countsJSON, as: UTF8.self))，素材=0")
        }
    }
}

@MainActor
private final class CP2FixtureNavigation: NSObject, WKNavigationDelegate {
    let loaded: XCTestExpectation
    var finished = false

    init(loaded: XCTestExpectation) { self.loaded = loaded }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finished = true
        loaded.fulfill()
    }
}
