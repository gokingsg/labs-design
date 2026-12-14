import Foundation
import LabsGraphCore

public struct WorkflowEntry: Equatable, Sendable {
    public let name: String
    public let url: URL
    public let modifiedAt: Date
}

/// 实例锁保护 manifest 快照；磁盘事务还经由根目录协调锁串行化。
public final class ProjectFolder: @unchecked Sendable {
    public let root: URL
    public let isReadOnly: Bool
    public let assets: AssetCollection
    private let paths: StorePath
    private let mutex = NSLock()
    private let snapshotLock = NSLock()
    private var snapshot: ProjectManifest
    public var manifest: ProjectManifest { snapshotLock.withLock { snapshot } }

    private init(paths: StorePath, manifest: ProjectManifest) throws {
        self.paths = paths
        root = paths.root
        snapshot = manifest
        isReadOnly = manifest.formatVersion > ProjectLayout.formatVersion
        assets = try AssetCollection(paths: paths, readOnly: isReadOnly, validateRegistry: !isReadOnly)
    }

    public static func create(at url: URL, name: String, brief: String = "", style: String = "editorial",
                              id: String = UUID().uuidString.lowercased(), now: Date = Date()) throws -> ProjectFolder {
        let paths = try StorePath(url)
        if try StoreIO.type(paths.root) == nil { try StoreIO.mkdir(paths.root) }
        let manifest = ProjectManifest(id: id, name: SafeName.sanitize(name), brief: brief, style: style, createdAt: now, updatedAt: now)
        try paths.coordinated {
            guard try StoreIO.children(paths.root).allSatisfy({ $0.lastPathComponent == ".DS_Store" }) else {
                throw ProjectStoreError(.notEmpty, "项目文件夹必须为空：\(paths.root.path)")
            }
            try prepare(paths)
            try StoreIO.encode([AssetRecord](), to: paths.url(ProjectLayout.assetsFile))
            try StoreIO.encode([JSONValue](), to: paths.url(ProjectLayout.runsFile))
            try StoreIO.encode(manifest, to: paths.url(ProjectLayout.projectFile))
        }
        return try ProjectFolder(paths: paths, manifest: manifest)
    }

    public static func open(_ url: URL) throws -> ProjectFolder {
        let paths = try StorePath(url)
        guard try StoreIO.type(paths.root) == .typeDirectory else { throw notAProject(paths.root) }
        let manifest = try paths.coordinated {
            let manifest = try readManifest(paths)
            if manifest.formatVersion <= ProjectLayout.formatVersion {
                do {
                    try ProjectLease.requireWritable(paths)
                    try prepare(paths)
                } catch let error as ProjectStoreError where error.code == .locked {
                    // 另一个写者正在使用时仍能读取，不尝试补建目录。
                }
            }
            return manifest
        }
        return try ProjectFolder(paths: paths, manifest: manifest)
    }

    static func notAProject(_ url: URL) -> ProjectStoreError { .init(.notAProject, "不是有效的项目文件夹：\(url.path)") }

    static func readManifest(_ paths: StorePath) throws -> ProjectManifest {
        let file = try paths.url(ProjectLayout.projectFile)
        guard try StoreIO.type(file) != nil else { throw notAProject(paths.root) }
        return try StoreIO.decode(ProjectManifest.self, at: file)
    }

    static func prepareAssets(_ paths: StorePath) throws {
        for folder in AssetFolder.allCases { _ = try paths.directory(folder.rawValue) }
        _ = try paths.directory(ProjectLayout.meta)
    }

    private static func prepare(_ paths: StorePath) throws {
        for name in [ProjectLayout.workflows, ProjectLayout.outputs, ProjectLayout.exports] {
            let url = try paths.url(name)
            if try StoreIO.type(url) != .typeDirectory { try StoreIO.mkdir(url) }
        }
        try prepareAssets(paths)
    }

    func access<T>(writing: Bool = false, _ body: () throws -> T) throws -> T {
        if writing && isReadOnly { throw StoreIO.readOnly(root) }
        return try mutex.storing {
            try paths.coordinated {
                if writing { try requireWritable(); try ProjectLease.requireWritable(paths) }
                return try body()
            }
        }
    }

