import Foundation
import XCTest
import LabsGraphCore
@testable import LabsProjectStore

final class ProjectFolderTests: A1TestCase {
    func testNamesAndMIME() throws {
        let directory = try sandbox()
        XCTAssertEqual(SafeName.sanitize(" . . 海/报:甲\\乙\t \n"), "海报甲乙")
        XCTAssertEqual(SafeName.sanitize("... /:"), "未命名")
        let longName = String(repeating: "海", count: 100)
        XCTAssertEqual(SafeName.sanitize(longName).count, 80)
        try data("占位").write(to: url(directory, "海报.png"))
        try fm.createDirectory(at: url(directory, "海报 2.png"), withIntermediateDirectories: false)
        XCTAssertEqual(try SafeName.unique("海/报", ext: "png", in: directory), "海报 3.png")
        fails(.outsideRoot, try SafeName.unique("海报", ext: "../png", in: directory))
        for (ext, mime, kind) in [("png", "image/png", AssetKind.image), ("jpg", "image/jpeg", .image),
                                  ("webp", "image/webp", .image), ("gif", "image/gif", .image), ("html", "text/html", .design),
                                  ("zip", "application/zip", .file), ("json", "application/json", .file), ("pdf", "application/pdf", .file)] {
            let media = try SafeName.mediaType(forMIME: mime)
            XCTAssertEqual(media.fileExtension, ext)
            XCTAssertEqual(media.kind, kind)
            XCTAssertEqual(try SafeName.mediaType(forExtension: ext), media)
        }
        fails(.unsupportedType, try SafeName.mediaType(forMIME: "image/tiff"))
    }

    func testCreateAndReopen() throws {
        let temp = try sandbox()
        try data("").write(to: url(temp, ".DS_Store"))
        let a = try ProjectFolder.create(at: temp, name: "活动", id: "原编号", now: now)
        for folder in ["工作流", "产出", "素材/参考", "素材/选用", "素材/引用", "导出", ".labs"] {
            XCTAssertEqual(try StoreIO.type(url(temp, folder)), .typeDirectory)
        }
        XCTAssertEqual(try StoreIO.decode([AssetRecord].self, at: url(temp, ProjectLayout.assetsFile)), [])
        XCTAssertEqual(try StoreIO.decode([JSONValue].self, at: url(temp, ProjectLayout.runsFile)), [])
        let manifestFile = url(temp, ProjectLayout.projectFile)
        XCTAssertEqual(try StoreIO.decode(ProjectManifest.self, at: manifestFile), a.manifest)
        XCTAssertTrue(String(decoding: try Data(contentsOf: manifestFile), as: UTF8.self).contains("\"createdAt\""))
        fails(.notEmpty, try ProjectFolder.create(at: temp, name: "重复"))
        let nested = url(temp, "另一个/新项目")
        let b = try ProjectFolder.create(at: nested, name: "新项目", now: now)
        XCTAssertEqual(b.manifest.id, b.manifest.id.lowercased())
        try fm.removeItem(at: url(nested, "素材/参考"))
        try b.updateManifest(now: now.addingTimeInterval(10)) { $0.brief = "今夜发布" }
        XCTAssertEqual(b.manifest.updatedAt, now.addingTimeInterval(10))
        XCTAssertEqual(try ProjectFolder.open(nested).manifest.brief, "今夜发布")
        XCTAssertEqual(try StoreIO.type(url(nested, "素材/参考")), .typeDirectory)
    }

