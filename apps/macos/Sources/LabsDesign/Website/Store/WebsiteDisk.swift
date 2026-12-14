import Darwin
import Foundation
import LabsProjectStore
import LabsWebsiteCore

/// 网站存储只使用项目内的相对路径。路径检查沿用 ProjectStore/StoreIO.swift 的规则：
/// 允许调用方的根目录父路径有别名，根目录本身与其下各级不跟随符号链接。
struct WebsiteDisk {
    static let draft = ".labs/website.json"
    static let backup = draft + ".bak"
    static let versions = ".labs/website-versions.json"
    static let exports = ".labs/website-exports.json"
    static let renders = ProjectLayout.outputs + "/网站"
    static let readOnly = WebsiteError("项目以只读方式打开，无法修改网站。")
    static let unsafePath = WebsiteError("网站文件路径不在允许的项目目录内。")

    let root: URL
    private let projectWritable: Bool

    init(root: URL, writable: Bool) throws {
        guard Self.isLocalFile(root) else { throw Self.unsafePath }
        let clean = root.standardizedFileURL
        guard clean.path != "/" else { throw Self.unsafePath }
        self.root = clean.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(clean.lastPathComponent, isDirectory: true)
        projectWritable = writable
    }

    private static func isLocalFile(_ url: URL) -> Bool {
        url.isFileURL && (url.host == nil || url.host == "" || url.host == "localhost") && url.path.hasPrefix("/") &&
            !url.path.split(separator: "/").contains("..") && !url.path.contains("\0")
    }

    static func matches(_ supplied: URL, _ expected: URL) -> Bool {
        isLocalFile(supplied) && supplied.standardizedFileURL.path == expected.path
    }

    func url(_ path: String) throws -> URL {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\0") && !$0.contains("\\") }),
              try Self.kind(root) == S_IFDIR else { throw Self.unsafePath }
        var result = root
        for part in parts {
            result = result.appendingPathComponent(String(part))
            guard try Self.kind(result) != S_IFLNK else { throw Self.unsafePath }
        }
        return result
    }

    static func kind(_ url: URL) throws -> mode_t? {
        var info = stat()
        if lstat(url.path, &info) == 0 { return info.st_mode & S_IFMT }
        if errno == ENOENT { return nil }
        throw WebsiteError("无法检查网站文件路径：\(url.lastPathComponent)。")
    }

    static func read(_ url: URL) throws -> Data {
        guard try kind(url) == S_IFREG else { throw WebsiteError("网站存储文件不是普通文件：\(url.lastPathComponent)。") }
        return try Data(contentsOf: url)
    }

    func children(_ path: String) throws -> [URL] {
        let directory = try url(path)
        guard let kind = try Self.kind(directory) else { return [] }
        guard kind == S_IFDIR else { throw Self.unsafePath }
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    }

    private struct ProjectHeader: Decodable { let formatVersion: Int }

    private func canWrite() throws -> Bool {
        guard projectWritable else { return false }
        let header = try WebsiteJSON.decoder().decode(ProjectHeader.self, from: Self.read(url(ProjectLayout.projectFile)))
        return header.formatVersion <= ProjectLayout.formatVersion
    }

    func coordinated<T>(writing: Bool, _ body: (Bool) throws -> T) throws -> T {
        let meta = try url(ProjectLayout.meta)
        let lockURL = try url(ProjectLayout.meta + "/.website.lock")
        // 首次访问（包括无锁文件的只读磁盘）用元数据目录协调；不删除或替换锁文件。
        return try Self.withLock(at: meta, flags: O_RDONLY | O_DIRECTORY) {
            let writable = try canWrite()
            guard writable || !writing else { throw Self.readOnly }
            switch try Self.kind(lockURL) {
            case nil where !writable: return try body(false)
            case nil, S_IFREG:
                return try Self.withLock(at: lockURL, flags: writable ? O_RDONLY | O_CREAT : O_RDONLY) {
                    try body(writable)
                }
            default: throw Self.unsafePath
            }
        }
    }

    private static func withLock<T>(at url: URL, flags: Int32, _ body: () throws -> T) throws -> T {
        let fd = open(url.path, flags | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, mode_t(0o600))
        guard fd >= 0 else { throw WebsiteError("无法打开网站存储锁。") }
        defer { _ = close(fd) }
        // 文件描述符上的 O_NONBLOCK 不限制 flock。只在持有独占锁后执行事务。
        let deadline = ContinuousClock.now + (Thread.isMainThread ? .milliseconds(60) : .seconds(5))
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            if errno == EWOULDBLOCK || errno == EINTR {
                guard ContinuousClock.now < deadline else { throw WebsiteError("网站文件正在读写，请稍后重试。") }
                usleep(2_000)
                continue
            }
            throw WebsiteError("无法锁定网站存储。")
        }
        return try body()
    }
}
