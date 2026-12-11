import Foundation
import LabsWebsiteCore
import XCTest
@testable import LabsDesign

struct WC03Fixture {
    static let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let temporary = repository.appendingPathComponent("apps/macos/.build/wc03-tmp", isDirectory: true)
    static let image = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a29sAAAAASUVORK5CYII=")!
    let root: URL

    init() throws {
        root = Self.temporary.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    var project: WebsiteProject { WebsiteProject(id: "fixture", name: "验收项目", root: root, style: "green", writable: true) }
    func remove() { try? FileManager.default.removeItem(at: root) }

    func file(_ path: String, _ data: Data) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    func html(_ body: String, css: String = "body{margin:0}") throws {
        try file("index.html", Data("""
            <!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
            <meta name="viewport" content="width=device-width,initial-scale=1">
            <link rel="stylesheet" href="css/site.css"><title>离线渲染验收夹具</title></head><body>\(body)</body></html>
            """.utf8))
        try file("css/site.css", Data(css.utf8))
    }

    static func version() -> WebsiteVersionRecord {
        WebsiteVersionRecord(id: "v1-01234567", version: 1, runID: "01234567", createdAt: Date(), style: "green",
                             blockCount: 1, widths: WebsiteWidths.all, checks: WebsiteWidths.all.flatMap { width in
            WebsiteCheck.Kind.allCases.map { WebsiteCheck(kind: $0, width: width, passed: true, detail: "通过") }
        }, folder: "产出/网站/v1-01234567", snapshot: nil)
    }
}

final class WC03StoreDouble: WebsiteStoring, @unchecked Sendable {
    // 测试替身在测试主线程串行调用。
    var reserved: [WebsiteRenderSlot] = []
    var committed: [WebsiteVersionRecord] = []
    var discarded: [WebsiteRenderSlot] = []
    var exportsLog: [WebsiteExportRecord] = []
    var rejectCommit = false
    var rejectExport = false

    func reserveRender(_ project: WebsiteProject) throws -> WebsiteRenderSlot {
        let base = project.root.appendingPathComponent("产出/网站", isDirectory: true)
        let slot = WebsiteRenderSlot(version: 1, runID: "01234567", temporaryURL: base.appendingPathComponent(".render-01234567"),
                                     finalURL: base.appendingPathComponent("v1-01234567"))
        try FileManager.default.createDirectory(at: slot.temporaryURL, withIntermediateDirectories: true)
        reserved.append(slot)
        return slot
    }
    func commitRender(_ slot: WebsiteRenderSlot, record: WebsiteVersionRecord, _ project: WebsiteProject) throws -> WebsiteVersionRecord {
        if rejectCommit { throw WebsiteError("测试：保存版本失败。") }
        try FileManager.default.moveItem(at: slot.temporaryURL, to: slot.finalURL)
        committed.append(record)
        return record
    }
    func discardRender(_ slot: WebsiteRenderSlot) {
        discarded.append(slot)
        try? FileManager.default.removeItem(at: slot.temporaryURL)
    }
    func appendExport(_ record: WebsiteExportRecord, _ project: WebsiteProject) throws {
        if rejectExport { throw WebsiteError("测试：保存导出记录失败。") }
        exportsLog.append(record)
    }
    func loadDraft(_ project: WebsiteProject) throws -> WebsiteDraft? { nil }
    func saveDraft(_ draft: WebsiteDraft, _ project: WebsiteProject) throws {}
    func versions(_ project: WebsiteProject) throws -> [WebsiteVersionRecord] { committed }
    func restore(versionID: String, _ project: WebsiteProject) throws -> WebsiteDraft { throw WebsiteError("测试未配置恢复。") }
    func exports(_ project: WebsiteProject) throws -> [WebsiteExportRecord] { exportsLog }
    func renameAssetGroup(from: String, to: String, _ project: WebsiteProject) throws {}
    func removeAssetGroup(_ name: String, _ project: WebsiteProject) throws {}
    func summary(_ project: WebsiteProject) -> WebsiteSummary? { nil }
}
