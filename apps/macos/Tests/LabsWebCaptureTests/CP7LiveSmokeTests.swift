import AppKit
import ImageIO
import XCTest
@testable import LabsWebCapture

final class CP7LiveSmokeTests: XCTestCase {
    @MainActor func testPublicSites() async throws {
        guard ProcessInfo.processInfo.environment["LABS_CP7_LIVE"] == "1" else { throw XCTSkip("未启用真实站点冒烟。") }
        let root = CP7Smoke.repository.appendingPathComponent("apps/macos/.build/cp7-tmp/live-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        print("CP7 产物：\(root.path)")
        let engine = WKWebCaptureEngine(serializer: WKPageSerializer())
        for (site, address, strict) in [
            ("example", "https://example.com", true),
            ("wikipedia", "https://www.wikipedia.org", true),
            ("mdn", "https://developer.mozilla.org/zh-CN/", true),
            ("zhihu", "https://www.zhihu.com", false),
        ] {
            let url = try XCTUnwrap(URL(string: address))
            let before = CP7Smoke.windows
            let start = ContinuousClock.now
            let target = root.appendingPathComponent(site, isDirectory: true)
            let output: CaptureOutput
            do {
                output = try await engine.capture(.init(url: url), dataStore: nil) { print("CP7 \(site) \($0.text)") }
            } catch let error as CaptureError {
                print("CP7 \(site) 失败 · \(start.duration(to: .now)) · \(error.localizedDescription)")
                if strict { XCTFail("\(site)：\(error.localizedDescription)") }
                XCTAssertFalse(error.localizedDescription.isEmpty)
                XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
                XCTAssertEqual(CP7Smoke.windows, before)
                continue
            }
            XCTAssertEqual(CP7Smoke.windows, before)
            if strict { XCTAssertEqual(output.manifest.status, .ok, output.manifest.failures.joined(separator: "；")) }
            if output.manifest.status == .partial { XCTAssertFalse(output.manifest.failures.isEmpty) }
            print("CP7 \(site) \(output.manifest.status.rawValue) · \(start.duration(to: .now)) · \(output.manifest.finalURL)")
            for key in output.manifest.views.keys.sorted() {
                let view = try XCTUnwrap(output.manifest.views[key])
                print("CP7 \(site) \(key) \(view.width)×\(view.height) · \(view.stats.sorted { $0.key < $1.key }) · 素材 \(view.assetCount) · \(view.warnings)")
            }
            print("CP7 \(site) 全局警告：\(output.manifest.warnings)；部分失败：\(output.manifest.failures)")
            do { try CP7Smoke.persistAndValidate(output, at: target) }
            catch { XCTFail("\(site)：\(error.localizedDescription)") }
        }
    }
}

@MainActor enum CP7Smoke {
    static let repository = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    static var windows: Set<Int> {
        Set(NSApplication.shared.windows.filter { $0.identifier?.rawValue == "LabsWebCapture.CP1" }.map(\.windowNumber))
    }

    static func persistAndValidate(_ output: CaptureOutput, at target: URL) throws {
        let store = FileCaptureStore()
        let location = CaptureLocation.unassigned(root: target)
        let record = try store.save(output, in: location)
        XCTAssertEqual(try store.list(location), [record])
        let folder = try store.folderURL(for: record, in: location)
        let entries = try FileManager.default.contentsOfDirectory(atPath: folder.deletingLastPathComponent().path)
        XCTAssertFalse(entries.contains { $0.hasPrefix(".capture-") })
        let zip = target.appendingPathComponent("capture.zip")
        try FigmaBundleWriter().writeBundle(captureFolder: folder, to: zip)
        for viewport in record.views {
            for name in [viewport.screenshotName, viewport.thumbnailName] {
                let source = try XCTUnwrap(CGImageSourceCreateWithURL(folder.appendingPathComponent(name) as CFURL, nil))
                XCTAssertNotNil(CGImageSourceCreateImageAtIndex(source, 0, nil))
            }
        }
        let unzip = Process()
        let payload = Pipe()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-p", zip.path, CaptureLayout.figmaImportFile]
        unzip.standardOutput = payload
        try unzip.run()
        let zippedJSON = payload.fileHandleForReading.readDataToEndOfFile()
        unzip.waitUntilExit()
        XCTAssertEqual(unzip.terminationStatus, 0)
        XCTAssertEqual(zippedJSON, output.figmaImport)

        let validator = Process()
        validator.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        validator.arguments = ["node", Self.repository.appendingPathComponent("figma-plugin/tests/cp7-validate.mjs").path,
                               folder.appendingPathComponent(CaptureLayout.figmaImportFile).path] + record.views.map(\.rawValue)
        try validator.run()
        validator.waitUntilExit()
        XCTAssertEqual(validator.terminationStatus, 0, "实际插件入口未接受图层包：\(record.url)")
    }
}
