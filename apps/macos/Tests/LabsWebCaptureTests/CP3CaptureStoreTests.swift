import Foundation
import XCTest
@testable import LabsWebCapture

final class CP3CaptureStoreTests: XCTestCase {
    private let fm = FileManager.default
    private let date = Date(timeIntervalSince1970: 1_767_225_600) // 世界协调时 2026 年 1 月 1 日零点。

    func testProjectRoundTrip() throws {
        try inScratch { root in
            let location = try project(root)
            let store = FileCaptureStore()
            let output = fixture()
            let record = try store.save(output, in: location)
            XCTAssertEqual(try store.list(location), [record])
            XCTAssertEqual(try index(at: root.appendingPathComponent(".labs/captures.json")), [record])
            let folder = try store.folderURL(for: record, in: location)
            XCTAssertTrue(folder.isFileURL)
            XCTAssertEqual(folder.deletingLastPathComponent().resolvingSymlinksInPath().path,
                           root.appendingPathComponent("抓取").resolvingSymlinksInPath().path)
            try assertContents(folder, match: output)
            XCTAssertEqual(try store.manifest(for: record, in: location), output.manifest)

            try store.trash(record, in: location)
            XCTAssertEqual(try store.list(location), [])
            XCTAssertEqual(try index(at: root.appendingPathComponent(".labs/captures.json")), [])
            XCTAssertFalse(fm.fileExists(atPath: folder.path))
            let trashed = try fm.contentsOfDirectory(at: root.appendingPathComponent(".labs/trash/captures"), includingPropertiesForKeys: nil)
            XCTAssertEqual(trashed.count, 1)
            let target = try XCTUnwrap(trashed.first)
            XCTAssertTrue(target.lastPathComponent.hasPrefix(record.folder + "-"))
            try assertContents(target, match: output)
        }
    }

    func testUnassignedRoundTripWithIsolatedTrash() throws {
        try inScratch { root in
            let trash = root.appendingPathComponent("废纸篓测试目录", isDirectory: true)
            try fm.createDirectory(at: trash, withIntermediateDirectories: false)
            let store = FileCaptureStore(trashItem: { source in
                let target = trash.appendingPathComponent(source.lastPathComponent)
                try FileManager.default.moveItem(at: source, to: target)
                return target
            })
            let dataRoot = root.appendingPathComponent("应用/数据")
            let location = CaptureLocation.unassigned(root: dataRoot)
            let output = fixture(partial: true)
            let record = try store.save(output, in: location)
            XCTAssertEqual(record.views, [.pc])
            XCTAssertEqual(record.status, .partial)
            XCTAssertEqual(try store.list(location), [record])
            let folder = try store.folderURL(for: record, in: location)
            XCTAssertEqual(folder.deletingLastPathComponent().resolvingSymlinksInPath().path,
                           dataRoot.appendingPathComponent("captures").resolvingSymlinksInPath().path)
            try assertContents(folder, match: output)
            XCTAssertEqual(try store.manifest(for: record, in: location), output.manifest)
            try store.trash(record, in: location)
            try assertContents(trash.appendingPathComponent(record.folder), match: output)
            XCTAssertFalse(fm.fileExists(atPath: folder.path))
            XCTAssertEqual(try store.list(location), [])
            XCTAssertEqual(try index(at: dataRoot.appendingPathComponent("captures/index.json")), [])
        }
    }

