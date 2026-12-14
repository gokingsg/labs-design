import Foundation

/// 根目录由调用方授权；其下不跟随符号链接（包括悬空链接）。
struct StorePath {
    let root: URL

    init(_ url: URL) throws {
        try Self.checkFileURL(url)
        let clean = url.standardizedFileURL
        if clean.path == "/" {
            root = clean
            return
        }
        // 例如 macOS 的 /var：解析调用方给出的根目录的父路径，但不跟随根目录本身的链接。
        root = clean.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(clean.lastPathComponent).standardizedFileURL
        try checkRoot()
    }

    static func checkFileURL(_ url: URL) throws {
        guard url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost",
              url.path.hasPrefix("/"), !url.path.split(separator: "/").contains(".."), !url.path.contains("\0") else {
            throw outside(url.absoluteString)
        }
    }

    static func outside(_ path: String) -> ProjectStoreError { .init(.outsideRoot, "路径不在允许的目录内：\(path)") }

    func checkRoot() throws {
        let parent = root.deletingLastPathComponent()
        guard parent.resolvingSymlinksInPath().path == parent.path,
              try StoreIO.type(root) != .typeSymbolicLink else { throw Self.outside(root.path) }
    }

    func url(_ path: String) throws -> URL {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.allSatisfy({ !$0.isEmpty && $0 != ".." && $0 != "." && !$0.contains("\0") }) else {
            throw Self.outside(path)
        }
        try checkRoot()
        var result = root
        for part in parts {
            result.appendPathComponent(String(part))
            guard try StoreIO.type(result) != .typeSymbolicLink else { throw Self.outside(result.path) }
        }
        result = result.standardizedFileURL
        guard result.path.hasPrefix(prefix) else { throw Self.outside(path) }
        return result
    }

    private var prefix: String { root.path == "/" ? "/" : root.path + "/" }

    func relative(_ url: URL) throws -> String {
        try Self.checkFileURL(url)
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(prefix), path != root.path else { throw Self.outside(path) }
        let relative = String(path.dropFirst(prefix.count))
        _ = try self.url(relative)
        return relative
    }

    func directory(_ path: String) throws -> URL {
        let result = try url(path)
        try StoreIO.mkdir(result)
        return result
    }

    // 锁住目录本身，避免原子替换 .lock 后有进程仍锁着旧 inode。
    func coordinated<T>(_ body: () throws -> T) throws -> T {
        try checkRoot()
        let fd = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw StoreIO.ioError(root, "无法打开目录") }
        defer { _ = close(fd) }
        // 文件描述符上的 O_NONBLOCK 不限制 flock。只在持有独占锁后执行事务。
        let deadline = ContinuousClock.now + (Thread.isMainThread ? .milliseconds(60) : .seconds(5))
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            if errno == EWOULDBLOCK || errno == EINTR {
                guard ContinuousClock.now < deadline else { throw ProjectStoreError(.locked, "项目正在读写，请稍后重试。") }
                usleep(2_000)
                continue
            }
            throw StoreIO.ioError(root, "无法协调目录访问")
        }
        try checkRoot()
        return try body()
    }
}

extension NSLock {
    func storing<T>(_ body: () throws -> T) throws -> T {
        guard lock(before: Date(timeIntervalSinceNow: Thread.isMainThread ? 0.06 : 5)) else {
            throw ProjectStoreError(.locked, "项目存储繁忙，请稍后重试。")
        }
        defer { unlock() }
        return try body()
    }
}

enum StoreIO {
    static let fm = FileManager.default

    static func ioError(_ url: URL, _ action: String) -> ProjectStoreError { .init(.unreadable, "\(action)：\(url.path)") }

    static func attributes(_ url: URL) throws -> [FileAttributeKey: Any]? {
        do { return try fm.attributesOfItem(atPath: url.path) }
        catch let error as NSError {
            if (error.domain == NSCocoaErrorDomain && [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code)) ||
                (error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT)) { return nil }
            throw ioError(url, "无法读取文件信息")
        }
    }

    static func type(_ url: URL) throws -> FileAttributeType? { try attributes(url)?[.type] as? FileAttributeType }

    static func mkdir(_ url: URL) throws {
        do { try fm.createDirectory(at: url, withIntermediateDirectories: true) }
        catch { throw ioError(url, "无法创建目录") }
    }

    static func children(_ url: URL) throws -> [URL] {
        do { return try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) }
        catch { throw ioError(url, "无法列出目录内容") }
    }

    static func read(_ url: URL) throws -> Data {
        guard try type(url) == .typeRegular else { throw ioError(url, "不是可读取的普通文件") }
        do { return try Data(contentsOf: url) }
        catch { throw ioError(url, "无法读取文件") }
    }

    static func write(_ data: Data, to url: URL) throws {
        do { try data.write(to: url, options: .atomic) }
        catch { throw ioError(url, "无法写入文件") }
    }

    static func move(_ source: URL, to target: URL) throws {
        do { try fm.moveItem(at: source, to: target) }
        catch { throw ioError(source, "无法移动文件到 \(target.path)") }
    }

    static func setModifiedAt(_ date: Date, at url: URL) throws {
        do { try fm.setAttributes([.modificationDate: date], ofItemAtPath: url.path) }
        catch { throw ioError(url, "无法更新文件修改时间") }
    }

    static func remove(_ url: URL) throws {
        do { try fm.removeItem(at: url) }
        catch { throw ioError(url, "无法删除文件") }
    }

    static func decode<T: Decodable>(_ type: T.Type, at url: URL) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            let data = try read(url)
            guard !data.contains(0), String(data: data, encoding: .utf8) != nil else { throw ioError(url, "不是 UTF-8 JSON 文件") }
            return try decoder.decode(type, from: data)
        } catch { throw ioError(url, "无法读取或解析 JSON") }
    }

    static func encode<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data: Data
        do { data = try encoder.encode(value) }
        catch { throw ioError(url, "无法编码 JSON") }
        try write(data, to: url)
    }

    static func readOnly(_ root: URL) -> ProjectStoreError { .init(.locked, "文件夹以只读方式打开：\(root.path)") }
    static func notFound(_ what: String) -> ProjectStoreError { .init(.notFound, "找不到：\(what)") }

    static func validToken(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 95 || $0 == 45 }
    }
}
