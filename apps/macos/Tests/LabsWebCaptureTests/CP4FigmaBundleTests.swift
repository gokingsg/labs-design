import Foundation
import XCTest
@testable import LabsWebCapture

final class CP4FigmaBundleTests: XCTestCase {
    private let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    private let fm = FileManager.default

    private func withFixture(_ body: (URL) throws -> Void) throws {
        let directory = repo.appendingPathComponent("apps/macos/.build/cp7-tmp/cp4-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }
        try body(directory)
    }

    private func run(_ program: String, _ args: [String], in directory: URL) throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = args
        process.currentDirectoryURL = directory
        process.environment = ["LC_ALL": "en_US.UTF-8", "TMPDIR": directory.path]
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertEqual(process.terminationStatus, 0, text)
        return text
    }

    func testZipDeterminismAndSystemExtraction() throws {
        try withFixture { directory in
            var rng = SystemRandomNumberGenerator()
            let entries: [(String, Data)] = [
                ("中文/", Data()), ("中文/空目录/", Data()), ("中文/空文件.txt", Data()),
                ("中文/说明.txt", Data(String(repeating: "网页图层\n", count: 2048).utf8)),
                ("随机.bin", Data((0..<1_048_576).map { _ in UInt8.random(in: .min ... .max, using: &rng) }))
            ]
            func encode() throws -> Data {
                var zip = ZipWriter()
                for (path, data) in entries { try zip.append(path: path, data: data) }
                return zip.finish()
            }
            let zip = try encode()
            XCTAssertEqual(zip, try encode())
            XCTAssertEqual(zip[7] & 0x08, 0x08) // 通用标志位 11：文件名为 UTF-8。
            XCTAssertEqual(Array(zip[10..<14]), [0, 0, 0x21, 0]) // 固定 DOS 日期和时间。
            try zip.write(to: directory.appendingPathComponent("通用.zip"))
            let check = try run("/usr/bin/unzip", ["-t", "通用.zip"], in: directory)
            XCTAssertTrue(check.contains("No errors detected"), check)
            let methods = try run("/usr/bin/unzip", ["-lv", "通用.zip"], in: directory)
            XCTAssertTrue(methods.contains("Defl"), methods)
            XCTAssertTrue(methods.split(separator: "\n").contains { $0.contains("1048576") && $0.contains("Stored") }, methods)
            _ = try run("/usr/bin/ditto", ["-x", "-k", "通用.zip", "解包"], in: directory)
            let folder = directory.appendingPathComponent("解包")
            for (path, bytes) in entries {
                let url = folder.appendingPathComponent(path)
                if path.hasSuffix("/") {
                    XCTAssertEqual(try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory, true)
                } else {
                    XCTAssertEqual(try Data(contentsOf: url), bytes, path)
                }
            }
            XCTAssertEqual(try fm.contentsOfDirectory(atPath: folder.appendingPathComponent("中文/空目录").path), [])
        }
    }

    func testZipRejectsUnsafePathsAndDirectoryPayloads() throws {
        var zip = ZipWriter()
        for path in ["", "/", "/绝对路径", "a/../b", "a//b", "./a", "a\\b", "a\0b"] {
            XCTAssertThrowsError(try zip.append(path: path, data: Data()), path)
        }
        XCTAssertThrowsError(try zip.append(path: "目录/", data: Data([1])))
        try zip.append(path: String(repeating: "a", count: 65535), data: Data())
        XCTAssertThrowsError(try zip.append(path: String(repeating: "中", count: 21846), data: Data()))
    }