    private func requireWritable() throws {
        if isReadOnly { throw StoreIO.readOnly(root) }
        if try Self.readManifest(paths).formatVersion > ProjectLayout.formatVersion { throw StoreIO.readOnly(root) }
    }

    /// 修改闭包在存储锁内执行，请只使用传入的清单，不要重入存储 API。
    public func updateManifest(now: Date = Date(), _ change: (inout ProjectManifest) -> Void) throws {
        try access(writing: true) {
            var next = try Self.readManifest(paths)
            change(&next)
            next.updatedAt = now
            try StoreIO.encode(next, to: paths.url(ProjectLayout.projectFile))
            snapshotLock.withLock { snapshot = next }
        }
    }

    public func acquireLock(now: Date = Date()) throws {
        guard !isReadOnly else { return }
        try access {
            try requireWritable()
            let file = try paths.url(ProjectLayout.lockFile)
            if let current = try ProjectLease.current(at: file) {
                if current.lease.isOurs { return }
                if current.lease.blocksWrite(modifiedAt: current.modifiedAt, now: now) { throw current.lease.conflict }
            }
            let lease = ProjectLease(pid: ProjectLease.process.processIdentifier, host: ProjectLease.process.hostName, startedAt: now)
            try StoreIO.encode(lease, to: file)
            try ProjectLease.setModifiedAt(now, at: file)
        }
    }

    public func refreshLock(now: Date = Date()) throws {
        guard !isReadOnly else { return }
        try access {
            try requireWritable()
            let file = try paths.url(ProjectLayout.lockFile)
            guard let current = try ProjectLease.current(at: file) else {
                throw ProjectStoreError(.locked, "当前进程尚未取得项目锁：\(root.path)")
            }
            guard current.lease.isOurs else { throw current.lease.conflict }
            try ProjectLease.setModifiedAt(now, at: file)
        }
    }

    public func releaseLock() {
        guard !isReadOnly else { return }
        try? access {
            let file = try paths.url(ProjectLayout.lockFile)
            if try ProjectLease.current(at: file)?.lease.isOurs == true { try StoreIO.remove(file) }
        }
    }

    public func makeOutputFolder(startedAt: Date, title: String, mock: Bool) throws -> URL {
        try access(writing: true) {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = .current
            formatter.dateFormat = "yyyy-MM-dd HHmm"
            let base = "\(formatter.string(from: startedAt)) \(SafeName.sanitize(title))"
            let directory = try paths.directory(ProjectLayout.outputs)
            let name = try SafeName.unique(base, ext: "", in: directory, fixedSuffix: mock ? "（模拟）" : "")
            return try paths.directory("\(ProjectLayout.outputs)/\(name)")
        }
    }

    public func writeOutput(_ data: Data, suggestedName: String, mime: String, in folder: URL) throws -> URL {
        try access(writing: true) {
            let path = try paths.relative(folder)
            guard path.hasPrefix(ProjectLayout.outputs + "/") else { throw StorePath.outside(folder.path) }
            let directory = try paths.url(path)
            guard try StoreIO.type(directory) == .typeDirectory else { throw StoreIO.notFound(folder.path) }
            let ext = try SafeName.mediaType(forMIME: mime).fileExtension
            let filename = try SafeName.unique(suggestedName, ext: ext, in: directory)
            let file = try paths.url("\(path)/\(filename)")
            try StoreIO.write(data, to: file)
            return file
        }
    }

    public func readRuns() throws -> [JSONValue] {
        try access {
            let file = try paths.url(ProjectLayout.runsFile)
            return try StoreIO.type(file) == nil ? [] : StoreIO.decode([JSONValue].self, at: file)
        }
    }

    public func writeRuns(_ runs: [JSONValue]) throws {
        try access(writing: true) { try StoreIO.encode(Array(runs.prefix(500)), to: paths.url(ProjectLayout.runsFile)) }
    }

    public func writeHistoryMeta(runID: String, _ meta: JSONValue) throws {
        try access(writing: true) {
            guard StoreIO.validToken(runID) else { throw StorePath.outside(runID) }
            let path = "\(ProjectLayout.history)/\(runID)"
            let file = try paths.url("\(path)/meta.json")
            _ = try paths.directory(path)
            try StoreIO.encode(meta, to: file)
        }
    }

