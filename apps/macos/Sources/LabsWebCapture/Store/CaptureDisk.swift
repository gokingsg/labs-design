import Darwin
import Foundation

/// 只操作调用方授权的根目录；沿用项目存储对根目录父路径的规范化规则。
struct CaptureDisk {
    static let unsafePath = CaptureError.io("抓取路径无效，或包含符号链接。")
    static let missingFolder = CaptureError.io("找不到抓取文件夹。")
    static let invalidProject = CaptureError.io("不是有效的项目文件夹。")
    static let readOnlyProject = CaptureError.io("项目文件夹为只读，无法保存抓取。")

    let root: URL
    let project: Bool
    let writable: Bool

    init(_ location: CaptureLocation) throws {
        let supplied: URL
        switch location {
        case .project(let url): supplied = url; project = true
        case .unassigned(let url): supplied = url; project = false
        }
        guard supplied.isFileURL, [nil, "", "localhost"].contains(supplied.host),
              supplied.path.hasPrefix("/"), !supplied.path.split(separator: "/").contains(".."),
              !supplied.path.contains("\0") else { throw project ? Self.invalidProject : Self.unsafePath }
        let clean = supplied.standardizedFileURL
        root = clean.path == "/" ? clean : clean.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(clean.lastPathComponent, isDirectory: true)
        if project {
            struct Version: Decodable { let formatVersion: Int }
            guard (try? Self.kind(root)) == S_IFDIR,
                  let file = try? Self.child("project.json", of: Self.child(".labs", of: root)),
                  let data = try? Self.read(file),
                  let version = try? JSONDecoder().decode(Version.self, from: data), version.formatVersion >= 1
            else { throw Self.invalidProject }
            writable = version.formatVersion == 1
        } else {
            if let kind = try Self.kind(root), kind != S_IFDIR { throw Self.unsafePath }
            writable = true
        }
    }

    var folderRoot: URL {
        get throws { try Self.child(project ? CaptureLayout.projectFolder : CaptureLayout.unassignedFolder, of: root) }
    }

    var indexParent: URL {
        get throws { try project ? Self.child(".labs", of: root) : folderRoot }
    }

    var index: URL {
        get throws {
            let name = project ? (CaptureLayout.projectIndex as NSString).lastPathComponent : CaptureLayout.unassignedIndex
            return try Self.child(name, of: indexParent)
        }
    }

    func prepare() throws {
        if !project, try Self.kind(root) == nil {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        }
        try Self.makeDirectory(folderRoot)
    }

    func withIndexLock<T>(_ body: () throws -> T) throws -> T {
        let path = try Self.child(".captures.lock", of: indexParent)
        let error = CaptureError.io("无法锁定抓取索引。")
        let flags = O_RDWR | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC
        var fd: Int32
        repeat { fd = open(path.path, flags, 0o600) } while fd < 0 && errno == EINTR
        guard fd >= 0 else { throw error }
        // 锁文件不可替换或删除；所有进程协调的是同一个 inode。
        defer { _ = close(fd) }
        guard Self.isRegular(fd) else { throw error }
        // 文件描述符上的 O_NONBLOCK 不限制 flock。只在持有独占锁后执行事务。
        let deadline = ContinuousClock.now + (Thread.isMainThread ? .milliseconds(60) : .seconds(5))
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            if errno == EWOULDBLOCK || errno == EINTR {
                guard ContinuousClock.now < deadline else { throw error }
                usleep(2_000)
                continue
            }
            throw error
        }
        return try body()
    }

    func folder(for record: CaptureRecord) throws -> URL {
        guard Self.isCaptureFolder(record.folder) else { throw Self.unsafePath }
        let folder = try Self.child(record.folder, of: folderRoot)
        guard try Self.kind(folder) == S_IFDIR else { throw Self.missingFolder }
        return folder
    }

    static func isCaptureFolder(_ name: String) -> Bool {
        isName(name) && !name.hasPrefix(".capture-")
    }

    private static func isName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && name.utf8.count <= 255 &&
            !name.contains("/") && !name.contains("\\") && !name.contains("\0")
    }

    static func child(_ name: String, of parent: URL) throws -> URL {
        guard isName(name) else { throw unsafePath }
        for url in [parent, parent.appendingPathComponent(name)] {
            if try kind(url) == S_IFLNK { throw unsafePath }
        }
        return parent.appendingPathComponent(name)
    }

    static func kind(_ url: URL) throws -> mode_t? {
        var info = stat()
        if lstat(url.path, &info) == 0 { return info.st_mode & S_IFMT }
        if errno == ENOENT { return nil }
        throw CaptureError.io("无法检查抓取路径：\(url.lastPathComponent)。")
    }

    static func makeStagingDirectory(in root: URL) throws -> URL {
        let url = root.appendingPathComponent(".capture-\(UUID().uuidString)", isDirectory: true)
        guard mkdir(url.path, 0o700) == 0 else { throw CaptureError.io("无法创建抓取暂存目录。") }
        return url
    }

    static func makeDirectory(_ url: URL) throws {
        if mkdir(url.path, 0o700) != 0 {
            guard errno == EEXIST, try kind(url) == S_IFDIR else {
                throw CaptureError.io("无法创建抓取目录：\(url.lastPathComponent)。")
            }
        }
    }

    static func unique(_ base: String, in parent: URL, ending: String = "") throws -> URL {
        var number = 1
        while true {
            let suffix = ending + (number == 1 ? "" : "-\(number)")
            var remaining = 255 - suffix.utf8.count
            let prefix = base.prefix { character in
                remaining -= String(character).utf8.count
                return remaining >= 0
            }
            let url = parent.appendingPathComponent(String(prefix) + suffix)
            // 包括悬空链接在内的已有条目均占用名称，不读取其目标。
            if try kind(url) == nil { return url }
            number += 1
        }
    }

    static func move(_ source: URL, to target: URL) throws {
        // 同一卷内整体改名，不覆盖并发出现的目标。
        guard renamex_np(source.path, target.path, UInt32(RENAME_EXCL)) == 0 else {
            throw CaptureError.io("无法移动抓取文件：\(source.lastPathComponent)。")
        }
    }

    static func read(_ url: URL) throws -> Data {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        let error = CaptureError.io("无法读取抓取文件：\(url.lastPathComponent)。")
        guard fd >= 0 else { throw error }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        guard isRegular(fd) else { throw error }
        do { return try file.readToEnd() ?? Data() }
        catch { throw error }
    }

    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do { return try encoder.encode(value) }
        catch { throw CaptureError.io("无法编码抓取记录。") }
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: data)
    }

    static func readManifest(in folder: URL) throws -> CaptureManifest {
        let data = try read(child(CaptureLayout.manifestFile, of: folder))
        do { return try decode(CaptureManifest.self, from: data) }
        catch { throw CaptureError.io("无法解析抓取清单。") }
    }

    private static func isRegular(_ fd: Int32) -> Bool {
        var info = stat()
        return fstat(fd, &info) == 0 && (info.st_mode & S_IFMT) == S_IFREG
    }
}