    func testBundleEntriesAndRawBytesAndAtomicReplacement() throws {
        try withFixture { directory in
            let capture = directory.appendingPathComponent("抓取")
            try fm.createDirectory(at: capture, withIntermediateDirectories: true)
            let original = Data("{ \"format\": \"labs-figma-capture/1\", \"title\": \"验收样例\", \"views\": {\"pc\":{},\"mobile\":{}} }\n".utf8)
            try original.write(to: capture.appendingPathComponent("figma-import.json"))
            let png = try XCTUnwrap(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jR/8AAAAASUVORK5CYII="))
            try png.write(to: capture.appendingPathComponent("pc.png"))
            try png.write(to: capture.appendingPathComponent("pc-thumb.png"))
            let destination = directory.appendingPathComponent("图层.zip")
            try Data("旧文件".utf8).write(to: destination)
            let writer: any FigmaBundleWriting = FigmaBundleWriter()
            try writer.writeBundle(captureFolder: capture, to: destination)
            let files = ["figma-import.json", "figma-importer/", "figma-importer/manifest.json", "figma-importer/code.js", "figma-importer/ui.html", "导入说明.txt", "pc.png"]
            func inspect() throws -> [String] {
                // macOS 的 Info-ZIP 能校验 CRC，但列条目时会改写部分 UTF-8 字节；用 libarchive 核对路径。
                try run("/usr/bin/tar", ["-tf", "图层.zip"], in: directory).split(separator: "\n").map(String.init)
            }
            XCTAssertEqual(try inspect(), files)
            try png.write(to: capture.appendingPathComponent("mobile.png"))
            try writer.writeBundle(captureFolder: capture, to: destination)
            let listing = try inspect()
            XCTAssertEqual(listing, files + ["mobile.png"])
            print("CP4 图层包清单：\n" + listing.joined(separator: "\n"))
            _ = try run("/usr/bin/unzip", ["-t", "图层.zip"], in: directory)
            _ = try run("/usr/bin/ditto", ["-x", "-k", "图层.zip", "解包"], in: directory)
            let unpacked = directory.appendingPathComponent("解包")
            XCTAssertEqual(try Data(contentsOf: unpacked.appendingPathComponent("figma-import.json")), original)
            for file in ["pc.png", "mobile.png"] {
                XCTAssertEqual(try Data(contentsOf: unpacked.appendingPathComponent(file)), png)
            }
            let web = try String(contentsOf: repo.appendingPathComponent("packages/capture/figma-bundle.mjs"), encoding: .utf8)
            let webInstructions = try XCTUnwrap(web.split(separator: "`", omittingEmptySubsequences: false).dropFirst().first)
            XCTAssertEqual(try Data(contentsOf: unpacked.appendingPathComponent("导入说明.txt")), Data(webInstructions.utf8))
            for file in FigmaBundleWriter.pluginFiles {
                XCTAssertEqual(try Data(contentsOf: unpacked.appendingPathComponent("figma-importer/" + file)),
                               try Data(contentsOf: repo.appendingPathComponent("figma-plugin/" + file)), file)
            }
            XCTAssertFalse(try fm.contentsOfDirectory(atPath: directory.path).contains { $0.hasPrefix(".figma-") })
        }
    }

    func testInvalidCapturesDoNotReplaceDestination() throws {
        try withFixture { directory in
            let layers = directory.appendingPathComponent("figma-import.json")
            let destination = directory.appendingPathComponent("existing.zip")
            let old = Data("原有图层包".utf8)
            try old.write(to: destination)
            let expected = CaptureError.io("抓取记录缺少可导入的图层文件，请重新抓取。")
            for invalid in [nil, "{\"format\":\"labs-figma-capture/2\"}", "{}", "不是 JSON"] as [String?] {
                if let invalid { try Data(invalid.utf8).write(to: layers) }
                XCTAssertThrowsError(try FigmaBundleWriter().writeBundle(captureFolder: directory, to: destination)) {
                    XCTAssertEqual($0 as? CaptureError, expected)
                }
                XCTAssertEqual(try Data(contentsOf: destination), old)
            }
        }
    }

    func testRenameFailureCleansTemporaryFile() throws {
        try withFixture { directory in
            let destination = directory.appendingPathComponent("作为目录的同名文件.zip")
            try fm.createDirectory(at: destination, withIntermediateDirectories: true)
            try Data("{\"format\":\"labs-figma-capture/1\"}".utf8).write(to: directory.appendingPathComponent("figma-import.json"))
            XCTAssertThrowsError(try FigmaBundleWriter().writeBundle(captureFolder: directory, to: destination))
            XCTAssertEqual(try destination.resourceValues(forKeys: [.isDirectoryKey]).isDirectory, true)
            XCTAssertFalse(try fm.contentsOfDirectory(atPath: directory.path).contains { $0.hasPrefix(".figma-") })
        }
    }

    func testPluginCopiesAreIdentical() throws {
        let bundled = try FigmaBundleWriter.pluginDirectory()
        for name in ["manifest.json", "code.js", "ui.html"] {
            let source = try Data(contentsOf: repo.appendingPathComponent("figma-plugin/" + name))
            XCTAssertEqual(try Data(contentsOf: bundled.appendingPathComponent(name)), source, name)
            let resource = "apps/macos/Sources/LabsWebCapture/Resources/figma-importer/" + name
            XCTAssertEqual(try Data(contentsOf: repo.appendingPathComponent(resource)), source, name)
        }
        XCTAssertEqual(try Data(contentsOf: repo.appendingPathComponent("figma-plugin/code.js")),
                       try Data(contentsOf: repo.appendingPathComponent("apps/renderer/public/figma-importer/code.js")))
    }
}