    func testOpenInvalidAndReadOnly() throws {
        let temp = try sandbox()
        fails(.notAProject, try ProjectFolder.open(temp))
        let project = try ProjectFolder.create(at: temp, name: "新版")
        let file = url(temp, ProjectLayout.projectFile)
        try data("损坏").write(to: file)
        fails(.unreadable, try ProjectFolder.open(temp))
        var manifest = project.manifest
        manifest.formatVersion += 1
        try StoreIO.encode(manifest, to: file)
        try fm.removeItem(at: url(temp, "工作流"))
        let readOnly = try ProjectFolder.open(temp)
        XCTAssertTrue(readOnly.isReadOnly)
        XCTAssertEqual(try readOnly.workflows(), [])
        XCTAssertEqual(try readOnly.readRuns(), [])
        XCTAssertFalse(fm.fileExists(atPath: url(temp, "工作流").path))
        fails(.locked, try readOnly.updateManifest { $0.name = "改" })
        fails(.locked, try readOnly.writeWorkflow("工作流", data: Data()))
        fails(.locked, try readOnly.createWorkflow(suggestedName: "工作流", data: Data()))
        fails(.locked, try readOnly.renameWorkflow("工作流", to: "新名"))
        fails(.locked, try readOnly.duplicateWorkflow("工作流"))
        fails(.locked, try readOnly.trashWorkflow("工作流"))
        fails(.locked, try readOnly.makeOutputFolder(startedAt: now, title: "产出", mock: false))
        fails(.locked, try readOnly.writeOutput(Data(), suggestedName: "产出", mime: "text/html", in: temp))
        fails(.locked, try readOnly.writeRuns([]))
        fails(.locked, try readOnly.writeHistoryMeta(runID: "r", .null))
        fails(.locked, try readOnly.assets.add(draft("一")))
        fails(.locked, try readOnly.assets.rename(id: "a", to: "新名"))
        fails(.locked, try readOnly.assets.setTags(id: "a", []))
        fails(.locked, try readOnly.assets.trash(id: "a"))
        fails(.locked, try readOnly.assets.restore(id: "a"))
        fails(.locked, try readOnly.assets.purgeTrash(olderThan: now))
        fails(.locked, try readOnly.assets.relocate())
        try readOnly.acquireLock()
        try readOnly.refreshLock()
        readOnly.releaseLock()
        XCTAssertFalse(fm.fileExists(atPath: url(temp, ProjectLayout.lockFile).path))
        fails(.locked, try project.writeRuns([]))
    }

    func testWorkflowOperationsAndReferenceScan() throws {
        let temp = try sandbox()
        let project = try ProjectFolder.create(at: temp, name: "项目")
        let reference = AssetReference(destination: .project("p"), assetID: "ast_a")
        let plain = data("{\"引用\":\"\(reference.string)\"}")
        XCTAssertEqual(try project.createWorkflow(suggestedName: "主/视觉", data: plain), "主视觉")
        XCTAssertEqual(try project.createWorkflow(suggestedName: "主视觉", data: Data()), "主视觉 2")
        let renamed = try project.renameWorkflow("主视觉", to: "海报")
        XCTAssertEqual(renamed, "海报")
        XCTAssertEqual(try project.duplicateWorkflow(renamed), "海报 副本")
        XCTAssertEqual(try project.readWorkflow("海报 副本"), plain)
        try project.writeWorkflow("主视觉 2", data: JSONEncoder().encode(reference.string))
        XCTAssertEqual(try project.workflows().map(\.name), ["主视觉 2", "海报", "海报 副本"])
        XCTAssertEqual(try project.workflowsReferencing(reference), ["主视觉 2", "海报", "海报 副本"])
        try project.trashWorkflow(renamed, now: now)
        fails(.notFound, try project.readWorkflow(renamed))
        XCTAssertEqual(try Data(contentsOf: url(temp, ".labs/trash/workflows/海报.json")), plain)
        fails(.outsideRoot, try project.writeWorkflow("../越界", data: Data()))
    }

