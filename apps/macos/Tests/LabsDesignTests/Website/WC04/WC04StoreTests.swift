import Foundation
import LabsProjectStore
import LabsWebsiteCore
import XCTest
@testable import LabsDesign

final class WC04StoreTests: XCTestCase {
    private let store = FileWebsiteStore()
    private let fm = FileManager.default
    private let epoch = Date(timeIntervalSince1970: 1_800_000_000)
    private let draftPath = ".labs/website.json"
    private let indexPath = ".labs/website-versions.json"

    private func project() throws -> WebsiteProject {
        let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let temp = package.appendingPathComponent(".build/wc04-tmp/\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: temp) }
        let folder = try ProjectFolder.create(at: temp.appendingPathComponent("项目"), name: "网站验收")
        return WebsiteProject(id: folder.manifest.id, name: folder.manifest.name, root: folder.root, style: nil, writable: true)
    }

    private func draft(_ name: String = "区块") -> WebsiteDraft {
        WebsiteDraft(style: "green", blocks: [WebsiteBlock(id: "blk_00000001", preset: "metrics", name: name,
            layout: BlockLayout(arrangement: .split, align: .center, surface: .muted),
            elements: [BlockElement(id: "el_00000002", kind: .items, text: "统计", display: .metrics,
                items: [ElementItem(id: "itm_00000003", title: "作品", meta: "48")])])],
            assetGroups: ["产品", "主视觉"], updatedAt: epoch)
    }

    private func record(_ slot: WebsiteRenderSlot, _ snapshot: WebsiteDraft) -> WebsiteVersionRecord {
        WebsiteVersionRecord(id: slot.finalURL.lastPathComponent, version: slot.version, runID: slot.runID,
                             createdAt: epoch, style: "green", blockCount: snapshot.blocks.count,
                             widths: WebsiteWidths.all, checks: [WebsiteCheck(kind: .content, width: 1440, passed: true, detail: "通过")],
                             folder: slot.folder, snapshot: snapshot)
    }

    private func decode<T: Decodable>(_ type: T.Type, _ url: URL) throws -> T {
        try WebsiteJSON.decoder().decode(type, from: Data(contentsOf: url))
    }

    func testDraftRoundTripBackupAndRecovery() throws {
        let project = try project()
        let file = project.root.appendingPathComponent(draftPath)
        let backup = project.root.appendingPathComponent(draftPath + ".bak")
        XCTAssertNil(try store.loadDraft(project))
        XCTAssertNil(store.summary(project))
        let original = draft(), edited = draft("已修改")
        try store.saveDraft(original, project)
        XCTAssertEqual(try store.loadDraft(project), original)
        XCTAssertEqual(store.summary(project), WebsiteSummary(blockCount: 1, latestVersion: nil))
        let bytes = try Data(contentsOf: file)
        try store.saveDraft(edited, project)
        XCTAssertEqual(try store.loadDraft(project), edited)
        XCTAssertEqual(try Data(contentsOf: backup), bytes)
        let damaged = Data("损坏".utf8)
        try damaged.write(to: file)
        XCTAssertEqual(try store.loadDraft(project), original)
        XCTAssertEqual(try store.loadDraft(project), original)
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        let archives = try fm.contentsOfDirectory(at: file.deletingLastPathComponent(), includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("website.json.corrupt-") }
        XCTAssertEqual(archives.count, 1)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(archives.first)), damaged)
        try damaged.write(to: file)
        try damaged.write(to: backup)
        XCTAssertThrowsError(try store.loadDraft(project)) { XCTAssertTrue($0 is WebsiteError) }
        XCTAssertNil(store.summary(project))
    }

    func testDraftWriteFailureKeepsPrimaryAndBackup() throws {
        let project = try project()
        let original = draft()
        try store.saveDraft(original, project)
        let broken = FileWebsiteStore(write: { data, url in
            if url.lastPathComponent == "website.json" { throw WebsiteError("测试注入草稿写入失败。") }
            try data.write(to: url, options: .atomic)
        })
        XCTAssertThrowsError(try broken.saveDraft(draft("不应保存"), project))
        XCTAssertEqual(try store.loadDraft(project), original)
        XCTAssertEqual(try decode(WebsiteDraft.self, project.root.appendingPathComponent(draftPath + ".bak")), original)
    }

    func testNewerDraftAndUnknownFields() throws {
        let project = try project()
        let file = project.root.appendingPathComponent(draftPath)
        let original = draft()
        try store.saveDraft(original, project)
        try store.saveDraft(draft("第二版"), project)
        let encoded = try WebsiteJSON.encoder().encode(original)
        let json = try XCTUnwrap(String(data: encoded, encoding: .utf8))
        let extended = Data(("{\"其它字段\":true," + json.dropFirst()).utf8)
        try extended.write(to: file)
        XCTAssertEqual(try store.loadDraft(project), original)
        let future = Data("{\"schemaVersion\":999,\"新版专用\":true}".utf8)
        try future.write(to: file)
        XCTAssertThrowsError(try store.loadDraft(project)) {
            XCTAssertEqual($0 as? WebsiteError, WebsiteError("网站草稿由更新版本的应用创建，当前只能只读打开。"))
        }
        XCTAssertThrowsError(try store.saveDraft(original, project))
        XCTAssertEqual(try Data(contentsOf: file), future)
        XCTAssertEqual(try decode(WebsiteDraft.self, project.root.appendingPathComponent(draftPath + ".bak")), original)
    }

    func testReadOnlyProjectsDoNotWriteOrRepair() throws {
        var project = try project()
        let file = project.root.appendingPathComponent(draftPath)
        let lockFile = project.root.appendingPathComponent(".labs/.website.lock")
        try store.saveDraft(draft(), project)
        try store.saveDraft(draft("已修改"), project)
        try fm.removeItem(at: lockFile)
        let damaged = Data("损坏".utf8)
        try damaged.write(to: file)
        project.writable = false
        XCTAssertEqual(try store.loadDraft(project), draft())
        XCTAssertEqual(try Data(contentsOf: file), damaged)
        XCTAssertFalse(fm.fileExists(atPath: lockFile.path))
        XCTAssertThrowsError(try store.saveDraft(draft(), project))
        XCTAssertThrowsError(try store.reserveRender(project))
        XCTAssertThrowsError(try store.renameAssetGroup(from: "主视觉", to: "产品", project))

        project.writable = true
        // 只保留新版头部，验证不必能解码整个 ProjectManifest 才可判断只读。
        try Data("{\"formatVersion\":2}".utf8).write(to: project.root.appendingPathComponent(".labs/project.json"))
        XCTAssertEqual(try store.loadDraft(project), draft())
        XCTAssertThrowsError(try store.saveDraft(draft(), project))
        XCTAssertThrowsError(try store.removeAssetGroup("产品", project))
        XCTAssertEqual(try Data(contentsOf: file), damaged)
        XCTAssertFalse(fm.fileExists(atPath: lockFile.path))
    }

    func testCommitManifestIndexAndRestore() throws {
        let project = try project()
        let snapshot = draft("历史快照"), latest = draft("更新的草稿")
        let slot = try store.reserveRender(project)
        XCTAssertEqual(slot.version, 1)
        XCTAssertNotNil(slot.runID.range(of: "^[0-9a-f]{8}$", options: .regularExpression))
        XCTAssertEqual(slot.temporaryURL.lastPathComponent, ".render-\(slot.runID)")
        let html = Data("<p>验收夹具</p>".utf8)
        try html.write(to: slot.temporaryURL.appendingPathComponent("index.html"))
        let version = try store.commitRender(slot, record: record(slot, snapshot), project)
        XCTAssertEqual(slot.finalURL.lastPathComponent, "v1-\(slot.runID)")
        XCTAssertEqual(try Data(contentsOf: slot.finalURL.appendingPathComponent("index.html")), html)
        XCTAssertFalse(fm.fileExists(atPath: slot.temporaryURL.path))
        let manifestURL = slot.finalURL.appendingPathComponent("manifest.json")
        var manifest = version
        manifest.snapshot = nil
        XCTAssertEqual(try decode(WebsiteVersionRecord.self, manifestURL), manifest)
        XCTAssertFalse(try String(contentsOf: manifestURL, encoding: .utf8).contains("\"snapshot\""))
        XCTAssertEqual(try Set(fm.contentsOfDirectory(atPath: slot.finalURL.path)), ["index.html", "manifest.json"])
        XCTAssertEqual(try decode([WebsiteVersionRecord].self, project.root.appendingPathComponent(indexPath)), [version])
        XCTAssertEqual(try store.versions(project), [version])

        try store.saveDraft(latest, project)
        XCTAssertEqual(try store.restore(versionID: version.id, project), snapshot)
        XCTAssertEqual(try store.loadDraft(project), snapshot)
        XCTAssertEqual(try decode(WebsiteDraft.self, project.root.appendingPathComponent(draftPath + ".bak")), latest)
        XCTAssertEqual(store.summary(project), WebsiteSummary(blockCount: 1, latestVersion: 1))
    }

    func testCommitFailureRollsBackWithoutReplacingIndex() throws {
        let project = try project()
        let original = try store.reserveRender(project)
        let first = try store.commitRender(original, record: record(original, draft()), project)
        let index = project.root.appendingPathComponent(indexPath)
        let oldIndex = try Data(contentsOf: index)
        // 分别让第一步（清单）和最后一步（索引）失败；最后一步失败时目录已经发布。
        for filename in ["manifest.json", "website-versions.json"] {
            let broken = FileWebsiteStore(write: { data, url in
                if url.lastPathComponent == filename { throw WebsiteError("测试注入写入失败。") }
                try data.write(to: url, options: .atomic)
            })
            let slot = try store.reserveRender(project)
            XCTAssertThrowsError(try broken.commitRender(slot, record: record(slot, draft()), project)) {
                XCTAssertEqual($0 as? WebsiteError, WebsiteError("测试注入写入失败。"))
            }
            XCTAssertFalse(fm.fileExists(atPath: slot.finalURL.path))
            XCTAssertFalse(fm.fileExists(atPath: slot.temporaryURL.path))
            XCTAssertEqual(try Data(contentsOf: index), oldIndex)
            XCTAssertEqual(try store.versions(project), [first])
        }
        let occupied = try store.reserveRender(project)
        try fm.createDirectory(at: occupied.finalURL, withIntermediateDirectories: false)
        XCTAssertThrowsError(try store.commitRender(occupied, record: record(occupied, draft()), project))
        XCTAssertTrue(fm.fileExists(atPath: occupied.finalURL.path))
        XCTAssertFalse(fm.fileExists(atPath: occupied.temporaryURL.path))
        XCTAssertEqual(try Data(contentsOf: index), oldIndex)
    }

    func testIndexRebuildAndDirectoryNumbering() throws {
        let project = try project()
        let original = try store.reserveRender(project)
        let version = try store.commitRender(original, record: record(original, draft()), project)
        let index = project.root.appendingPathComponent(indexPath)
        try fm.removeItem(at: index)
        try fm.createDirectory(at: original.finalURL.deletingLastPathComponent().appendingPathComponent("v7-无清单"),
                               withIntermediateDirectories: false)
        let next = try store.reserveRender(project)
        XCTAssertEqual(next.version, 8)
        XCTAssertFalse(fm.fileExists(atPath: index.path))
        FileWebsiteStore().discardRender(next)
        XCTAssertFalse(fm.fileExists(atPath: next.temporaryURL.path))
        XCTAssertTrue(fm.fileExists(atPath: original.finalURL.path))

        let damaged = Data("损坏索引".utf8)
        try damaged.write(to: index)
        var rebuilt = version
        rebuilt.snapshot = nil
        var readOnly = project
        readOnly.writable = false
        XCTAssertEqual(try store.versions(readOnly), [rebuilt])
        XCTAssertEqual(try Data(contentsOf: index), damaged)
        XCTAssertEqual(try store.versions(project), [rebuilt])
        XCTAssertEqual(try decode([WebsiteVersionRecord].self, index), [rebuilt])
        XCTAssertThrowsError(try store.restore(versionID: version.id, project)) {
            XCTAssertEqual($0 as? WebsiteError, WebsiteError("该版本没有保存草稿快照，无法恢复。"))
        }
        XCTAssertNil(try store.loadDraft(project))
    }

    func testExportsSortedByTimeAndInsertionOnTie() throws {
        let project = try project()
        XCTAssertEqual(try store.exports(project), [])
        let first = WebsiteExportRecord(id: "一", version: 1, at: epoch, file: "导出/网站.zip", status: .ok, error: nil)
        let second = WebsiteExportRecord(id: "二", version: 2, at: epoch, file: "", status: .blocked, error: "缺少截图")
        let older = WebsiteExportRecord(id: "旧", version: 1, at: epoch.addingTimeInterval(-10), file: "导出/旧.zip", status: .ok, error: nil)
        for record in [first, second, older] { try store.appendExport(record, project) }
        XCTAssertEqual(try store.exports(project), [second, first, older])
    }

    func testAssetGroupMergeAndRemovalRetainUnrelatedTagsAndDraft() throws {
        let project = try project()
        let assets = try AssetCollection(root: project.root)
        let original = draft()
        try store.saveDraft(original, project)
        let group = WebsiteAssetGroupTag.tag
        let tags = [["喜欢", group("主视觉"), "备注", group("产品"), group("其它"), "喜欢"],
                    ["主视觉", group("主视觉"), group("主视觉")], ["另一个", group("其它")]]
        let ids = try tags.enumerated().map { index, tags in
            // 各图片的 GIF 色表有一字节不同，避免素材哈希去重。
            var gif = try XCTUnwrap(Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"))
            gif[13] = UInt8(index)
            let asset = try assets.add(AssetDraft(payload: .data(gif), mime: "image/gif", suggestedName: "素材 \(index)",
                                                 origin: .upload(filename: nil), mock: false)).record
            try assets.setTags(id: asset.id, tags)
            return asset.id
        }
        try assets.trash(id: ids[1])
        try store.renameAssetGroup(from: "主视觉", to: "产品", project)
        XCTAssertEqual(try assets.record(id: ids[0])?.tags, ["喜欢", group("产品"), "备注", group("其它"), "喜欢"])
        XCTAssertEqual(try assets.record(id: ids[1])?.tags, ["主视觉", group("产品")])
        try store.removeAssetGroup("产品", project)
        XCTAssertEqual(try assets.record(id: ids[0])?.tags, ["喜欢", "备注", group("其它"), "喜欢"])
        XCTAssertEqual(try assets.record(id: ids[1])?.tags, ["主视觉"])
        XCTAssertEqual(try assets.record(id: ids[2])?.tags, tags[2])
        XCTAssertEqual(try store.loadDraft(project), original)
        XCTAssertEqual(try assets.records(includeTrashed: true).count, 3)
    }

    func testRejectPathTraversalSymlinksAndForgedSlots() throws {
        let project = try project()
        let other = try self.project()
        let otherFile = other.root.appendingPathComponent(draftPath)
        try store.saveDraft(draft(), other)
        let file = project.root.appendingPathComponent(draftPath)
        try fm.createSymbolicLink(at: file, withDestinationURL: otherFile)
        XCTAssertThrowsError(try store.loadDraft(project))
        XCTAssertThrowsError(try store.saveDraft(draft("不应写入"), project))
        XCTAssertEqual(try store.loadDraft(other), draft())
        let escape = WebsiteExportRecord(id: "越界", version: 1, at: epoch, file: "导出/../../别处.zip", status: .ok, error: nil)
        XCTAssertThrowsError(try store.appendExport(escape, project))

        let slot = try store.reserveRender(project)
        let otherSlot = try store.reserveRender(other)
        var forged = slot
        forged.temporaryURL = otherSlot.temporaryURL
        store.discardRender(forged)
        XCTAssertThrowsError(try store.commitRender(forged, record: record(slot, draft()), project))
        XCTAssertTrue(fm.fileExists(atPath: otherSlot.temporaryURL.path))
        XCTAssertTrue(fm.fileExists(atPath: slot.temporaryURL.path))
        try fm.createSymbolicLink(at: slot.finalURL, withDestinationURL: otherSlot.temporaryURL)
        XCTAssertThrowsError(try store.commitRender(slot, record: record(slot, draft()), project))
        XCTAssertFalse(fm.fileExists(atPath: slot.temporaryURL.path))
        XCTAssertTrue(fm.fileExists(atPath: otherSlot.temporaryURL.path))
        XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: slot.finalURL.path), otherSlot.temporaryURL.path)
        let lock = project.root.appendingPathComponent(".labs/.website.lock")
        try fm.removeItem(at: lock)
        try fm.createSymbolicLink(at: lock, withDestinationURL: other.root.appendingPathComponent(".labs/不存在"))
        XCTAssertThrowsError(try store.versions(project))
    }

    func testConcurrentInstancesAndOutstandingReservations() async throws {
        let project = try project()
        let other = FileWebsiteStore()
        // 先验证两个预留都未提交时仍不重复，后预留先提交也不影响列表顺序。
        let a = try store.reserveRender(project), b = try other.reserveRender(project)
        XCTAssertEqual([a.version, b.version], [1, 2])
        _ = try other.commitRender(b, record: record(b, draft()), project)
        _ = try store.commitRender(a, record: record(a, draft()), project)
        let snapshot = draft()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for (worker, instance) in [store, other].enumerated() {
                group.addTask {
                    for iteration in 0..<20 {
                        var edit = snapshot
                        edit.blocks[0].name = "\(worker)-\(iteration)"
                        try instance.saveDraft(edit, project)
                    }
                    for _ in 0..<5 {
                        let slot = try instance.reserveRender(project)
                        _ = try instance.commitRender(slot, record: self.record(slot, snapshot), project)
                    }
                }
            }
            try await group.waitForAll()
        }
        let versions = try store.versions(project)
        XCTAssertEqual(versions.map(\.version), Array((1...12).reversed()))
        XCTAssertEqual(Set(versions.map(\.runID)).count, 12)
        XCTAssertEqual(try decode([WebsiteVersionRecord].self, project.root.appendingPathComponent(indexPath)).count, 12)
        XCTAssertNotNil(try store.loadDraft(project))
        let backup = try decode(WebsiteDraft.self, project.root.appendingPathComponent(draftPath + ".bak"))
        XCTAssertEqual(backup.blocks.count, 1)
        XCTAssertEqual(store.summary(project), WebsiteSummary(blockCount: 1, latestVersion: 12))
    }
}
