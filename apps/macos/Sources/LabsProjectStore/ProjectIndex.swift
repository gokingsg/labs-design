import Foundation

/// 索引不缓存；实例锁与索引所在目录的协调锁串行化所有读改写，因此可安全跨线程使用。
public final class ProjectIndex: @unchecked Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var bookmark: Data
        public var lastPath: String
        public var lastOpenedAt: Date

        public init(id: String, name: String, bookmark: Data, lastPath: String, lastOpenedAt: Date) {
            self.id = id
            self.name = name
            self.bookmark = bookmark
            self.lastPath = lastPath
            self.lastOpenedAt = lastOpenedAt
        }
    }

    public enum Resolution: Equatable, Sendable { case found(URL), moved(URL), missing }

    private let paths: StorePath
    private let filename: String
    private let mutex = NSLock()

    public init(file: URL) throws {
        try StorePath.checkFileURL(file)
        filename = file.lastPathComponent
        paths = try StorePath(file.deletingLastPathComponent())
        _ = try entries()
    }

    public func entries() throws -> [Entry] {
        try access { try load().sorted {
            $0.lastOpenedAt == $1.lastOpenedAt ? $0.id < $1.id : $0.lastOpenedAt > $1.lastOpenedAt
        } }
    }

    public func add(_ folder: ProjectFolder, now: Date = Date()) throws {
        let manifest = folder.manifest
        try access(creatingParent: true) {
            var entries = try load()
            let entry = Entry(id: manifest.id, name: manifest.name, bookmark: try bookmark(folder.root),
                              lastPath: folder.root.path, lastOpenedAt: now)
            if let index = entries.firstIndex(where: { $0.id == entry.id }) { entries[index] = entry }
            else { entries.append(entry) }
            try persist(entries)
        }
    }

    public func remove(id: String) throws {
        try access {
            let entries = try load()
            let remaining = entries.filter { $0.id != id }
            if remaining.count != entries.count { try persist(remaining) }
        }
    }

    public func resolve(id: String) throws -> Resolution {
        try access {
            var entries = try load()
            guard let index = entries.firstIndex(where: { $0.id == id }) else { return .missing }
            let entry = entries[index]
            var stale = false
            if let resolved = try? URL(resolvingBookmarkData: entry.bookmark, options: [.withoutUI, .withoutMounting],
                                       relativeTo: nil, bookmarkDataIsStale: &stale),
               let url = matching(resolved, id: id) {
                if stale || url.path != entry.lastPath {
                    entries[index].lastPath = url.path
                    entries[index].bookmark = try bookmark(url)
                    try persist(entries)
                    return .moved(url)
                }
                return .found(url)
            }
            if entry.lastPath.hasPrefix("/"), let url = matching(URL(fileURLWithPath: entry.lastPath), id: id) {
                let replacement = try bookmark(url)
                entries[index].bookmark = replacement
                entries[index].lastPath = url.path
                try persist(entries)
                return stale || url.path != entry.lastPath ? .moved(url) : .found(url)
            }
            return .missing
        }
    }

    public func relocate(id: String, to url: URL) throws {
        let paths = try StorePath(url)
        let manifest = try ProjectFolder.readManifest(paths)
        guard manifest.id == id else { throw ProjectFolder.notAProject(url) }
        try change(id) {
            $0.bookmark = try bookmark(paths.root)
            $0.lastPath = paths.root.path
            $0.name = manifest.name
        }
    }

    public func touch(id: String, now: Date = Date()) throws { try change(id) { $0.lastOpenedAt = now } }

    private func access<T>(creatingParent: Bool = false, _ body: () throws -> T) throws -> T {
        try mutex.storing {
            try paths.checkRoot()
            if try StoreIO.type(paths.root) == nil {
                if creatingParent { try StoreIO.mkdir(paths.root) }
                else { return try body() }
            }
            return try paths.coordinated(body)
        }
    }

    private func matching(_ url: URL, id: String) -> URL? {
        guard let paths = try? StorePath(url), let manifest = try? ProjectFolder.readManifest(paths), manifest.id == id else { return nil }
        return URL(fileURLWithPath: paths.root.path, isDirectory: true)
    }

    private func bookmark(_ url: URL) throws -> Data {
        do { return try url.bookmarkData() }
        catch { throw StoreIO.ioError(url, "无法创建文件夹书签") }
    }

    private func load() throws -> [Entry] {
        let file = try paths.url(filename)
        return try StoreIO.type(file) == nil ? [] : StoreIO.decode([Entry].self, at: file)
    }

    private func persist(_ entries: [Entry]) throws { try StoreIO.encode(entries, to: paths.url(filename)) }

    private func change(_ id: String, _ body: (inout Entry) throws -> Void) throws {
        try access {
            var entries = try load()
            guard let index = entries.firstIndex(where: { $0.id == id }) else { throw StoreIO.notFound(id) }
            try body(&entries[index])
            try persist(entries)
        }
    }
}