    // MARK: 工作流使用相同的磁盘事务，但不解析调用方传入的内容。

    public func workflows() throws -> [WorkflowEntry] { try access { try listWorkflows() } }

    public func readWorkflow(_ name: String) throws -> Data { try access { try loadWorkflow(name) } }

    public func writeWorkflow(_ name: String, data: Data) throws {
        try access(writing: true) {
            let file = try workflowURL(name)
            if try StoreIO.type(file) == nil, name != SafeName.sanitize(name) || name.utf8.count > 250 {
                throw StoreIO.ioError(file, "新工作流名称不符合文件命名规则，请先分配安全名称")
            }
            _ = try paths.directory(ProjectLayout.workflows)
            try StoreIO.write(data, to: file)
        }
    }

    public func createWorkflow(suggestedName: String, data: Data) throws -> String {
        try access(writing: true) { try createWorkflowFile(suggestedName, data: data) }
    }

    public func renameWorkflow(_ name: String, to newName: String) throws -> String {
        try access(writing: true) {
            let source = try existingWorkflow(name)
            if name == SafeName.sanitize(newName) { return name }
            let target = try availableWorkflow(newName, in: ProjectLayout.workflows)
            try StoreIO.move(source, to: target)
            return target.deletingPathExtension().lastPathComponent
        }
    }

    public func duplicateWorkflow(_ name: String) throws -> String {
        try access(writing: true) { try createWorkflowFile(name, suffix: " 副本", data: loadWorkflow(name)) }
    }

    public func trashWorkflow(_ name: String, now: Date = Date()) throws {
        try access(writing: true) {
            let source = try existingWorkflow(name)
            let target = try availableWorkflow(name, in: "\(ProjectLayout.trash)/workflows")
            try StoreIO.move(source, to: target)
            try StoreIO.setModifiedAt(now, at: target)
        }
    }

    public func workflowsReferencing(_ reference: AssetReference) throws -> [String] {
        try access {
            let text = reference.string
            // JSONEncoder 默认转义斜杠；也识别该合法的 JSON 字符串写法。
            let escaped = text.replacingOccurrences(of: "/", with: "\\/")
            return try listWorkflows().compactMap { entry in
                let data = try StoreIO.read(entry.url)
                let content = String(decoding: data, as: UTF8.self)
                return content.contains(text) || content.contains(escaped) ? entry.name : nil
            }
        }
    }

    private func workflowURL(_ name: String) throws -> URL {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\\"),
              !name.contains(":") else { throw StorePath.outside(name) }
        return try paths.url("\(ProjectLayout.workflows)/\(name).json")
    }

    private func existingWorkflow(_ name: String) throws -> URL {
        let file = try workflowURL(name)
        guard try StoreIO.type(file) == .typeRegular else { throw StoreIO.notFound(file.path) }
        return file
    }

    private func loadWorkflow(_ name: String) throws -> Data { try StoreIO.read(existingWorkflow(name)) }

    private func listWorkflows() throws -> [WorkflowEntry] {
        let directory = try paths.url(ProjectLayout.workflows)
        guard try StoreIO.type(directory) != nil else { return [] }
        return try StoreIO.children(directory).compactMap { child in
            guard child.pathExtension == "json" else { return nil }
            let url = try paths.url("\(ProjectLayout.workflows)/\(child.lastPathComponent)")
            guard let attrs = try StoreIO.attributes(url), attrs[.type] as? FileAttributeType == .typeRegular,
                  let modifiedAt = attrs[.modificationDate] as? Date else { return nil }
            return WorkflowEntry(name: url.deletingPathExtension().lastPathComponent, url: url, modifiedAt: modifiedAt)
        }.sorted { $0.name < $1.name }
    }

    private func availableWorkflow(_ name: String, suffix: String = "", in path: String) throws -> URL {
        let directory = try paths.directory(path)
        let file = try SafeName.unique(name, ext: "json", in: directory, fixedSuffix: suffix)
        return try paths.url("\(path)/\(file)")
    }

    private func createWorkflowFile(_ name: String, suffix: String = "", data: Data) throws -> String {
        let target = try availableWorkflow(name, suffix: suffix, in: ProjectLayout.workflows)
        try StoreIO.write(data, to: target)
        return target.deletingPathExtension().lastPathComponent
    }
}
