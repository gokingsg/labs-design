import LabsWebsiteCore
import XCTest
@testable import LabsDesign

final class WC03ExporterTests: XCTestCase {
    private let required = ["index.html", "css/site.css", "preview-1440.png", "preview-375.png"]

    func testGateRecordsEachRefusal() throws {
        let fixture = try WC03Fixture(); defer { fixture.remove() }
        let store = WC03StoreDouble(), exporter = WebsiteExporter(store: store)
        let complete = WC03Fixture.version()
        for path in required { try fixture.file(complete.folder + "/" + path, Data("测试".utf8)) }

        func blocked(_ version: WebsiteVersionRecord, _ detail: String) {
            let count = store.exportsLog.count
            XCTAssertThrowsError(try exporter.export(version, fixture.project)) {
                XCTAssertEqual($0 as? WebsiteError, WebsiteError(detail))
            }
            XCTAssertEqual(store.exportsLog.count, count + 1)
            XCTAssertEqual(store.exportsLog.last?.status, .blocked)
            XCTAssertEqual(store.exportsLog.last?.file, "")
            XCTAssertEqual(store.exportsLog.last?.error, detail)
        }
        var version = complete
        version.widths = [1440]
        blocked(version, "缺少 375 宽度的渲染。")
        version = complete
        version.checks[0].passed = false; version.checks[1].passed = false
        blocked(version, "有 2 项检查未通过。")
        version.checks = []
        blocked(version, "缺少渲染检查记录。")
        version = complete
        version.widths.append(320)
        blocked(version, "渲染宽度记录无效。")
        version = complete
        version.folder = "../站点"
        blocked(version, "渲染目录记录无效。")
        for path in required {
            let relative = complete.folder + "/" + path
            try FileManager.default.removeItem(at: fixture.root.appendingPathComponent(relative))
            blocked(complete, "渲染文件缺失：\(path)。")
            try fixture.file(relative, Data("测试".utf8))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("导出").path))
    }

    func testArchiveOrderCompatibilityAndNameCollision() throws {
        let fixture = try WC03Fixture(); defer { fixture.remove() }
        let store = WC03StoreDouble(), exporter = WebsiteExporter(store: store)
        let version = WC03Fixture.version()
        for path in required + ["manifest.json", "assets/z.png", "assets/nested/b.png", "assets/a.png"] {
            try fixture.file(version.folder + "/" + path, Data(path.utf8))
        }
        let records = try (1...3).map { _ in try exporter.export(version, fixture.project) }
        XCTAssertEqual(records.map(\.file), ["导出/验收项目-网站-v1.zip", "导出/验收项目-网站-v1 2.zip", "导出/验收项目-网站-v1 3.zip"])
        XCTAssertEqual(records, store.exportsLog)
        XCTAssertTrue(records.allSatisfy { $0.status == .ok && $0.error == nil })
        let zip = fixture.root.appendingPathComponent(records[0].file)
        let second = fixture.root.appendingPathComponent(records[1].file)
        XCTAssertEqual(try Data(contentsOf: zip), try Data(contentsOf: second))
        let verified = try run("/usr/bin/unzip", ["-t", zip.path], in: fixture.root)
        XCTAssertTrue(verified.contains("No errors detected"), verified)
        let listed = try run("/usr/bin/unzip", ["-Z", "-1", zip.path], in: fixture.root)
        let entries = ["index.html", "css/site.css", "assets/a.png", "assets/nested/b.png", "assets/z.png"]
        XCTAssertEqual(listed.split(whereSeparator: \.isNewline).map(String.init), entries)
        let extracted = fixture.root.appendingPathComponent("解压", isDirectory: true)
        _ = try run("/usr/bin/ditto", ["-x", "-k", zip.path, extracted.path], in: fixture.root)
        for entry in entries {
            XCTAssertEqual(try Data(contentsOf: extracted.appendingPathComponent(entry)), Data(entry.utf8))
        }
        let output = fixture.root.appendingPathComponent("导出")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: output.path).count, 3)
    }

    func testSymlinkCannotSupplyProofAndFailedLogRollsBackZip() throws {
        let fixture = try WC03Fixture(); defer { fixture.remove() }
        let store = WC03StoreDouble(), exporter = WebsiteExporter(store: store)
        let version = WC03Fixture.version()
        for path in required where path != "preview-375.png" { try fixture.file(version.folder + "/" + path, WC03Fixture.image) }
        try fixture.file("outside.png", WC03Fixture.image)
        let mobile = fixture.root.appendingPathComponent(version.folder + "/preview-375.png")
        try FileManager.default.createSymbolicLink(at: mobile, withDestinationURL: fixture.root.appendingPathComponent("outside.png"))
        XCTAssertThrowsError(try exporter.export(version, fixture.project))
        XCTAssertEqual(store.exportsLog.last?.status, .blocked)
        try FileManager.default.removeItem(at: mobile)
        try WC03Fixture.image.write(to: mobile)
        store.rejectExport = true
        XCTAssertThrowsError(try exporter.export(version, fixture.project))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: fixture.root.appendingPathComponent("导出").path).isEmpty)
    }

    private func run(_ executable: String, _ args: [String], in folder: URL) throws -> String {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        process.currentDirectoryURL = folder
        process.environment = ["LC_ALL": "C", "TMPDIR": folder.path]
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertEqual(process.terminationStatus, 0, text)
        return text
    }
}
