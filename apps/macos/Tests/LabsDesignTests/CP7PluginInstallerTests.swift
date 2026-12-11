import XCTest
@testable import LabsDesign

/// 内置插件从应用包拷到用户可见的文件夹（打包验收发现，2026-12-11）。
final class CP7PluginInstallerTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".build/cp7-tmp/plugin-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    private func makeSource(_ marker: String) throws -> URL {
        let source = root.appendingPathComponent("App.app/Contents/Resources/figma-importer-\(marker)", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        for name in CapturePluginInstaller.files { try "\(name) \(marker)".write(to: source.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        return source
    }

    func testCopiesPluginOutOfAppBundleAndOverwritesOnUpgrade() throws {
        let destination = root.appendingPathComponent("文稿/Labs Design/Figma 插件", isDirectory: true)
        let manifest = try CapturePluginInstaller.install(from: try makeSource("v1"), to: destination)
        XCTAssertEqual(manifest, destination.appendingPathComponent("manifest.json"))
        XCTAssertEqual(try String(contentsOf: manifest, encoding: .utf8), "manifest.json v1")

        // 用户在插件文件夹里多放的文件随整体替换移除；三份文件换成新版本。
        try "旧".write(to: destination.appendingPathComponent("多余.txt"), atomically: true, encoding: .utf8)
        try CapturePluginInstaller.install(from: try makeSource("v2"), to: destination)
        let names = try FileManager.default.contentsOfDirectory(atPath: destination.path).sorted()
        XCTAssertEqual(names, CapturePluginInstaller.files.sorted())
        for name in CapturePluginInstaller.files {
            XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent(name), encoding: .utf8), "\(name) v2")
        }
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: destination.deletingLastPathComponent().path)
        XCTAssertEqual(leftovers, ["Figma 插件"], "不得留下临时目录")
    }

    func testMissingSourceFileFailsWithoutTouchingDestination() throws {
        let source = try makeSource("v1")
        try FileManager.default.removeItem(at: source.appendingPathComponent("ui.html"))
        let destination = root.appendingPathComponent("Figma 插件", isDirectory: true)
        XCTAssertThrowsError(try CapturePluginInstaller.install(from: source, to: destination)) { error in
            XCTAssertTrue(error.localizedDescription.contains("ui.html"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    }

    func testLiveDestinationIsNilInTests() {
        XCTAssertNil(CapturePluginInstaller.liveDestination)
    }
}
