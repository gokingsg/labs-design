import WebKit
import XCTest
@testable import LabsWebCapture

final class CP8LiveCompareTests: XCTestCase {
    @MainActor func testExportPublicSites() async throws {
        let env = ProcessInfo.processInfo.environment
        guard env["LABS_CP8_LIVE"] == "1" else { throw XCTSkip("未启用 CP8 真实站点对拍。") }
        let run = try XCTUnwrap(env["LABS_CP8_RUN"], "请指定本轮对拍名称。")
        guard run.range(of: "^[a-zA-Z0-9_-]{1,60}$", options: .regularExpression) != nil else {
            throw CaptureError.io("对拍名称无效。")
        }
        let root = CP7Smoke.repository.appendingPathComponent("apps/macos/.build/cp8-tmp/\(run)/labs", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for (site, address) in [
            ("example", "https://example.com"),
            ("wikipedia", "https://www.wikipedia.org"),
            ("mdn", "https://developer.mozilla.org/zh-CN/"),
            ("github", "https://github.com"),
            ("apple", "https://www.apple.com.cn"),
        ] {
            if let filter = env["LABS_CP8_SITE"], filter != site { continue }
            let target = root.appendingPathComponent(site, isDirectory: true)
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
            let serializer: any PageSerializer = env["LABS_CP8_INSPECT_IMAGES"] == "1"
                ? CP8InspectImages(target: target) : WKPageSerializer()
            let engine = WKWebCaptureEngine(serializer: serializer)
            let url = try XCTUnwrap(URL(string: address))
            let before = CP7Smoke.windows
            let output: CaptureOutput
            do {
                output = try await engine.capture(.init(url: url), dataStore: nil) { print("CP8 \(site) \($0.text)") }
            } catch {
                try Data(error.localizedDescription.utf8).write(to: target.appendingPathComponent("error.txt"))
                XCTFail("\(site)：\(error.localizedDescription)")
                XCTAssertEqual(CP7Smoke.windows, before)
                continue
            }
            XCTAssertEqual(CP7Smoke.windows, before)
            try CP7Smoke.persistAndValidate(output, at: target)
            try output.figmaImport.write(to: target.appendingPathComponent(CaptureLayout.figmaImportFile), options: .atomic)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(output.manifest).write(to: target.appendingPathComponent(CaptureLayout.manifestFile))
            XCTAssertEqual(output.manifest.status, .ok, "\(site)：\(output.manifest.failures.joined(separator: "；"))")
        }
    }
}

/// 对拍可选诊断：只读当前帧图片选择状态，最终图层仍由生产序列化器生成。
@MainActor private struct CP8InspectImages: PageSerializer {
    let target: URL
    func serialize(_ webView: WKWebView, viewport: CaptureViewport) async throws -> SerializedView {
        let script = """
            const short = v => String(v || '').slice(0, 350);
            const describe = el => Array.from(el.attributes, a => [a.name, short(a.value)]);
            return JSON.stringify({ ua: navigator.userAgent, viewport: innerWidth, dpr: devicePixelRatio,
              images: Array.from(document.images, el => ({ attrs: describe(el), currentSrc: short(el.currentSrc),
                natural: [el.naturalWidth, el.naturalHeight], complete: el.complete,
                picture: el.parentElement?.tagName === 'PICTURE' ? describe(el.parentElement) : null,
                sources: Array.from(el.parentElement?.querySelectorAll(':scope > source') || [], describe),
              })) });
            """
        if let data = try? await CaptureScript.run(webView, script, world: CaptureScript.isolated) {
            try Data(data.utf8).write(to: target.appendingPathComponent("images-\(viewport.rawValue).json"))
        }
        return try await WKPageSerializer().serialize(webView, viewport: viewport)
    }
}
