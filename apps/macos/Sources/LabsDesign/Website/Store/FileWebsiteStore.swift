import Darwin
import Foundation
import LabsProjectStore
import LabsWebsiteCore

/// 同步文件存储，可跨线程共享。调用方应在后台执行磁盘操作。
final class FileWebsiteStore: WebsiteStoring {
    private static let mutex = NSLock()
    private static let newerDraft = WebsiteError("网站草稿由更新版本的应用创建，当前只能只读打开。")
    private static let corruptDraft = WebsiteError("无法读取网站草稿，草稿和备份均不可用。")
    private static let reservation = ".reservation.json"

    // 注入原子写入故障用于测试；生产路径沿用 StoreIO 的 Data.write(.atomic)。
    private let write: @Sendable (Data, URL) throws -> Void
    init(write: @escaping @Sendable (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }) {
        self.write = write
    }

    func loadDraft(_ project: WebsiteProject) throws -> WebsiteDraft? {
        try access(project, action: "读取网站草稿") { try loadDraft($0, repair: $1) }
    }

    func saveDraft(_ draft: WebsiteDraft, _ project: WebsiteProject) throws {
        try access(project, writing: true, action: "保存网站草稿") { disk, _ in try saveDraft(draft, disk) }
    }

    private struct DraftHeader: Decodable { let schemaVersion: Int }

    private func checkSchema(_ version: Int) throws {
        guard version <= WebsiteDraft.currentSchemaVersion else { throw Self.newerDraft }
    }

    private func decodeDraft(_ data: Data) throws -> WebsiteDraft {
        // 先读版本号：即使新版修改了必填字段，也不能将它当作损坏的旧文件。
        try checkSchema(WebsiteJSON.decoder().decode(DraftHeader.self, from: data).schemaVersion)
        var draft = try WebsiteJSON.decoder().decode(WebsiteDraft.self, from: data)
        draft.schemaVersion = WebsiteDraft.currentSchemaVersion
        return draft
    }

    private func loadDraft(_ disk: WebsiteDisk, repair: Bool) throws -> WebsiteDraft? {
        let primary = try disk.url(WebsiteDisk.draft)
        guard try WebsiteDisk.kind(primary) != nil else { return nil }
        let original = try WebsiteDisk.read(primary)
        do { return try decodeDraft(original) }
        catch is DecodingError { /* 从备份恢复 */ }

        let backup = try disk.url(WebsiteDisk.backup)
        guard try WebsiteDisk.kind(backup) != nil else { throw Self.corruptDraft }
        let previous = try WebsiteDisk.read(backup)
        let recovered: WebsiteDraft
        do { recovered = try decodeDraft(previous) }
        catch is DecodingError { throw Self.corruptDraft }
        if repair {
            let stamp = Int64(Date().timeIntervalSince1970 * 1000)
            let archive = try disk.url("\(WebsiteDisk.draft).corrupt-\(stamp)-\(UUID().uuidString.lowercased())")
            try FileManager.default.moveItem(at: primary, to: archive)
            do { try write(previous, primary) }
            catch {
                try FileManager.default.moveItem(at: archive, to: primary)
                throw error
            }
        }
        return recovered
    }

    private func saveDraft(_ draft: WebsiteDraft, _ disk: WebsiteDisk) throws {
        try checkSchema(draft.schemaVersion)
        let primary = try disk.url(WebsiteDisk.draft)
        let backup = try disk.url(WebsiteDisk.backup)
        let data = try WebsiteJSON.encoder().encode(draft)
        if try WebsiteDisk.kind(primary) != nil {
            let previous = try WebsiteDisk.read(primary)
            if let header = try? WebsiteJSON.decoder().decode(DraftHeader.self, from: previous) {
                try checkSchema(header.schemaVersion)
            }
            try write(previous, backup)
        }
        try write(data, primary)
    }

    func versions(_ project: WebsiteProject) throws -> [WebsiteVersionRecord] {
        try access(project, action: "读取网站版本") { disk, writable in
            try versionIndex(disk, repair: writable).records
        }
    }

