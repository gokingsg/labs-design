import Foundation
import XCTest
@testable import LabsProjectStore

final class IndexAndSaverTests: A1TestCase {
    func testIndexMoveMissingRelocateAndRemove() throws {
        let temp = try sandbox()
        let file = url(temp, "数据/project-index.json")
        let index = try ProjectIndex(file: file)
        let a = try ProjectFolder.create(at: url(temp, "旧地址"), name: "项目甲", id: "a")
        let b = try ProjectFolder.create(at: url(temp, "项目乙"), name: "项目乙", id: "b")
        try index.add(a, now: now)
        try index.add(b, now: now.addingTimeInterval(10))
        XCTAssertEqual(try index.entries().map(\.id), ["b", "a"])
        try index.touch(id: "a", now: now.addingTimeInterval(20))
        XCTAssertEqual(try ProjectIndex(file: file).entries().map(\.id), ["a", "b"])
        guard case let .found(found) = try index.resolve(id: "a") else { return XCTFail("应找到原路径") }
        XCTAssertEqual(found.path, a.root.path)
        let moved = url(temp, "新地址")
        try fm.moveItem(at: a.root, to: moved)
        guard case let .moved(new) = try index.resolve(id: "a") else { return XCTFail("应通过书签找到新路径") }
        XCTAssertEqual(new.path, moved.path)
        XCTAssertEqual(try index.entries().first?.lastPath, moved.path)
        fails(.notAProject, try index.relocate(id: "a", to: b.root))
        try fm.removeItem(at: moved)
        XCTAssertEqual(try index.resolve(id: "a"), .missing)
        let replacement = try ProjectFolder.create(at: url(temp, "手工定位"), name: "新名字", id: "a")
        try index.relocate(id: "a", to: replacement.root)
        XCTAssertEqual(try index.entries().first?.name, "新名字")
        try index.remove(id: "a")
        XCTAssertTrue(fm.fileExists(atPath: replacement.root.path))
        XCTAssertEqual(try index.entries().map(\.id), ["b"])
        try b.updateManifest(now: now) { $0.name = "乙的新名字" }
        try index.add(b, now: now)
        XCTAssertEqual(try index.entries().map(\.name), ["乙的新名字"])
        XCTAssertFalse(try XCTUnwrap(index.entries().first).bookmark.isEmpty)
    }

    func testIndexFallsBackToPathAndRejectsReplacementWithWrongID() throws {
        let temp = try sandbox()
        let file = url(temp, "project-index.json")
        let project = try ProjectFolder.create(at: url(temp, "原位置"), name: "项目甲", id: "a")
        let index = try ProjectIndex(file: file)
        try index.add(project, now: now)
        var entries = try index.entries()
        entries[0].bookmark = data("损坏的书签")
        try StoreIO.encode(entries, to: file)
        guard case .found = try index.resolve(id: "a") else { return XCTFail("应按已知路径恢复") }
        XCTAssertNotEqual(try index.entries().first?.bookmark, entries[0].bookmark)
        try fm.removeItem(at: project.root)
        _ = try ProjectFolder.create(at: project.root, name: "占用旧地址的不同项目", id: "b")
        XCTAssertEqual(try index.resolve(id: "a"), .missing)
    }

    func testSaveAndImportReferences() async throws {
        let temp = try sandbox()
        let index = try ProjectIndex(file: url(temp, "project-index.json"))
        let a = try ProjectFolder.create(at: url(temp, "项目甲"), name: "项目甲", id: "a")
        let b = try ProjectFolder.create(at: url(temp, "项目乙"), name: "项目乙", id: "b")
        try index.add(a)
        try index.add(b)
        let library = url(temp, "公共素材库")
        let saver = LocalAssetSaver(index: index, libraryRoot: library)
        let fromA = try await saver.save(draft("甲的成果", origin: .canvasRun(projectID: "a", workflow: "画布", runID: "r", nodeID: "n"), mock: true), to: .project("a"))
        XCTAssertEqual(fromA.destination, .project("a"))
        XCTAssertTrue(fromA.record.path.hasPrefix("素材/选用/"))
        let fromLibrary = try await saver.save(draft("独立成果"), to: .library)
        XCTAssertEqual(fromLibrary.destination, .library)
        XCTAssertTrue(fm.fileExists(atPath: url(library, "素材/选用").path))
        let refA = AssetReference(destination: .project("a"), assetID: fromA.record.id)
        let copied = try saver.importReference(refA, into: "b")
        XCTAssertFalse(copied.alreadyExisted)
        XCTAssertTrue(copied.record.path.hasPrefix("素材/引用/"))
        XCTAssertEqual(copied.record.origin, .reference(projectID: "a", projectName: "项目甲", assetID: fromA.record.id))
        XCTAssertTrue(copied.record.mock)
        let originalURL = try saver.resolve(refA).url
        let copyURL = try saver.resolve(.init(destination: .project("b"), assetID: copied.record.id)).url
        XCTAssertNotEqual(originalURL.path, copyURL.path)
        XCTAssertEqual(try Data(contentsOf: originalURL), try Data(contentsOf: copyURL))
        XCTAssertTrue(try saver.importReference(refA, into: "b").alreadyExisted)
        let same = try saver.importReference(refA, into: "a")
        XCTAssertEqual(same.record.id, fromA.record.id)
        XCTAssertTrue(same.alreadyExisted)
        let copiedFromLibrary = try saver.importReference(.init(destination: .library, assetID: fromLibrary.record.id), into: "b")
        XCTAssertEqual(copiedFromLibrary.record.origin, .reference(projectID: nil, projectName: nil, assetID: fromLibrary.record.id))
        XCTAssertEqual(try saver.collection(for: .project("b")).records().count, 2)
        try fm.removeItem(at: a.root)
        do {
            _ = try await saver.save(draft("内容"), to: .project("a"))
            XCTFail("目标缺失时不应写入")
        } catch let error as ProjectStoreError {
            XCTAssertEqual(error.code, .missingFolder)
            XCTAssertTrue(error.message.contains("项目甲"))
        }
        XCTAssertEqual(try Data(contentsOf: copyURL), data("甲的成果"))
    }
}
