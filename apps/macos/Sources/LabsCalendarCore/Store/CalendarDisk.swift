import Foundation

struct CalendarFile: Codable {
    var version = 1
    var events: [CalendarItem] = []
    var importedLegacy: [String]? = []
}

struct CalendarDisk: Sendable {
    static let fileName = "events.json"
    static let readError = CalendarStoreError.io("日历文件无法读取，已保留原文件。")
    static let writeError = CalendarStoreError.io("无法写入日历文件，已保留原文件。")
    private static let directoryError = CalendarStoreError.io("无法打开日历目录。")
    private static let lockError = CalendarStoreError.io("无法锁定日历文件以进行写入。")

    let root: URL

    func openDirectory(create: Bool) throws -> Int32? {
        guard root.isFileURL, root.host == nil || root.host == "" || root.host == "localhost",
              root.path.hasPrefix("/"), !root.path.contains("\0") else { throw Self.directoryError }
        let path = root.appendingPathComponent("calendar", isDirectory: true).path
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        let existing = open(path, flags)
        if existing >= 0 { return existing }
        guard errno == ENOENT else { throw Self.directoryError }
        guard create else { return nil }
        do { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
        catch { throw Self.directoryError }
        // 不用递归创建 calendar，避免接受已存在的符号链接。
        guard mkdir(path, 0o700) == 0 || errno == EEXIST else { throw Self.directoryError }
        let directory = open(path, flags)
        guard directory >= 0 else { throw Self.directoryError }
        return directory
    }

    func withWriteLock<T>(in directory: Int32, _ body: () throws -> T) throws -> T {
        let fd = try Self.openLock(in: directory)
        defer { _ = close(fd) }
        guard Self.isRegular(fd) else { throw Self.lockError }
        // .lock 不删除、不替换，所有写入者锁住同一个 inode。
        // 文件描述符上的 O_NONBLOCK 不限制 flock。只在持有独占锁后执行事务。
        let deadline = ContinuousClock.now + (Thread.isMainThread ? .milliseconds(60) : .seconds(5))
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            if errno == EWOULDBLOCK || errno == EINTR {
                guard ContinuousClock.now < deadline else { throw Self.lockError }
                usleep(2_000)
                continue
            }
            throw Self.lockError
        }
        return try body()
    }

    private static func openLock(in directory: Int32) throws -> Int32 {
        let flags = O_RDWR | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC
        while true {
            let existing = openat(directory, ".lock", flags)
            if existing >= 0 { return existing }
            if errno == EINTR { continue }
            guard errno == ENOENT else { throw Self.lockError }
            // 两个写入者首次抢建时，失败的一方重开已创建的锁文件。
            let created = openat(directory, ".lock", flags | O_CREAT | O_EXCL, 0o600)
            if created >= 0 { return created }
            guard errno == EEXIST || errno == EINTR else { throw Self.lockError }
        }
    }

    func read(in directory: Int32) throws -> CalendarFile {
        let fd = openat(directory, Self.fileName, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if fd < 0 {
            if errno == ENOENT { return CalendarFile() }
            throw Self.readError
        }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            guard Self.isRegular(fd), let data = try file.readToEnd() else { throw Self.readError }
            var state = try JSONDecoder().decode(CalendarFile.self, from: data)
            guard state.version == 1 else { throw Self.readError }
            state.importedLegacy = state.importedLegacy ?? []
            return state
        } catch { throw Self.readError }
    }

    func write(_ state: CalendarFile, in directory: Int32) throws {
        // 临时文件与目标在同一已打开的目录；renameat 是原子替换，不会跟随目标链接。
        let data: Data
        do { data = try JSONEncoder().encode(state) }
        catch { throw Self.writeError }
        let temp = ".events-\(UUID().uuidString).tmp"
        let fd = openat(directory, temp, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Self.writeError }
        defer { _ = unlinkat(directory, temp, 0) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            try file.write(contentsOf: data)
            try file.close()
        } catch { throw Self.writeError }
        var info = stat()
        if fstatat(directory, Self.fileName, &info, AT_SYMLINK_NOFOLLOW) == 0 {
            guard (info.st_mode & S_IFMT) == S_IFREG else { throw Self.readError }
        } else if errno != ENOENT { throw Self.readError }
        guard renameat(directory, temp, directory, Self.fileName) == 0 else { throw Self.writeError }
    }

    private static func isRegular(_ fd: Int32) -> Bool {
        var info = stat()
        return fstat(fd, &info) == 0 && (info.st_mode & S_IFMT) == S_IFREG
    }
}
