import Darwin
import Foundation

/// 逐段打开目录，不跟随符号链接；校验与读取使用同一文件描述符。
struct WebsiteLocalFiles {
    let root: URL

    static func components(_ path: String) -> [String]? {
        let parts = path.components(separatedBy: "/")
        guard !path.contains("\\"), !path.contains("\0"),
              parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { return nil }
        return parts
    }

    func read(_ path: String) throws -> Data {
        let fd = try openFile(path)
        return try FileHandle(fileDescriptor: fd, closeOnDealloc: true).readToEnd() ?? Data()
    }

    func contains(_ path: String) -> Bool {
        guard let fd = try? openFile(path) else { return false }
        close(fd)
        return true
    }

    private func openFile(_ path: String) throws -> Int32 {
        let failure = WebsiteError("无法读取站点文件：\(path)")
        guard let parts = Self.components(path), let name = parts.last else { throw failure }
        // 从文件系统根开始，不允许原有项目子目录中的链接绕过边界。规范化入口由调用方完成。
        var folder = open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard folder >= 0 else { throw failure }
        defer { close(folder) }
        for part in root.path.split(separator: "/").map(String.init) + parts.dropLast() {
            let next = openat(folder, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard next >= 0 else { throw failure }
            close(folder)
            folder = next
        }
        let fd = openat(folder, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw failure }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            close(fd)
            throw failure
        }
        return fd
    }
}