    func reserveRender(_ project: WebsiteProject) throws -> WebsiteRenderSlot {
        try access(project, writing: true, action: "预留网站版本") { disk, _ in
            let index = try versionIndex(disk, repair: false)
            var maximum = index.records.first?.version ?? 0
            let children = try disk.children(WebsiteDisk.renders)
            for child in children where try WebsiteDisk.kind(child) == S_IFDIR {
                let name = child.lastPathComponent
                if let version = Self.versionNumber(name) {
                    maximum = max(maximum, version)
                } else if name.hasPrefix(".render-"), Self.validRunID(String(name.dropFirst(8))),
                          let reservation = try reservationVersion(disk, temporaryName: name) {
                    maximum = max(maximum, reservation)
                }
            }
            guard maximum < Int.max else { throw WebsiteError("网站版本号已达上限。") }
            let folder = try disk.url(WebsiteDisk.renders)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let occupied = children.map(\.lastPathComponent)
            var runID: String
            repeat { runID = String(format: "%08x", UInt32.random(in: .min ... .max)) }
            while occupied.contains(where: { $0.lowercased().hasSuffix("-" + runID) }) || index.records.contains { $0.runID == runID }
            let slot = try self.slot(disk, version: maximum + 1, runID: runID)
            try FileManager.default.createDirectory(at: slot.temporaryURL, withIntermediateDirectories: false)
            do {
                try write(WebsiteJSON.encoder().encode(slot.version), reservationURL(disk, slot.temporaryURL.lastPathComponent))
            } catch {
                try? FileManager.default.removeItem(at: slot.temporaryURL)
                throw error
            }
            return slot
        }
    }

    func commitRender(_ slot: WebsiteRenderSlot, record: WebsiteVersionRecord, _ project: WebsiteProject) throws -> WebsiteVersionRecord {
        try access(project, writing: true, action: "保存网站版本") { disk, _ in
            let owned = try checkedSlot(slot, disk)
            let fm = FileManager.default
            var published = false
            do {
                let index = try versionIndex(disk, repair: false)
                guard record.id == owned.finalURL.lastPathComponent, record.runID == owned.runID,
                      record.version == owned.version, record.folder == owned.folder, let snapshot = record.snapshot,
                      !index.records.contains(where: { $0.version == owned.version }) else {
                    throw WebsiteError("网站版本记录与预留信息不一致，或未保存草稿快照。")
                }
                try checkSchema(snapshot.schemaVersion)
                _ = try disk.url(owned.folder)
                let versions = ([record] + index.records).sorted { $0.version > $1.version }
                let indexData = try WebsiteJSON.encoder().encode(versions)
                var manifest = record
                manifest.snapshot = nil
                let tempName = owned.temporaryURL.lastPathComponent
                try write(WebsiteJSON.encoder().encode(manifest), disk.url("\(WebsiteDisk.renders)/\(tempName)/manifest.json"))
                try fm.removeItem(at: reservationURL(disk, tempName))
                guard renamex_np(owned.temporaryURL.path, owned.finalURL.path, UInt32(RENAME_EXCL)) == 0 else {
                    throw WebsiteError("无法发布网站版本目录，目标可能已存在。")
                }
                published = true
                try write(indexData, index.url)
                return record
            } catch {
                let failedDirectory = published ? owned.finalURL : owned.temporaryURL
                do { try fm.removeItem(at: failedDirectory) }
                catch { throw WebsiteError("无法清理失败的网站渲染目录：\(failedDirectory.lastPathComponent)。") }
                throw error
            }
        }
    }

    func discardRender(_ slot: WebsiteRenderSlot) {
        // 协议不传项目：从最终路径反推根目录，再核对两个路径和磁盘中的预留号。
        let root = slot.finalURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let project = WebsiteProject(id: "", name: "", root: root, style: nil, writable: true)
        try? access(project, writing: true, action: "清理网站渲染目录") { disk, _ in
            let owned = try checkedSlot(slot, disk)
            try FileManager.default.removeItem(at: owned.temporaryURL)
        }
    }

