import Foundation

/// 本次导入的记录数、跳过的记录数、首次处理的源文件数。
public struct CalendarLegacyImportReport: Equatable, Sendable {
    public internal(set) var imported = 0
    public internal(set) var skipped = 0
    public internal(set) var sources = 0
}

/// 原生工作日历存储。调用方负责在后台线程执行文件操作。
public final class FileCalendarRepository: CalendarRepository, Sendable {
    private let disk: CalendarDisk
    private let lock = NSLock()

    public init(root: URL) {
        disk = CalendarDisk(root: root)
    }

    public func load() throws -> [CalendarItem] {
        // 读者只会打开替换前或替换后的完整文件，不必等待写锁。
        guard let directory = try disk.openDirectory(create: false) else { return [] }
        defer { _ = close(directory) }
        return CalendarOrdering.sorted(try disk.read(in: directory).events)
    }

    @discardableResult
    public func save(_ item: CalendarItem, owner: String) throws -> CalendarItem {
        try transaction { state in
            var record = try CalendarValidation.normalized(item, owner: owner)
            if item.id.isEmpty {
                let time = String(Int64(Date().timeIntervalSince1970 * 1000), radix: 36)
                repeat {
                    record.id = "c-\(time)-\(UUID().uuidString.prefix(6).lowercased())"
                } while state.events.contains(where: { $0.id == record.id })
                record.order = record.order ?? Self.nextOrder(in: state.events)
                record.updatedAt = CalendarClock.stamp()
                state.events.append(record)
            } else {
                let index = try Self.index(of: item.id, owner: owner, in: state.events)
                let existing = state.events[index]
                guard existing.updatedAt == item.updatedAt else { throw CalendarStoreError.conflict }
                record.order = record.order ?? existing.order
                record.updatedAt = Self.stamp(after: existing.updatedAt)
                state.events[index] = record
            }
            return (record, true)
        }
    }

    @discardableResult
    public func reorder(id: String, order: Double, owner: String) throws -> CalendarItem {
        try transaction { state in
            let index = try Self.index(of: id, owner: owner, in: state.events)
            state.events[index].order = order
            state.events[index].updatedAt = Self.stamp(after: state.events[index].updatedAt)
            return (state.events[index], true)
        }
    }

    public func delete(id: String, owner: String) throws {
        try transaction { state in
            let index = try Self.index(of: id, owner: owner, in: state.events)
            state.events.remove(at: index)
            return ((), true)
        }
    }

    public func observe(_ handler: @escaping @Sendable () -> Void) -> CalendarObservation {
        // 协议不抛错；目录不可用时由 load 或写操作报告错误。
        guard let directory = try? disk.openDirectory(create: true) else {
            return CalendarObservation(cancel: {})
        }
        let watch = CalendarDirectoryWatch(directory: directory, handler: handler)
        return CalendarObservation { watch.cancel() }
    }

    public func importLegacy(from files: [URL]) throws -> CalendarLegacyImportReport {
        try transaction(skipIfMissing: {
            files.contains(where: LegacyWorkspace.mayExist) ? nil : CalendarLegacyImportReport()
        }) { state in
            var report = CalendarLegacyImportReport()
            var seenPaths = Set(state.importedLegacy ?? [])
            var seenIDs = Set(state.events.map(\.id))
            var nextOrder = Self.nextOrder(in: state.events)
            for file in files {
                let source = file.standardizedFileURL
                guard !seenPaths.contains(source.path), let items = try LegacyWorkspace.read(source) else { continue }
                for entry in items {
                    guard let item = entry.item, !item.id.isEmpty, !seenIDs.contains(item.id),
                          var normalized = try? CalendarValidation.normalized(item, owner: item.owner) else {
                        report.skipped += 1
                        continue
                    }
                    if normalized.order == nil { normalized.order = nextOrder }
                    nextOrder = max(nextOrder, (normalized.order ?? nextOrder) + 1)
                    seenIDs.insert(normalized.id)
                    state.events.append(normalized)
                    report.imported += 1
                }
                seenPaths.insert(source.path)
                state.importedLegacy = (state.importedLegacy ?? []) + [source.path]
                report.sources += 1
            }
            return (report, report.sources > 0)
        }
    }

    private func transaction<T>(skipIfMissing: (() -> T?)? = nil,
                                _ change: (inout CalendarFile) throws -> (result: T, changed: Bool)) throws -> T {
        guard lock.lock(before: Date(timeIntervalSinceNow: Thread.isMainThread ? 0.06 : 5)) else {
            throw CalendarStoreError.io("日历存储繁忙，请稍后重试。")
        }
        defer { lock.unlock() }
        var directory = try disk.openDirectory(create: false)
        if directory == nil {
            if let result = skipIfMissing?() { return result }
            directory = try disk.openDirectory(create: true)
        }
        guard let directory else { throw CalendarDisk.writeError }
        defer { _ = close(directory) }
        return try disk.withWriteLock(in: directory) {
            var state = try disk.read(in: directory)
            let outcome = try change(&state)
            if outcome.changed { try disk.write(state, in: directory) }
            return outcome.result
        }
    }

    private static func index(of id: String, owner: String, in events: [CalendarItem]) throws -> Int {
        guard let index = events.firstIndex(where: { $0.id == id }) else { throw CalendarStoreError.notFound }
        guard events[index].owner == owner else { throw CalendarStoreError.notOwner }
        return index
    }

    private static func nextOrder(in events: [CalendarItem]) -> Double {
        (events.lazy.compactMap(\.order).max() ?? Double(events.count)) + 1
    }

    private static func stamp(after previous: String?) -> String {
        let now = CalendarClock.stamp()
        // 时间戳只有毫秒精度；连续编辑或系统时钟回拨时仍须让旧版本失效。
        guard let previous, now <= previous else { return now }
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = parser.date(from: previous), CalendarClock.stamp(date) == previous else { return now }
        return CalendarClock.stamp(date.addingTimeInterval(0.001))
    }
}

private struct LegacyWorkspace: Decodable {
    struct Entry: Decodable {
        let item: CalendarItem?
        init(from decoder: Decoder) { item = try? CalendarItem(from: decoder) }
    }

    let events: [Entry]?

    // 只在目标目录尚不存在时避免为空导入创建目录；其它错误留给实际读盘。
    static func mayExist(_ file: URL) -> Bool {
        guard file.isFileURL else { return true }
        var info = stat()
        return stat(file.standardizedFileURL.path, &info) == 0 || errno != ENOENT
    }

    static func read(_ file: URL) throws -> [Entry]? {
        do {
            guard file.isFileURL else { throw CalendarStoreError.io("旧排期来源不是本机文件。") }
            return try JSONDecoder().decode(Self.self, from: Data(contentsOf: file)).events ?? []
        } catch let error as NSError where error.domain == NSCocoaErrorDomain &&
            (error.code == NSFileReadNoSuchFileError || error.code == NSFileNoSuchFileError) {
            return nil
        } catch {
            throw CalendarStoreError.io("无法读取旧排期文件：\(file.path)")
        }
    }
}
