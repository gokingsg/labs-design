import Foundation

/// 同步文件存储，可从任意线程调用；应用应把磁盘操作放到后台。
public final class FileCaptureStore: CaptureStore {
    // 不缓存索引。进程内串行化，跨进程另用索引旁的锁文件。
    private static let mutex = NSLock()
    private let timeZone: TimeZone?
    private let write: @Sendable (Data, URL) throws -> Void
    private let trashItem: @Sendable (URL) throws -> URL?

    public convenience init() {
        self.init(timeZone: nil, write: { try $0.write(to: $1, options: .atomic) }, trashItem: { source in
            var result: NSURL?
            try FileManager.default.trashItem(at: source, resultingItemURL: &result)
            return result as URL?
        })
    }

    // 仅供测试控制时区、写入故障与废纸篓位置；闭包不得重入存储。
    init(timeZone: TimeZone? = nil,
         write: @escaping @Sendable (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) },
         trashItem: @escaping @Sendable (URL) throws -> URL? = { _ in throw CaptureError.io("测试未配置废纸篓。") }) {
        self.timeZone = timeZone
        self.write = write
        self.trashItem = trashItem
    }

    public func save(_ output: CaptureOutput, in location: CaptureLocation) throws -> CaptureRecord {
        try access(location, error: "无法保存抓取。") { disk in
            guard disk.writable else { throw CaptureDisk.readOnlyProject }
            try disk.prepare()
            return try disk.withIndexLock {
                let folderRoot = try disk.folderRoot
                let temp = try CaptureDisk.makeStagingDirectory(in: folderRoot)
                defer { try? FileManager.default.removeItem(at: temp) }
                try write(CaptureDisk.encode(output.manifest), temp.appendingPathComponent(CaptureLayout.manifestFile))
                try write(output.figmaImport, temp.appendingPathComponent(CaptureLayout.figmaImportFile))
                for view in CaptureViewport.allCases {
                    if let data = output.screenshots[view] { try write(data, temp.appendingPathComponent(view.screenshotName)) }
                    if let data = output.thumbnails[view] { try write(data, temp.appendingPathComponent(view.thumbnailName)) }
                }
                let folder = try CaptureDisk.unique(folderName(for: output.manifest), in: folderRoot)
                try CaptureDisk.move(temp, to: folder)
                do {
                    let record = Self.record(output.manifest, folder: folder.lastPathComponent)
                    let index = try loadIndex(disk)
                    // 如果刚扫描了目录，索引里可能已有这次发布的抓取。
                    let records = [record] + index.records.filter { $0.folder != record.folder }
                    try persist(Self.sorted(records), index: index)
                    return record
                } catch {
                    try? FileManager.default.removeItem(at: folder)
                    throw error
                }
            }
        }
    }

    public func list(_ location: CaptureLocation) throws -> [CaptureRecord] {
        try access(location, error: "无法读取抓取列表。") { disk in
            // 新版本项目保留可读，但包括锁文件与索引修复在内都不落盘。
            guard disk.writable else { return try loadIndex(disk).records }
            if !disk.project { try disk.prepare() }
            return try disk.withIndexLock {
                let index = try loadIndex(disk)
                if index.changed { try persist(index.records, index: index) }
                return index.records
            }
        }
    }

    public func folderURL(for record: CaptureRecord, in location: CaptureLocation) throws -> URL {
        try access(location, error: "无法定位抓取文件夹。") { try $0.folder(for: record) }
    }

    public func manifest(for record: CaptureRecord, in location: CaptureLocation) throws -> CaptureManifest {
        try access(location, error: "无法读取抓取清单。") { try CaptureDisk.readManifest(in: $0.folder(for: record)) }
    }

    public func trash(_ record: CaptureRecord, in location: CaptureLocation) throws {
        try access(location, error: "无法将抓取移入废纸篓。") { disk in
            guard disk.writable else { throw CaptureDisk.readOnlyProject }
            _ = try disk.folder(for: record)
            try disk.withIndexLock {
                let source = try disk.folder(for: record)
                guard try CaptureDisk.readManifest(in: source).id == record.id else {
                    throw CaptureError.io("抓取记录已变更，请刷新后重试。")
                }
                let index = try loadIndex(disk)
                let target: URL?
                if disk.project {
                    let trash = try CaptureDisk.child("trash", of: disk.indexParent)
                    try CaptureDisk.makeDirectory(trash)
                    let captures = try CaptureDisk.child("captures", of: trash)
                    try CaptureDisk.makeDirectory(captures)
                    let destination = try CaptureDisk.unique(record.folder, in: captures, ending: "-\(stamp(Date()))")
                    try CaptureDisk.move(source, to: destination)
                    target = destination
                } else {
                    target = try trashItem(source)
                }
                do { try persist(index.records.filter { $0.folder != record.folder }, index: index) }
                catch {
                    if let target { try? CaptureDisk.move(target, to: source) }
                    throw error
                }
            }
        }
    }

    private func access<T>(_ location: CaptureLocation, error message: String, _ body: (CaptureDisk) throws -> T) throws -> T {
        guard Self.mutex.lock(before: Date(timeIntervalSinceNow: Thread.isMainThread ? 0.06 : 5)) else {
            throw CaptureError.io("抓取存储繁忙，请稍后重试。")
        }
        defer { Self.mutex.unlock() }
        do { return try body(CaptureDisk(location)) }
        catch let captureError as CaptureError { throw captureError }
        catch { throw CaptureError.io(message) }
    }

    private struct Index {
        let url: URL
        let records: [CaptureRecord]
        let changed: Bool
        let corrupt: Bool
    }

    private func loadIndex(_ disk: CaptureDisk) throws -> Index {
        let url = try disk.index
        let folderRoot = try disk.folderRoot
        guard try CaptureDisk.kind(url) != nil else {
            return Index(url: url, records: try scan(folderRoot), changed: true, corrupt: false)
        }
        let data = try CaptureDisk.read(url)
        guard let records = try? CaptureDisk.decode([CaptureRecord].self, from: data),
              records.allSatisfy({ CaptureDisk.isCaptureFolder($0.folder) }),
              Set(records.map(\.folder)).count == records.count else {
            return Index(url: url, records: try scan(folderRoot), changed: true, corrupt: true)
        }
        let remaining = try records.filter {
            try CaptureDisk.kind(folderRoot.appendingPathComponent($0.folder)) == S_IFDIR
        }
        let sorted = Self.sorted(remaining)
        return Index(url: url, records: sorted, changed: sorted != records, corrupt: false)
    }

    private func scan(_ root: URL) throws -> [CaptureRecord] {
        guard let kind = try CaptureDisk.kind(root) else { return [] }
        guard kind == S_IFDIR else { throw CaptureDisk.unsafePath }
        let children = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        let records = try children.compactMap { candidate -> CaptureRecord? in
            let name = candidate.lastPathComponent
            guard CaptureDisk.isCaptureFolder(name), try CaptureDisk.kind(candidate) == S_IFDIR,
                  let manifest = try? CaptureDisk.readManifest(in: candidate) else { return nil }
            return Self.record(manifest, folder: name)
        }
        // 扫描没有插入顺序，同秒记录按目录名稳定排序。
        return Self.sorted(records.sorted { $0.folder < $1.folder })
    }

    private func persist(_ records: [CaptureRecord], index: Index) throws {
        let data = try CaptureDisk.encode(records)
        var backup: URL?
        if index.corrupt {
            let target = try CaptureDisk.unique(index.url.lastPathComponent, in: index.url.deletingLastPathComponent(), ending: ".bak")
            try CaptureDisk.move(index.url, to: target)
            backup = target
        }
        do { try write(data, index.url) }
        catch {
            if let backup { try? CaptureDisk.move(backup, to: index.url) }
            throw error
        }
    }

    private static func record(_ manifest: CaptureManifest, folder: String) -> CaptureRecord {
        // ISO 8601 编码精确到秒；返回值与重新加载的记录使用同一精度。
        let date = Date(timeIntervalSince1970: floor(manifest.capturedAt.timeIntervalSince1970))
        return CaptureRecord(id: manifest.id, folder: folder, url: manifest.url, title: manifest.title,
                             capturedAt: date, status: manifest.status,
                             views: CaptureViewport.allCases.filter { manifest.views[$0.rawValue] != nil }, mode: manifest.mode)
    }

    private static func sorted(_ records: [CaptureRecord]) -> [CaptureRecord] {
        records.sorted { $0.capturedAt > $1.capturedAt }
    }

    private func folderName(for manifest: CaptureManifest) -> String {
        // URLComponents.host 取 Unicode 主机名，不把国际化域名静默改成 Punycode。
        let host = URLComponents(string: manifest.finalURL)?.host?.lowercased() ?? ""
        let domain = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let safe = domain.replacingOccurrences(of: "[^a-z0-9.-]", with: "-", options: .regularExpression)
        return "\(stamp(manifest.capturedAt))-\(safe.isEmpty ? "unknown" : safe)"
    }

    private func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone ?? .current
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }
}