    func restore(versionID: String, _ project: WebsiteProject) throws -> WebsiteDraft {
        try access(project, writing: true, action: "恢复网站草稿") { disk, _ in
            let index = try versionIndex(disk, repair: false)
            guard let record = index.records.first(where: { $0.id == versionID }) else {
                throw WebsiteError("找不到要恢复的网站版本。")
            }
            guard var snapshot = record.snapshot else { throw WebsiteError("该版本没有保存草稿快照，无法恢复。") }
            try checkSchema(snapshot.schemaVersion)
            snapshot.schemaVersion = WebsiteDraft.currentSchemaVersion
            if SiteStyles.resolve(draft: snapshot.style, project: project.style)?.id != record.style,
               SiteStyles.style(record.style) != nil { snapshot.style = record.style }
            try saveDraft(snapshot, disk)
            return snapshot
        }
    }

    func exports(_ project: WebsiteProject) throws -> [WebsiteExportRecord] {
        try access(project, action: "读取网站导出记录") { disk, _ in
            let records = try loadExports(disk)
            // 时间相同时，后追加的记录优先（ISO 8601 精确到秒）。
            return records.reversed().sorted { $0.at > $1.at }
        }
    }

    func appendExport(_ record: WebsiteExportRecord, _ project: WebsiteProject) throws {
        try access(project, writing: true, action: "保存网站导出记录") { disk, _ in
            try checkExport(record, disk)
            let records = try loadExports(disk) + [record]
            try write(WebsiteJSON.encoder().encode(records), disk.url(WebsiteDisk.exports))
        }
    }

    func renameAssetGroup(from: String, to: String, _ project: WebsiteProject) throws {
        try changeAssetGroup(from: from, to: to, project)
    }

    func removeAssetGroup(_ name: String, _ project: WebsiteProject) throws {
        try changeAssetGroup(from: name, to: nil, project)
    }

    func summary(_ project: WebsiteProject) -> WebsiteSummary? {
        try? access(project, action: "读取网站摘要") { disk, _ in
            guard let draft = try loadDraft(disk, repair: false) else { return nil }
            let latest = try versionIndex(disk, repair: false).records.first?.version
            return WebsiteSummary(blockCount: draft.blocks.count, latestVersion: latest)
        }
    }

    private func access<T>(_ project: WebsiteProject, writing: Bool = false, action: String,
                           _ body: (WebsiteDisk, Bool) throws -> T) throws -> T {
        guard Self.mutex.lock(before: Date(timeIntervalSinceNow: Thread.isMainThread ? 0.06 : 5)) else {
            throw WebsiteError("网站存储繁忙，请稍后重试。")
        }
        defer { Self.mutex.unlock() }
        do {
            let disk = try WebsiteDisk(root: project.root, writable: project.writable)
            return try disk.coordinated(writing: writing) { try body(disk, $0) }
        } catch let error as WebsiteError { throw error }
        catch let error as ProjectStoreError { throw WebsiteError(error.message) }
        catch { throw WebsiteError("无法\(action)，请检查项目文件与访问权限。") }
    }

    private func changeAssetGroup(from: String, to: String?, _ project: WebsiteProject) throws {
        try access(project, writing: true, action: "更新网站素材分组") { disk, _ in
            let assets = try AssetCollection(root: disk.root)
            let source = WebsiteAssetGroupTag.tag(from)
            let destination = to.map(WebsiteAssetGroupTag.tag)
            for asset in try assets.records(includeTrashed: true) where asset.tags.contains(source) {
                var seenDestination = false
                let tags = asset.tags.compactMap { tag -> String? in
                    let updated = tag == source ? destination : tag
                    if let destination, updated == destination {
                        guard !seenDestination else { return nil }
                        seenDestination = true
                    }
                    return updated
                }
                if tags != asset.tags { try assets.setTags(id: asset.id, tags) }
            }
        }
    }

    private func loadExports(_ disk: WebsiteDisk) throws -> [WebsiteExportRecord] {
        let url = try disk.url(WebsiteDisk.exports)
        guard try WebsiteDisk.kind(url) != nil else { return [] }
        let records = try WebsiteJSON.decoder().decode([WebsiteExportRecord].self, from: WebsiteDisk.read(url))
        for record in records { try checkExport(record, disk) }
        return records
    }

    private func checkExport(_ record: WebsiteExportRecord, _ disk: WebsiteDisk) throws {
        if record.status == .blocked, record.file.isEmpty { return }
        _ = try disk.url(record.file)
    }