    func testOutputsRunsAndHistory() throws {
        let temp = try sandbox()
        let project = try ProjectFolder.create(at: temp, name: "项目")
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HHmm"
        let title = formatter.string(from: now) + " 主视觉（模拟）"
        let first = try project.makeOutputFolder(startedAt: now, title: "主/视觉", mock: true)
        XCTAssertEqual(first.lastPathComponent, title)
        XCTAssertEqual(try project.makeOutputFolder(startedAt: now, title: "主视觉", mock: true).lastPathComponent, title + " 2")
        let long = String(repeating: "长", count: 100)
        XCTAssertTrue(try project.makeOutputFolder(startedAt: now, title: long, mock: true).lastPathComponent.hasSuffix("（模拟）"))
        XCTAssertEqual(try project.writeOutput(data("<html>"), suggestedName: "封面", mime: "text/html", in: first).lastPathComponent, "封面.html")
        fails(.outsideRoot, try project.writeOutput(Data(), suggestedName: "封面", mime: "text/html", in: url(temp, "导出")))
        fails(.outsideRoot, try project.writeOutput(Data(), suggestedName: "封面", mime: "text/html", in: url(temp, "产出")))
        let other = try sandbox()
        let link = url(temp, "产出/越界")
        try fm.createSymbolicLink(at: link, withDestinationURL: other)
        fails(.outsideRoot, try project.writeOutput(Data(), suggestedName: "封面", mime: "text/html", in: link))
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: other.path).isEmpty)
        let runs = (0..<510).map { JSONValue.number(Double($0)) }
        try project.writeRuns(runs)
        XCTAssertEqual(try project.readRuns(), Array(runs.prefix(500)))
        try project.writeHistoryMeta(runID: "PC_1-ab", .bool(true))
        XCTAssertEqual(try StoreIO.decode(JSONValue.self, at: url(temp, ".labs/history/PC_1-ab/meta.json")), .bool(true))
        for bad in ["../other", "a/b", "甲", "", "a.", "a\n"] { fails(.outsideRoot, try project.writeHistoryMeta(runID: bad, .null)) }
    }

    func testProjectLockOwnershipAndExpiry() throws {
        let temp = try sandbox()
        let folder = try ProjectFolder.create(at: temp, name: "项目")
        let otherHandle = try ProjectFolder.open(temp)
        let file = url(temp, ProjectLayout.lockFile)
        let host = ProcessInfo.processInfo.hostName
        try folder.acquireLock(now: now)
        try otherHandle.acquireLock(now: now.addingTimeInterval(1))
        XCTAssertEqual(try StoreIO.decode(ProjectLease.self, at: file).startedAt, now)
        try folder.refreshLock(now: now.addingTimeInterval(60))
        XCTAssertEqual(try StoreIO.attributes(file)?[.modificationDate] as? Date, now.addingTimeInterval(60))
        otherHandle.releaseLock()
        XCTAssertFalse(fm.fileExists(atPath: file.path))
        func fake(pid: Int32, host: String, age: TimeInterval) throws {
            try StoreIO.encode(ProjectLease(pid: pid, host: host, startedAt: now), to: file)
            try fm.setAttributes([.modificationDate: now.addingTimeInterval(-age)], ofItemAtPath: file.path)
        }
        try fake(pid: getppid(), host: host, age: 900)
        XCTAssertThrowsError(try folder.acquireLock(now: now)) { error in
            XCTAssertEqual((error as? ProjectStoreError)?.code, .locked)
            XCTAssertTrue(error.localizedDescription.contains(host))
            XCTAssertTrue(error.localizedDescription.contains("开始时间"))
        }
        fails(.locked, try folder.refreshLock(now: now))
        fails(.locked, try folder.writeRuns([]))
        fails(.locked, try folder.assets.add(draft("测试")))
        folder.releaseLock()
        XCTAssertTrue(fm.fileExists(atPath: file.path))
        try fake(pid: .max, host: host, age: 0)
        try folder.acquireLock(now: now)
        XCTAssertTrue(try StoreIO.decode(ProjectLease.self, at: file).isOurs)
        try fake(pid: .max, host: "另一主机", age: 119)
        fails(.locked, try folder.acquireLock(now: now))
        try fake(pid: .max, host: "另一主机", age: 121)
        try folder.acquireLock(now: now)
        XCTAssertTrue(try StoreIO.decode(ProjectLease.self, at: file).isOurs)
        folder.releaseLock()
    }
}
