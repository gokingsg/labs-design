import Foundation

/// 可丢弃的 Google 日历缓存。调用方在后台执行文件操作。
public struct GoogleCalendarCache: Sendable {
    public struct Calendar: Codable, Identifiable, Equatable, Sendable {
        public let id: String
        public let summary: String
        public let primary: Bool
        public var selected: Bool

        public init(id: String, summary: String, primary: Bool, selected: Bool) {
            self.id = id; self.summary = summary; self.primary = primary; self.selected = selected
        }
    }

    public struct Snapshot: Codable, Equatable, Sendable {
        public private(set) var version = 1
        public var syncedAt: String?
        public var calendars: [Calendar]
        public var events: [ExternalCalendarEvent]

        public init(syncedAt: String? = nil, calendars: [Calendar] = [], events: [ExternalCalendarEvent] = []) {
            self.syncedAt = syncedAt; self.calendars = calendars; self.events = events
        }

        public var visibleEvents: [ExternalCalendarEvent] {
            let selected = Set(calendars.filter(\.selected).map(\.id))
            return events.filter { selected.contains($0.calendarId) && $0.isVisibleByDefault }
        }

        public mutating func select(_ calendars: [Calendar]) {
            self.calendars = calendars
            let selected = Set(calendars.filter(\.selected).map(\.id))
            events.removeAll { !selected.contains($0.calendarId) }
        }

        /// 窗口左闭右开；跨边界且与窗口相交的旧条目也由本次结果覆盖。
        public mutating func merge(_ incoming: [ExternalCalendarEvent], calendars: [Calendar],
                                   window: Range<CalendarDay>, syncedAt: Date) {
            select(calendars)
            func overlaps(_ event: ExternalCalendarEvent) -> Bool {
                guard !window.isEmpty, let start = event.startDay, let end = event.endDay, start <= end else { return false }
                return start < window.upperBound && end >= window.lowerBound
            }
            let selected = Set(calendars.filter(\.selected).map(\.id))
            var byID: [String: ExternalCalendarEvent] = [:]
            for event in events where !overlaps(event) { byID[event.id] = event }
            for event in incoming where selected.contains(event.calendarId) && overlaps(event) { byID[event.id] = event }
            events = byID.values.sorted { ($0.startDate, $0.fromTime, $0.id) < ($1.startDate, $1.fromTime, $1.id) }
            self.syncedAt = CalendarClock.stamp(syncedAt)
        }
    }

    private static let name = "google-cache.json"
    private static let writeError = CalendarStoreError.io("无法保存 Google 日历缓存。")
    private let disk: CalendarDisk

    public init(root: URL) { disk = CalendarDisk(root: root) }

    public func load() throws -> Snapshot {
        guard let directory = try disk.openDirectory(create: false) else { return Snapshot() }
        defer { _ = close(directory) }
        return read(in: directory)
    }

    @discardableResult
    public func update(_ change: (inout Snapshot) throws -> Void) throws -> Snapshot {
        guard let directory = try disk.openDirectory(create: true) else { throw Self.writeError }
        defer { _ = close(directory) }
        return try disk.withWriteLock(in: directory) {
            var snapshot = read(in: directory)
            try change(&snapshot)
            try write(snapshot, in: directory)
            return snapshot
        }
    }

    private func read(in directory: Int32) -> Snapshot {
        let fd = openat(directory, Self.name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return Snapshot() }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              let data = try? file.readToEnd(), let value = try? JSONDecoder().decode(Snapshot.self, from: data),
              value.version == 1 else { return Snapshot() }
        return value
    }

    private func write(_ snapshot: Snapshot, in directory: Int32) throws {
        let temp = ".google-cache-\(UUID().uuidString).tmp"
        let fd = openat(directory, temp, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Self.writeError }
        defer { _ = unlinkat(directory, temp, 0) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            try file.write(contentsOf: JSONEncoder().encode(snapshot))
            try file.close()
        } catch { throw Self.writeError }
        guard renameat(directory, temp, directory, Self.name) == 0 else { throw Self.writeError }
    }
}
