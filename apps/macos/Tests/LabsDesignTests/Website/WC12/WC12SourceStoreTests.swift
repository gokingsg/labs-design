import Foundation
import LabsWebsiteCore
import XCTest
@testable import LabsDesign

final class WC12SourceStoreTests: XCTestCase {
    private let store = FileWebsiteSourceStore()
    private let fm = FileManager.default

    func testSaveListOrderAndSkipBadDirectories() throws {
        let project = try wc12TestProject()
        defer { try? fm.removeItem(at: project.root) }
        XCTAssertEqual(try store.list(project), [])
        let older = wc12Record(id: "src_00000001", time: 1)
        let newer = wc12Record(id: "src_00000002", time: 1.5)
        let extraction = wc12Extraction()
        let first = try store.save(extraction, record: older, screenshot: Data([1]), thumbnail: Data([2]), project)
        let second = try store.save(extraction, record: newer, screenshot: nil, thumbnail: nil, project)
        XCTAssertEqual(first.folder, project.root.appendingPathComponent(".labs/website-sources/\(older.id)", isDirectory: true))
        XCTAssertEqual(try Data(contentsOf: first.screenshot), Data([1]))
        XCTAssertEqual(try Data(contentsOf: first.thumbnail), Data([2]))
        XCTAssertFalse(fm.fileExists(atPath: second.screenshot.path))
        XCTAssertEqual(try Data(contentsOf: first.fileURL("images/1234567890abcdef.png")), Data([3]))
        let metadata = try String(contentsOf: first.fileURL("source.json"), encoding: .utf8)
        XCTAssertTrue(metadata.hasPrefix("{\n  \"kit\""))
        XCTAssertTrue(metadata.contains("1970-01-01T00:00:01Z"))

        let root = first.folder.deletingLastPathComponent()
        let bad = root.appendingPathComponent("src_00000003")
        let incomplete = root.appendingPathComponent("src_00000004")
        let temporary = root.appendingPathComponent(".tmp-src_00000005")
        for folder in [bad, incomplete, temporary] { try fm.createDirectory(at: folder, withIntermediateDirectories: false) }
        try Data("{".utf8).write(to: bad.appendingPathComponent("source.json"))
        let incompleteJSON = metadata.replacingOccurrences(of: older.id, with: incomplete.lastPathComponent)
        try Data(incompleteJSON.utf8).write(to: incomplete.appendingPathComponent("source.json"))
        let newerJSON = metadata.replacingOccurrences(of: "\"schemaVersion\" : 1", with: "\"schemaVersion\" : 2")
        XCTAssertNotEqual(newerJSON, metadata)
        try Data(newerJSON.utf8).write(to: first.fileURL("source.json"))
        let listed = try store.list(project)
        XCTAssertEqual(listed.map(\.record), [newer, older])
        XCTAssertEqual(listed.last?.kit.schemaVersion, 2)
        XCTAssertThrowsError(try store.delete(older.id, project)) { XCTAssertTrue($0 is WebsiteError) }
        XCTAssertFalse(fm.fileExists(atPath: project.root.appendingPathComponent("抓取").path))
    }

    func testDeleteMovesSourceToSystemTrashAndReadOnlyRejectsWrites() throws {
        var project = try wc12TestProject()
        defer { try? fm.removeItem(at: project.root) }
        let record = wc12Record(id: "src_" + String(UUID().uuidString.lowercased().prefix(8)), time: 1)
        let source = try store.save(wc12Extraction(), record: record, screenshot: nil, thumbnail: nil, project)
        project.writable = false
        XCTAssertEqual(try store.list(project).map(\.record.id), [record.id])
        XCTAssertThrowsError(try store.delete(record.id, project)) { XCTAssertTrue($0 is WebsiteError) }
        XCTAssertThrowsError(try store.save(wc12Extraction(), record: record, screenshot: nil, thumbnail: nil, project)) {
            XCTAssertTrue($0 is WebsiteError)
        }
        project.writable = true
        let trash = try fm.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: project.root, create: false)
            .appendingPathComponent(record.id)
        defer { try? fm.removeItem(at: trash) }
        try store.delete(record.id, project)
        XCTAssertTrue(fm.fileExists(atPath: trash.appendingPathComponent("source.json").path))
        XCTAssertFalse(fm.fileExists(atPath: source.folder.path))
        XCTAssertEqual(try store.list(project), [])
    }

    func testFailedWriteCleansTemporaryDirectoryAndRejectsEscapingFiles() throws {
        let project = try wc12TestProject()
        defer { try? fm.removeItem(at: project.root) }
        var bad = wc12Extraction()
        bad.kit.images[0].file = "images/../../outside.png"
        bad.files = [bad.kit.images[0].file: Data([3])]
        let record = wc12Record(id: "src_00000001", time: 1)
        XCTAssertThrowsError(try store.save(bad, record: record, screenshot: nil, thumbnail: nil, project))
        let root = project.root.appendingPathComponent(".labs/website-sources")
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.path), [])
        var unencodable = wc12Extraction()
        unencodable.kit.images[0].width = .nan
        XCTAssertThrowsError(try store.save(unencodable, record: record, screenshot: Data([1]), thumbnail: nil, project))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.path), [], "写完素材后编码失败也要清理临时目录")
        XCTAssertThrowsError(try store.delete("../project", project))
        let original = try store.save(wc12Extraction(), record: record, screenshot: nil, thumbnail: nil, project)
        XCTAssertThrowsError(try store.save(wc12Extraction(), record: record, screenshot: nil, thumbnail: nil, project))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: root.path), [record.id])
        XCTAssertEqual(try store.list(project), [original])
        try fm.createSymbolicLink(at: original.thumbnail, withDestinationURL: original.fileURL("source.json"))
        XCTAssertEqual(try store.list(project), [])
    }
}

func wc12TestProject() throws -> WebsiteProject {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("labs-wc12-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    return WebsiteProject(id: "wc12", name: "来源测试", root: root, style: nil, writable: true)
}

private func wc12Record(id: String, time: TimeInterval) -> WebsiteSourceRecord {
    .init(id: id, url: "https://example.com", finalURL: "https://example.com", title: "来源", capturedAt: Date(timeIntervalSince1970: time),
          status: .complete, counts: .init(images: 1))
}

private func wc12Extraction() -> WebsiteSourceExtraction {
    let path = "images/1234567890abcdef.png"
    let image = SourceImage(id: "img_1", file: path, mime: "image/png", width: 150, height: 200, bytes: 1)
    return .init(title: "来源", kit: .init(images: [image]), files: [path: Data([3])])
}