    private static func versionNumber(_ name: String) -> Int? {
        guard name.hasPrefix("v"), let dash = name.firstIndex(of: "-") else { return nil }
        let digits = name[name.index(after: name.startIndex)..<dash]
        guard digits.utf8.allSatisfy({ (48...57).contains($0) }), let number = Int(digits), number > 0 else { return nil }
        return number
    }

    private static func validRunID(_ id: String) -> Bool {
        id.utf8.count == 8 && id.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private func slot(_ disk: WebsiteDisk, version: Int, runID: String) throws -> WebsiteRenderSlot {
        guard version > 0, Self.validRunID(runID) else { throw WebsiteDisk.unsafePath }
        let temporaryURL = try disk.url("\(WebsiteDisk.renders)/.render-\(runID)")
        // 清理时只需要访问临时目录；最终目标被占用或被换成链接不影响清理。
        let finalURL = temporaryURL.deletingLastPathComponent().appendingPathComponent("v\(version)-\(runID)")
        return WebsiteRenderSlot(version: version, runID: runID, temporaryURL: temporaryURL, finalURL: finalURL)
    }

    private func checkedSlot(_ supplied: WebsiteRenderSlot, _ disk: WebsiteDisk) throws -> WebsiteRenderSlot {
        let owned = try slot(disk, version: supplied.version, runID: supplied.runID)
        guard WebsiteDisk.matches(supplied.temporaryURL, owned.temporaryURL),
              WebsiteDisk.matches(supplied.finalURL, owned.finalURL),
              try reservationVersion(disk, temporaryName: owned.temporaryURL.lastPathComponent) == owned.version else {
            throw WebsiteError("找不到匹配的网站渲染预留。")
        }
        return owned
    }

    private func reservationURL(_ disk: WebsiteDisk, _ name: String) throws -> URL {
        try disk.url("\(WebsiteDisk.renders)/\(name)/\(Self.reservation)")
    }

    private func reservationVersion(_ disk: WebsiteDisk, temporaryName: String) throws -> Int? {
        let file = try reservationURL(disk, temporaryName)
        guard try WebsiteDisk.kind(file) == S_IFREG else { return nil }
        return try? WebsiteJSON.decoder().decode(Int.self, from: WebsiteDisk.read(file))
    }

    private static func validRecord(_ record: WebsiteVersionRecord) -> Bool {
        record.version > 0 && validRunID(record.runID) && record.id == "v\(record.version)-\(record.runID)" &&
            record.folder == "\(WebsiteDisk.renders)/\(record.id)"
    }

    private func versionIndex(_ disk: WebsiteDisk, repair: Bool) throws -> (url: URL, records: [WebsiteVersionRecord]) {
        let url = try disk.url(WebsiteDisk.versions)
        let exists = try WebsiteDisk.kind(url) != nil
        if exists {
            let data = try WebsiteDisk.read(url)
            if let records = try? WebsiteJSON.decoder().decode([WebsiteVersionRecord].self, from: data),
               records.allSatisfy(Self.validRecord), Set(records.map(\.version)).count == records.count {
                for record in records { _ = try disk.url(record.folder) }
                return (url, records.sorted { $0.version > $1.version })
            }
        }
        // 重建只读已发布目录，绝不把未提交的渲染误当作历史版本。
        var byVersion: [Int: WebsiteVersionRecord] = [:]
        for candidate in try disk.children(WebsiteDisk.renders).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = candidate.lastPathComponent
            guard Self.versionNumber(name) != nil, try WebsiteDisk.kind(candidate) == S_IFDIR else { continue }
            let file = candidate.appendingPathComponent("manifest.json")
            guard try WebsiteDisk.kind(file) == S_IFREG,
                  var record = try? WebsiteJSON.decoder().decode(WebsiteVersionRecord.self, from: WebsiteDisk.read(file)),
                  Self.validRecord(record), record.id == name, byVersion[record.version] == nil else { continue }
            record.snapshot = nil
            byVersion[record.version] = record
        }
        let records = byVersion.values.sorted { $0.version > $1.version }
        if repair, exists || !records.isEmpty { try write(WebsiteJSON.encoder().encode(records), url) }
        return (url, records)
    }
}