    func testFolderNamesUseFinalHostAndLocalTime() throws {
        try inScratch { root in
            let location = CaptureLocation.unassigned(root: root)
            let west = FileCaptureStore(timeZone: try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles")))
            let east = FileCaptureStore(timeZone: try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai")))
            let result = fixture(finalURL: "https://www.例子.Example.COM/some/path")
            for suffix in ["", "-2", "-3"] {
                XCTAssertEqual(try west.save(result, in: location).folder, "20251231-160000---.example.com\(suffix)")
            }
            XCTAssertEqual(try east.save(result, in: location).folder, "20260101-080000---.example.com")
            XCTAssertEqual(try east.save(fixture(finalURL: "https://www.bad_host.example"), in: location).folder,
                           "20260101-080000-bad-host.example")
            let local = FileCaptureStore()
            let explicit = FileCaptureStore(timeZone: .current)
            let localResult = fixture(finalURL: "https://www.local-clock.example", capturedAt: date.addingTimeInterval(0.9))
            let localRecord = try local.save(localResult, in: location)
            XCTAssertEqual(localRecord.capturedAt, date)
            XCTAssertEqual(try local.list(location).first, localRecord)
            XCTAssertEqual(try explicit.save(localResult, in: location).folder, localRecord.folder + "-2")
        }
    }

    func testScreenshotWriteFailureDoesNotChangeIndexOrLeaveStagingDirectory() throws {
        try inScratch { root in
            let location = CaptureLocation.unassigned(root: root)
            let store = FileCaptureStore()
            let failing = FileCaptureStore(write: { bytes, url in
                if url.lastPathComponent == CaptureViewport.mobile.screenshotName {
                    // 先产生不完整文件，再模拟写盘失败。
                    try bytes.prefix(1).write(to: url)
                    throw CaptureError.io("测试用截图写入故障。")
                }
                try bytes.write(to: url, options: .atomic)
            })
            let first = try store.save(fixture(), in: location)
            let indexFile = root.appendingPathComponent("captures/index.json")
            let before = try Data(contentsOf: indexFile)
            let captures = indexFile.deletingLastPathComponent()
            let beforeNames = try Set(fm.contentsOfDirectory(atPath: captures.path))
            XCTAssertThrowsError(try failing.save(fixture(), in: location)) {
                XCTAssertEqual($0 as? CaptureError, .io("测试用截图写入故障。"))
            }
            XCTAssertEqual(try Data(contentsOf: indexFile), before)
            XCTAssertEqual(try Set(fm.contentsOfDirectory(atPath: captures.path)), beforeNames)
            XCTAssertEqual(try store.list(location), [first])
        }
    }

    func testIndexFailureRollsBackSaveAndProjectTrash() throws {
        try inScratch { root in
            let location = try project(root)
            let store = FileCaptureStore()
            let failing = FileCaptureStore(write: { bytes, url in
                if url.lastPathComponent == "captures.json" { throw CaptureError.io("测试用索引写入故障。") }
                try bytes.write(to: url, options: .atomic)
            })
            let first = try store.save(fixture(), in: location)
            let indexFile = root.appendingPathComponent(".labs/captures.json")
            let before = try Data(contentsOf: indexFile)
            XCTAssertThrowsError(try failing.save(fixture(), in: location))
            XCTAssertThrowsError(try failing.trash(first, in: location))
            XCTAssertEqual(try Data(contentsOf: indexFile), before)
            XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.appendingPathComponent("抓取").path), [first.folder])
            XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.appendingPathComponent(".labs/trash/captures").path), [])
        }
    }

    func testMissingAndCorruptIndexRebuildAndPrune() throws {
        try inScratch { root in
            let location = CaptureLocation.unassigned(root: root)
            let store = FileCaptureStore()
            let newer = try store.save(fixture(capturedAt: date.addingTimeInterval(10)), in: location)
            let older = try store.save(fixture(), in: location)
            let captureRoot = root.appendingPathComponent("captures")
            let indexFile = captureRoot.appendingPathComponent("index.json")
            let staging = captureRoot.appendingPathComponent(".capture-残留")
            try fm.copyItem(at: store.folderURL(for: newer, in: location), to: staging)
            let invalid = captureRoot.appendingPathComponent("坏清单", isDirectory: true)
            try fm.createDirectory(at: invalid, withIntermediateDirectories: false)
            try Data("{}".utf8).write(to: invalid.appendingPathComponent("capture.json"))
            XCTAssertEqual(try index(at: indexFile), [newer, older])
            try fm.removeItem(at: indexFile)
            XCTAssertEqual(try store.list(location), [newer, older])
            XCTAssertEqual(try index(at: indexFile), [newer, older])

            let corrupted = Data([0xff, 0x00])
            try corrupted.write(to: indexFile)
            XCTAssertEqual(try store.list(location), [newer, older])
            let backup = captureRoot.appendingPathComponent("index.json.bak")
            XCTAssertEqual(try Data(contentsOf: backup), corrupted)
            // 第二次损坏保留先前的备份；JSON 可读但路径越界也需要重建。
            var escaped = older
            escaped.folder = "../不应读取"
            let unsafe = try CaptureDisk.encode([escaped])
            try unsafe.write(to: indexFile)
            XCTAssertEqual(try store.list(location), [newer, older])
            XCTAssertEqual(try Data(contentsOf: backup), corrupted)
            XCTAssertEqual(try Data(contentsOf: captureRoot.appendingPathComponent("index.json.bak-2")), unsafe)

            try fm.removeItem(at: store.folderURL(for: older, in: location))
            XCTAssertEqual(try store.list(location), [newer])
            XCTAssertEqual(try index(at: indexFile), [newer])
        }
    }

    func testTraversalAndSymlinkPathsAreRejected() throws {
        try inScratch { root in
            let location = CaptureLocation.unassigned(root: root)
            let store = FileCaptureStore()
            let record = try store.save(fixture(), in: location)
            let folder = try store.folderURL(for: record, in: location)
            let captureRoot = folder.deletingLastPathComponent()
            let outside = root.appendingPathComponent("外部抓取")
            try fm.copyItem(at: folder, to: outside)
            let alias = captureRoot.appendingPathComponent("链接")
            try fm.createSymbolicLink(at: alias, withDestinationURL: outside)
            let dangling = captureRoot.appendingPathComponent("悬空链接")
            try fm.createSymbolicLink(at: dangling, withDestinationURL: root.appendingPathComponent("不存在"))
            for name in ["..", "../外部抓取", outside.path, "抓取/../外部抓取", alias.lastPathComponent, dangling.lastPathComponent] {
                var invalid = record
                invalid.folder = name
                XCTAssertThrowsError(try store.folderURL(for: invalid, in: location))
                XCTAssertThrowsError(try store.manifest(for: invalid, in: location))
                XCTAssertThrowsError(try store.trash(invalid, in: location))
            }
            let manifest = folder.appendingPathComponent("capture.json")
            try fm.removeItem(at: manifest)
            try fm.createSymbolicLink(at: manifest, withDestinationURL: outside.appendingPathComponent("capture.json"))
            XCTAssertThrowsError(try store.manifest(for: record, in: location))
            let indexFile = captureRoot.appendingPathComponent("index.json")
            let target = root.appendingPathComponent("外部索引")
            try fm.moveItem(at: indexFile, to: target)
            let original = try Data(contentsOf: target)
            try fm.createSymbolicLink(at: indexFile, withDestinationURL: target)
            XCTAssertThrowsError(try store.list(location))
            XCTAssertThrowsError(try store.save(fixture(), in: location))
            XCTAssertEqual(try Data(contentsOf: target), original)
            let moved = root.appendingPathComponent("移走的抓取根")
            try fm.moveItem(at: captureRoot, to: moved)
            try fm.createSymbolicLink(at: captureRoot, withDestinationURL: moved)
            XCTAssertThrowsError(try store.folderURL(for: record, in: location))
            XCTAssertThrowsError(try store.save(fixture(), in: location))
            XCTAssertTrue(fm.fileExists(atPath: outside.path))
        }
    }

    func testLockAndProjectTrashDoNotFollowLinks() throws {
        try inScratch { root in
            let location = try project(root)
            let store = FileCaptureStore()
            let record = try store.save(fixture(), in: location)
            let meta = root.appendingPathComponent(".labs")
            let lock = meta.appendingPathComponent(".captures.lock")
            let external = root.appendingPathComponent("外部目录")
            try fm.createDirectory(at: external, withIntermediateDirectories: false)
            let dangling = external.appendingPathComponent("不应创建")
            try fm.removeItem(at: lock)
            try fm.createSymbolicLink(at: lock, withDestinationURL: dangling)
            XCTAssertThrowsError(try store.list(location))
            XCTAssertThrowsError(try store.save(fixture(), in: location))
            XCTAssertFalse(fm.fileExists(atPath: dangling.path))
            try fm.removeItem(at: lock)
            try fm.createSymbolicLink(at: meta.appendingPathComponent("trash"), withDestinationURL: external)
            XCTAssertThrowsError(try store.trash(record, in: location))
            XCTAssertEqual(try store.list(location), [record])
            XCTAssertEqual(try fm.contentsOfDirectory(atPath: external.path), [])
        }
    }

    func testReadOnlyProjectCanReadButNeverWrites() throws {
        try inScratch { root in
            let location = try project(root)
            let store = FileCaptureStore()
            let output = fixture()
            let record = try store.save(output, in: location)
            let version = root.appendingPathComponent(".labs/project.json")
            try Data(#"{"formatVersion":2,"unknown":true}"#.utf8).write(to: version)
            let indexFile = root.appendingPathComponent(".labs/captures.json")
            let lockFile = root.appendingPathComponent(".labs/.captures.lock")
            try fm.removeItem(at: lockFile)
            let broken = Data("坏索引".utf8)
            try broken.write(to: indexFile)
            XCTAssertEqual(try store.list(location), [record])
            XCTAssertEqual(try store.manifest(for: record, in: location), output.manifest)
            for change in [{ _ = try store.save(output, in: location) }, { try store.trash(record, in: location) }] {
                XCTAssertThrowsError(try change()) {
                    XCTAssertEqual($0 as? CaptureError, .io("项目文件夹为只读，无法保存抓取。"))
                }
            }
            XCTAssertEqual(try Data(contentsOf: indexFile), broken)
            XCTAssertFalse(fm.fileExists(atPath: indexFile.path + ".bak"))
            XCTAssertFalse(fm.fileExists(atPath: lockFile.path))
        }
    }

    func testInvalidProjectRejectedWithoutCreatingDirectories() throws {
        try inScratch { root in
            let missing = root.appendingPathComponent("不存在的项目")
            let store = FileCaptureStore()
            for folder in [missing, root] {
                let location = CaptureLocation.project(root: folder)
                XCTAssertThrowsError(try store.save(fixture(), in: location)) {
                    XCTAssertEqual($0 as? CaptureError, .io("不是有效的项目文件夹。"))
                }
                XCTAssertThrowsError(try store.list(location)) {
                    XCTAssertEqual($0 as? CaptureError, .io("不是有效的项目文件夹。"))
                }
            }
            XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.path), [])
        }
    }

    func testTwoInstancesConcurrentlySaveTwentyEach() throws {
        try inScratch { root in
            let location = CaptureLocation.unassigned(root: root)
            let stores = [FileCaptureStore(), FileCaptureStore()]
            let output = fixture()
            DispatchQueue.concurrentPerform(iterations: stores.count) { worker in
                for attempt in 0..<20 {
                    var item = output
                    item.manifest.id = "\(worker)-\(attempt)"
                    do { _ = try stores[worker].save(item, in: location) }
                    catch { XCTFail("并发保存失败：\(error)") }
                }
            }
            let onDisk = try index(at: root.appendingPathComponent("captures/index.json"))
            XCTAssertEqual(onDisk.count, 40)
            XCTAssertEqual(Set(onDisk.map(\.id)).count, 40)
            XCTAssertEqual(Set(onDisk.map(\.folder)).count, 40)
            XCTAssertEqual(try stores[1].list(location), onDisk)
            let names = try fm.contentsOfDirectory(atPath: root.appendingPathComponent("captures").path)
            XCTAssertEqual(Set(names), Set(onDisk.map(\.folder) + [".captures.lock", "index.json"]))
        }
    }

    private func inScratch(_ body: (URL) throws -> Void) throws {
        let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let scratch = package.appendingPathComponent(".build/cp7-tmp/cp3-\(UUID().uuidString)", isDirectory: true)
        let real = scratch.appendingPathComponent("真实路径", isDirectory: true)
        let alias = scratch.appendingPathComponent("临时目录链接", isDirectory: true)
        try fm.createDirectory(at: real, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: scratch) }
        try fm.createSymbolicLink(at: alias, withDestinationURL: real)
        let root = alias.appendingPathComponent("数据", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        try body(root)
    }

    private func project(_ root: URL) throws -> CaptureLocation {
        let meta = root.appendingPathComponent(".labs")
        try fm.createDirectory(at: meta, withIntermediateDirectories: false)
        try Data(#"{"formatVersion":1,"id":"测试项目"}"#.utf8).write(to: meta.appendingPathComponent("project.json"))
        return .project(root: root)
    }

    private func fixture(finalURL: String = "https://www.example.com/", capturedAt: Date? = nil, partial: Bool = false) -> CaptureOutput {
        let viewports = partial ? [CaptureViewport.pc] : CaptureViewport.allCases
        let views = Dictionary(uniqueKeysWithValues: viewports.map { view in
            (view.rawValue, CaptureViewSummary(width: view.size.width, height: 1200, screenshot: view.screenshotName,
                                               thumbnail: view.thumbnailName, stats: ["nodes": 3], fonts: [], assetCount: 0, warnings: []))
        })
        let manifest = CaptureManifest(id: UUID().uuidString, url: "https://entry.example.com", finalURL: finalURL, title: "测试网页",
                                       headings: ["标题"], capturedAt: capturedAt ?? date, mode: .interactive,
                                       scripts: true, status: partial ? .partial : .ok, views: views, warnings: [],
                                       failures: partial ? ["移动端：测试宽度失败"] : [], notes: "本地存储测试数据", engine: "测试")
        // 只测试保存字节，不把测试数据冒充引擎生成的 PNG。
        let figma = Data(" {\"format\":\"labs-figma-capture/1\", \"views\":{}}\n".utf8)
        return CaptureOutput(manifest: manifest, figmaImport: figma,
                             screenshots: Dictionary(uniqueKeysWithValues: viewports.map { ($0, Data($0.screenshotName.utf8)) }),
                             thumbnails: Dictionary(uniqueKeysWithValues: viewports.map { ($0, Data($0.thumbnailName.utf8)) }))
    }

    private func index(at url: URL) throws -> [CaptureRecord] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([CaptureRecord].self, from: Data(contentsOf: url))
    }

    private func assertContents(_ folder: URL, match output: CaptureOutput, file: StaticString = #filePath, line: UInt = #line) throws {
        var expected = ["figma-import.json": output.figmaImport]
        for (view, bytes) in output.screenshots { expected[view.screenshotName] = bytes }
        for (view, bytes) in output.thumbnails { expected[view.thumbnailName] = bytes }
        XCTAssertEqual(try Set(fm.contentsOfDirectory(atPath: folder.path)), Set(expected.keys).union(["capture.json"]), file: file, line: line)
        for (name, bytes) in expected {
            XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(name)), bytes, name, file: file, line: line)
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("capture.json")), try encoder.encode(output.manifest), file: file, line: line)
    }
}
