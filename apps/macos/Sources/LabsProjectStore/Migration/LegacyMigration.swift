import Foundation

public struct LegacyMigrationSource: Sendable {
    public var dataRoot: URL
    public var webRoots: [URL]

    public init(dataRoot: URL, webRoots: [URL]) {
        self.dataRoot = dataRoot
        self.webRoots = webRoots
    }
}

public struct LegacyMigrationReport: Codable, Equatable, Sendable {
    public var workflowCopied = false
    public var runsImported = 0
    public var outputFiles = 0
    public var assetsImported = 0
    public var skipped: [String] = []
}

public enum LegacyMigration {
    // 与 CanvasProjectFolderBridge.defaultWorkflow 一致，不引入应用层。
    static let defaultWorkflow = "主视觉"
    static let limit = 50_000_000
    private static let logPath = ".labs/migration.json"

    private struct Receipt: Codable {
        let dataRoot: String
        let webRoots: [String]
        let migratedAt: Date
        let report: LegacyMigrationReport
    }

    /// 只扫描旧版目录，不创建或修改项目。各项计数是可迁入的候选数。
    public static func inventory(projectID: String, from source: LegacyMigrationSource) throws -> LegacyMigrationReport {
        var scan = Scan(projectID: projectID, source: source)
        return try scan.run(into: nil)
    }

    public static func lastMigration(in folder: ProjectFolder) throws -> Date? {
        let paths = try StorePath(folder.root)
        return try folder.access {
            let file = try paths.url(logPath)
            guard let data = try read(file) else { return nil }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(Receipt.self, from: data).migratedAt
        }
    }

    /// 复制旧数据，计数只含本次新增项；坏的来源文件汇入 skipped。
    public static func migrate(projectID: String, from source: LegacyMigrationSource, into folder: ProjectFolder) throws -> LegacyMigrationReport {
        guard projectID == folder.manifest.id else {
            throw ProjectStoreError(.notAProject, "目标文件夹的项目 ID 与旧版项目不一致。")
        }
        let paths = try StorePath(folder.root)
        try validateDestination(paths.root, from: source)
        // 迁移之间用 .labs 目录协调，归档与素材方法仍各自获取项目根目录锁。
        // 不重入 ProjectFolder.access，也不阻塞其他项目的迁移。
        let migrationDirectory = try StorePath(paths.url(ProjectLayout.meta))
        return try migrationDirectory.coordinated {
            try folder.access(writing: true) { _ = try paths.url(logPath) }
            var scan = Scan(projectID: projectID, source: source)
            let report = try scan.run(into: folder)
            try folder.access(writing: true) {
                try StoreIO.encode(Receipt(dataRoot: source.dataRoot.path, webRoots: source.webRoots.map(\.path),
                                           migratedAt: Date(), report: report), to: paths.url(logPath))
            }
            return report
        }
    }

    /// 在绑定前检查，不能在旧数据目录里创建迁移目标。
    public static func validateDestination(_ target: URL, from source: LegacyMigrationSource) throws {
        let rhs = try StorePath(target).root.path.precomposedStringWithCanonicalMapping.lowercased()
        for url in [source.dataRoot] + source.webRoots {
            // 仅比较根目录的规范路径；真正读取时仍由 StorePath 拒绝符号链接。
            guard (try? StorePath.checkFileURL(url)) != nil else { continue }
            let lhs = url.standardizedFileURL.resolvingSymlinksInPath().path.precomposedStringWithCanonicalMapping.lowercased()
            if lhs == rhs || rhs.hasPrefix(lhs == "/" ? "/" : lhs + "/") || lhs.hasPrefix(rhs == "/" ? "/" : rhs + "/") {
                throw ProjectStoreError(.outsideRoot, "项目文件夹与旧数据目录不能重叠。")
            }
        }
    }

    static func read(_ file: URL) throws -> Data? {
        guard let attrs = try StoreIO.attributes(file) else { return nil }
        guard attrs[.type] as? FileAttributeType == .typeRegular else { throw StoreIO.ioError(file, "不是普通文件") }
        guard (attrs[.size] as? NSNumber)?.int64Value ?? 0 <= limit else { throw tooLarge(file) }
        do {
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            var data = Data()
            while let chunk = try handle.read(upToCount: min(1_048_576, limit - data.count + 1)), !chunk.isEmpty {
                data.append(chunk)
                guard data.count <= limit else { throw tooLarge(file) }
            }
            return data
        } catch let issue as ProjectStoreError { throw issue }
        catch { throw StoreIO.ioError(file, "无法读取文件") }
    }

    private static func tooLarge(_ file: URL) -> ProjectStoreError {
        .init(.tooLarge, "文件超过 50 MB：\(file.path)")
    }

    static func json(_ data: Data) throws -> Any {
        guard !data.contains(0), String(data: data, encoding: .utf8) != nil,
              let object = try? JSONSerialization.jsonObject(with: data) else { throw invalidJSON }
        return object
    }

    static let invalidJSON = ProjectStoreError(.unreadable, "不是有效的旧版 JSON 数据。")

    static func date(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        return (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text))
            ?? (try? Date.ISO8601FormatStyle().parse(text))
    }
}
