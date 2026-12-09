import Foundation

struct ProjectLease: Codable {
    let pid: Int32
    let host: String
    let startedAt: Date

    static let process = ProcessInfo.processInfo

    var isOurs: Bool { host == Self.process.hostName && pid == Self.process.processIdentifier }

    func blocksWrite(modifiedAt: Date, now: Date) -> Bool {
        if host != Self.process.hostName { return now.timeIntervalSince(modifiedAt) < 120 }
        guard !isOurs, pid > 0 else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }

    var conflict: ProjectStoreError {
        .init(.locked, "项目正在由主机「\(host)」使用，开始时间：\(ISO8601DateFormatter().string(from: startedAt))")
    }

    static func current(at url: URL) throws -> (lease: Self, modifiedAt: Date)? {
        guard let attributes = try StoreIO.attributes(url) else { return nil }
        guard let date = attributes[.modificationDate] as? Date else { throw StoreIO.ioError(url, "无法读取锁的修改时间") }
        return (try StoreIO.decode(Self.self, at: url), date)
    }

    static func requireWritable(_ paths: StorePath, now: Date = Date()) throws {
        let url = try paths.url(ProjectLayout.lockFile)
        if let current = try current(at: url), current.lease.blocksWrite(modifiedAt: current.modifiedAt, now: now) {
            throw current.lease.conflict
        }
    }

    static func setModifiedAt(_ date: Date, at url: URL) throws {
        do { try StoreIO.fm.setAttributes([.modificationDate: date], ofItemAtPath: url.path) }
        catch { throw StoreIO.ioError(url, "无法刷新项目锁") }
    }
}
