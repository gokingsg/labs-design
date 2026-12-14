import Foundation
import ImageIO
import LabsProjectStore
import UniformTypeIdentifiers

/// 应用里唯一的项目与素材入口（docs/20）：项目索引、公共素材库、统一保存。
/// 各页面只通过它访问 LabsProjectStore；真实路径只在 `Locations.live` 出现，测试一律传临时目录。
@MainActor
final class ProjectLibrary: ObservableObject {
    struct Locations: Equatable {
        var index: URL            // <数据目录>/project-index.json
        var library: URL          // <数据目录>/library/
        var defaultParent: URL    // 新建项目的默认上级目录

        /// 测试进程里为 nil：不得读写真实的 ~/Documents 与数据目录。
        static var live: Locations? {
            guard !CanvasDataDirectory.isTesting, let data = CanvasDataDirectory.live,
                  let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
            return .init(index: data.appendingPathComponent("project-index.json"),
                         library: data.appendingPathComponent("library", isDirectory: true),
                         defaultParent: documents.appendingPathComponent("Labs Design", isDirectory: true))
        }

        static func scratch(_ root: URL) -> Locations {
            .init(index: root.appendingPathComponent("data/project-index.json"),
                  library: root.appendingPathComponent("data/library", isDirectory: true),
                  defaultParent: root.appendingPathComponent("Documents/Labs Design", isDirectory: true))
        }
    }

    struct Item: Identifiable, Equatable {
        enum Status: Equatable { case available, readOnly, missing }
        var id: String
        var name: String
        var root: URL?
        var status: Status
        var lastOpenedAt: Date
        var manifest: ProjectManifest?
    }

    let locations: Locations?
    @Published private(set) var items: [Item] = []
    /// 读取索引失败等全局问题（中文）。
    @Published private(set) var problem: String?
    /// 任一集合的素材变化后递增，列表页据此重读。
    @Published private(set) var assetRevision = 0

    private let index: ProjectIndex?
    private let saver: LocalAssetSaver?
    private var folders: [String: ProjectFolder] = [:]

    var isAvailable: Bool { saver != nil }

    init(locations: Locations? = .live) {
        self.locations = locations
        var index: ProjectIndex?
        if let locations {
            do {
                try FileManager.default.createDirectory(at: locations.index.deletingLastPathComponent(), withIntermediateDirectories: true)
                index = try ProjectIndex(file: locations.index)
            } catch { problem = "无法读取项目索引：\(error.localizedDescription)" }
        }
        self.index = index
        saver = index.flatMap { index in locations.map { LocalAssetSaver(index: index, libraryRoot: $0.library) } }
        reload()
    }

    func reload() {
        guard let index else { items = []; return }
        do {
            let entries = try index.entries()
            let ids = Set(entries.map(\.id))
            folders = folders.filter { id, _ in ids.contains(id) }
            items = entries.map { entry in
                switch try? index.resolve(id: entry.id) {
                case .found(let url)?, .moved(let url)?:
                    let folder = try? folders[entry.id] ?? ProjectFolder.open(url)
                    if let folder { folders[entry.id] = folder }
                    return Item(id: entry.id, name: folder?.manifest.name ?? entry.name, root: url,
                                status: folder == nil ? .missing : folder!.isReadOnly ? .readOnly : .available,
                                lastOpenedAt: entry.lastOpenedAt, manifest: folder?.manifest)
                default:
                    folders[entry.id] = nil
                    return Item(id: entry.id, name: entry.name, root: nil, status: .missing, lastOpenedAt: entry.lastOpenedAt)
                }
            }
            problem = nil
        } catch { problem = "无法读取项目索引：\(error.localizedDescription)" }
    }

    // MARK: 项目

    /// 新建项目的建议位置：默认上级目录下以项目名命名，重名加序号。
    func suggestedFolder(for name: String) -> URL? {
        guard let parent = locations?.defaultParent else { return nil }
        let base = SafeName.sanitize(name)
        let fm = FileManager.default
        guard fm.fileExists(atPath: parent.path) else { return parent.appendingPathComponent(base, isDirectory: true) }
        return parent.appendingPathComponent((try? SafeName.unique(base, ext: "", in: parent)) ?? base, isDirectory: true)
    }

    @discardableResult
    /// `id` 只在给旧项目绑定文件夹时传入（沿用原 ID）；新项目自动生成。
    func create(name: String, brief: String = "", style: String = "editorial", at url: URL? = nil,
                id: String = UUID().uuidString.lowercased()) throws -> ProjectFolder {
        guard let index, let target = url ?? suggestedFolder(for: name) else { throw Self.unavailable }
        let folder = try ProjectFolder.create(at: target, name: name, brief: brief, style: style, id: id)
        try index.add(folder)
        folders[folder.manifest.id] = folder
        reload()
        return folder
    }

    /// 打开已有项目文件夹（迁移、别人拷来的项目）。
    @discardableResult
    func open(folder url: URL) throws -> ProjectFolder {
        guard let index else { throw Self.unavailable }
        let folder = try ProjectFolder.open(url)
        try index.add(folder)
        folders[folder.manifest.id] = folder
        reload()
        return folder
    }

    func relocate(id: String, to url: URL) throws {
        guard let index else { throw Self.unavailable }
        try index.relocate(id: id, to: url)
        folders[id] = nil
        reload()
    }

    /// 只从列表移除，不动文件夹。
    func remove(id: String) throws {
        guard let index else { throw Self.unavailable }
        try index.remove(id: id)
        folders[id] = nil
        reload()
    }

    func touch(id: String) { try? index?.touch(id: id); reload() }

    func folder(_ id: String) throws -> ProjectFolder {
        if let folder = folders[id] { return folder }
        reload()
        if let folder = folders[id] { return folder }
        let name = items.first { $0.id == id }?.name ?? id
        throw ProjectStoreError(.missingFolder, "找不到项目「\(name)」的文件夹，请重新定位")
    }

    // MARK: 素材

    func collection(_ destination: AssetDestination) throws -> AssetCollection {
        guard let saver else { throw Self.unavailable }
        if case .project(let id) = destination { return try folder(id).assets }
        return try saver.collection(for: .library)
    }

    // 以下三个方法的文件读写与图片解码都在后台执行，只有结果回到主线程（A4 核对指出）。

    func save(_ draft: AssetDraft, to destination: AssetDestination) async throws -> AssetSaveResult {
        guard let saver else { throw Self.unavailable }
        let result = try await Task.detached(priority: .userInitiated) { try await saver.save(draft, to: destination) }.value
        assetRevision += 1
        return result
    }

    func resolve(_ reference: AssetReference) async throws -> (record: AssetRecord, url: URL) {
        guard let saver else { throw Self.unavailable }
        let resolved = try await Task.detached(priority: .userInitiated) { () -> Resolved in
            let value = try saver.resolve(reference)
            return Resolved(record: value.record, url: value.url)
        }.value
        return (resolved.record, resolved.url)
    }

    func importReference(_ reference: AssetReference, into projectID: String) async throws -> AssetSaveResult {
        guard let saver else { throw Self.unavailable }
        let result = try await Task.detached(priority: .userInitiated) { try saver.importReference(reference, into: projectID) }.value
        assetRevision += 1
        return result
    }

    /// 给画布后台任务使用；只捕获线程安全的存储，不访问页面状态。
    nonisolated var assetResolver: (dataURL: @Sendable (String) throws -> String,
                                   fileURL: @Sendable (String) throws -> URL)? {
        guard let saver else { return nil }
        return ({ try Self.assetDataURL($0, saver: saver) },
                { try Self.resolveImage($0, saver: saver).url })
    }

    nonisolated private static func assetDataURL(_ reference: String, saver: LocalAssetSaver) throws -> String {
        let (record, url) = try resolveImage(reference, saver: saver)
        let limit = 15_000_000
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var data = Data()
        while data.count <= limit,
              let chunk = try file.read(upToCount: min(1_048_576, limit + 1 - data.count)), !chunk.isEmpty {
            data.append(chunk)
        }
        guard !data.isEmpty, data.count <= limit else {
            throw CanvasFileError("项目素材文件缺失或大小不受支持。")
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let type = CGImageSourceGetType(source), let mime = UTType(type as String)?.preferredMIMEType,
              mime.hasPrefix("image/"), mime == record.mime else {
            throw CanvasFileError("项目素材不是有效的图片。")
        }
        return "data:\(mime);base64,\(data.base64EncodedString())"
    }

    nonisolated private static func resolveImage(_ value: String, saver: LocalAssetSaver) throws -> (record: AssetRecord, url: URL) {
        guard let reference = AssetReference(value) else { throw CanvasFileError("无法识别素材引用格式") }
        let asset = try saver.resolve(reference)
        guard asset.record.trashedAt == nil else { throw CanvasFileError("素材已移入废纸篓") }
        guard asset.record.kind == .image else { throw CanvasFileError("项目素材不是有效的图片") }
        return asset
    }

    private struct Resolved: Sendable { let record: AssetRecord; let url: URL }

    /// 素材删除、改名等由集合直接完成后调用，通知列表重读。
    func assetsChanged() { assetRevision += 1 }

    static let unavailable = ProjectStoreError(.missingFolder, "项目存储不可用：未找到数据目录。")
}
