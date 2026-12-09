import Foundation
import LabsProjectStore
import UniformTypeIdentifiers

// 废纸篓是页内视图，不是保存目标；AppModel.assetScope 只存集合或「全部」。
enum AssetLibraryScope: Hashable {
    case all, collection(AssetDestination), trash

    init(destination: AssetDestination?, showsTrash: Bool = false) {
        if let destination { self = .collection(destination) }
        else { self = showsTrash ? .trash : .all }
    }

    var destination: AssetDestination? {
        if case let .collection(destination) = self { return destination }
        return nil
    }
}

enum AssetLibraryKind: String, CaseIterable {
    case all = "全部", image = "图像", other = "其他"
}

enum AssetLibraryOrigin: String, CaseIterable {
    case all = "全部", run = "运行产出", upload = "上传", reference = "引用", migration = "迁入"

    static func filter(for origin: AssetOrigin) -> Self? {
        switch origin {
        case .canvasRun, .website: return .run
        case .upload: return .upload
        case .reference: return .reference
        case .legacyImport: return .migration
        case .capture: return nil
        }
    }

    static func label(for origin: AssetOrigin) -> String { filter(for: origin)?.rawValue ?? "网页抓取" }
}

struct AssetLibraryCollection: Sendable {
    let destination: AssetDestination
    let name: String
    let collection: AssetCollection
    var folder: ProjectFolder? = nil
    var canWrite: Bool { folder?.isReadOnly != true }
}

struct AssetLibraryEntry: Identifiable, Sendable {
    let owner: AssetLibraryCollection
    let record: AssetRecord
    var id: AssetReference { .init(destination: owner.destination, assetID: record.id) }
    var title: String { record.mock ? "\(record.name)（模拟）" : record.name }

    func workflows() throws -> [String] { try owner.folder?.workflowsReferencing(id) ?? [] }
    func fileURL() throws -> URL { try owner.collection.fileURL(for: record) }
}

struct AssetLibrarySnapshot: Sendable {
    var entries: [AssetLibraryEntry] = []
    var errors: [AssetDestination: String] = [:]

    var activeCount: Int { entries.count(where: { $0.record.trashedAt == nil }) }
    var projectCount: Int {
        Set(entries.compactMap { entry -> String? in
            guard entry.record.trashedAt == nil, case let .project(id) = entry.owner.destination else { return nil }
            return id
        }).count
    }

    func filtered(scope: AssetLibraryScope, kind: AssetLibraryKind, origin: AssetLibraryOrigin, search: String) -> [AssetLibraryEntry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            let record = entry.record
            guard (record.trashedAt != nil) == (scope == .trash),
                  scope.destination.map({ $0 == entry.owner.destination }) ?? true,
                  kind == .all || (kind == .image) == (record.kind == .image),
                  origin == .all || origin == AssetLibraryOrigin.filter(for: record.origin) else { return false }
            return query.isEmpty || ([entry.title, entry.owner.name, AssetLibraryOrigin.label(for: record.origin)] + record.tags)
                .contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }
}

struct AssetLibrarySelection {
    var ids: Set<AssetReference> = []
    var anchor: AssetReference?

    mutating func select(_ id: AssetReference, ordered: [AssetReference], command: Bool, shift: Bool) {
        if shift, let anchor, let start = ordered.firstIndex(of: anchor), let end = ordered.firstIndex(of: id) {
            let range = ordered[min(start, end)...max(start, end)]
            ids = command ? ids.union(range) : Set(range)
        } else if command {
            if !ids.insert(id).inserted { ids.remove(id) }
            anchor = id
        } else {
            ids = [id]
            anchor = id
        }
    }

    mutating func retain(_ visible: [AssetReference]) {
        ids.formIntersection(visible)
        if let anchor, !visible.contains(anchor) { self.anchor = nil }
    }
}

struct AssetLibraryImportReport {
    var added = 0
    var duplicates = 0
    var failures: [String] = []
    var summary: String { "已导入 \(added) 个，\(duplicates) 个已存在，\(failures.count) 个失败" }
}

/// 在 SwiftUI 的放下回调返回前启动文件位置请求；随后与文件面板共用 URL 导入流程。
struct AssetLibraryDroppedFiles {
    private let providers: [NSItemProvider]
    private let streams: [AsyncStream<URL?>]

    init(_ providers: [NSItemProvider]) {
        self.providers = providers
        streams = providers.map { provider in
            AsyncStream { continuation in
                _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                    continuation.yield(data.flatMap { URL(dataRepresentation: $0, relativeTo: nil) })
                    continuation.finish()
                }
            }
        }
    }

    @MainActor
    func importFiles(to target: AssetDestination, in library: ProjectLibrary) async -> AssetLibraryImportReport {
        var urls: [URL] = []
        for stream in streams {
            for await case let url? in stream { urls.append(url) }
        }
        var report = await AssetLibraryAccess.importFiles(urls, to: target, in: library)
        for _ in urls.count..<providers.count { report.failures.append("无法读取拖入的文件位置。") }
        return report
    }
}

@MainActor
enum AssetLibraryAccess {
    static let publicName = "公共素材库"

    static func status(_ item: ProjectLibrary.Item) -> (label: String, detail: String)? {
        switch item.status {
        case .available: return nil
        case .missing: return ("找不到文件夹", "找不到项目文件夹。请在「我的项目」中重新定位后再试。")
        case .readOnly: return ("只读", "此项目以只读方式打开，可以查看素材，但不能修改。")
        }
    }

    static func canWrite(_ destination: AssetDestination, in library: ProjectLibrary) -> Bool {
        guard library.isAvailable else { return false }
        switch destination {
        case .library: return true
        case let .project(id): return library.items.contains { $0.id == id && $0.status == .available }
        }
    }

    static func importDestination(for scope: AssetLibraryScope, in library: ProjectLibrary) -> AssetDestination {
        if let target = scope.destination, canWrite(target, in: library) { return target }
        return .library
    }

    // 从 ProjectLibrary 取可读项目句柄和公共库位置；公共库未创建时视为空，读取不触发建库。
    static func load(_ library: ProjectLibrary) async -> AssetLibrarySnapshot {
        guard library.isAvailable else { return .init() }
        let items = library.items
        let publicRoot = library.locations?.library
        var owners: [AssetLibraryCollection] = []
        var errors: [AssetDestination: String] = [:]
        for item in items where item.status != .missing {
            let destination = AssetDestination.project(item.id)
            do {
                let folder = try library.folder(item.id)
                owners.append(.init(destination: destination, name: item.name, collection: folder.assets, folder: folder))
            } catch { errors[destination] = error.localizedDescription }
        }
        let sources = owners, initialErrors = errors, publicName = Self.publicName
        return await Task.detached(priority: .userInitiated) {
            var snapshot = AssetLibrarySnapshot(errors: initialErrors)
            var collections = sources
            if let publicRoot, FileManager.default.fileExists(atPath: publicRoot.path) {
                do { collections.append(.init(destination: .library, name: publicName, collection: try AssetCollection(root: publicRoot))) }
                catch { snapshot.errors[.library] = error.localizedDescription }
            }
            for owner in collections {
                do { snapshot.entries += try owner.collection.records(includeTrashed: true).map { .init(owner: owner, record: $0) } }
                catch { snapshot.errors[owner.destination] = error.localizedDescription }
            }
            snapshot.entries.sort {
                if $0.record.createdAt != $1.record.createdAt { return $0.record.createdAt > $1.record.createdAt }
                return $0.id.string < $1.id.string
            }
            return snapshot
        }.value
    }

    // 文件面板和访达拖入共用这一入口，由 A1 校验内容、尺寸上限和去重。
    static func importFiles(_ urls: [URL], to destination: AssetDestination, in library: ProjectLibrary) async -> AssetLibraryImportReport {
        var report = AssetLibraryImportReport()
        for url in urls {
            let filename = url.lastPathComponent
            do {
                try requireWritable(destination, in: library)
                let type = try SafeName.mediaType(forExtension: url.pathExtension)
                guard url.isFileURL, type.kind == .image else {
                    throw ProjectStoreError(.unsupportedType, "仅支持 PNG、JPG、WebP 和 GIF 图片。")
                }
                let draft = AssetDraft(payload: .file(url), mime: type.mime, suggestedName: url.deletingPathExtension().lastPathComponent,
                                       origin: .upload(filename: filename), mock: false)
                if try await library.save(draft, to: destination).alreadyExisted { report.duplicates += 1 }
                else { report.added += 1 }
            } catch { report.failures.append("\(filename)：\(error.localizedDescription)") }
        }
        // library.save 已逐次更新 assetRevision（包括从废纸篓恢复的重复素材）。
        return report
    }

    enum Change: Sendable { case metadata(name: String, tags: [String]), trash, restore }

    static func change(_ entry: AssetLibraryEntry, _ change: Change, in library: ProjectLibrary) async throws {
        try requireWritable(entry.owner.destination, in: library)
        defer { library.assetsChanged() } // 改名成功但标签失败时同样需要刷新。
        try await Task.detached(priority: .userInitiated) {
            let collection = entry.owner.collection
            let id = entry.record.id
            switch change {
            case let .metadata(name, tags):
                if name != entry.record.name { try collection.rename(id: id, to: name) }
                if tags != entry.record.tags { try collection.setTags(id: id, tags) }
            case .trash: try collection.trash(id: id)
            case .restore: try collection.restore(id: id)
            }
        }.value
    }

    static func copy(_ entry: AssetLibraryEntry, to destination: AssetDestination, in library: ProjectLibrary) async throws -> AssetSaveResult {
        try requireWritable(entry.owner.destination, in: library)
        try requireWritable(destination, in: library)
        // 目标可能是公共素材库（importReference 只能复制进项目），所以组装同样的引用草稿走统一保存入口；读盘在后台。
        let draft = try await Task.detached(priority: .userInitiated) {
            let id: String?
            if case let .project(projectID) = entry.owner.destination { id = projectID } else { id = nil }
            guard let record = try entry.owner.collection.record(id: entry.record.id) else {
                throw ProjectStoreError(.notFound, "找不到素材「\(entry.title)」。")
            }
            let url = try entry.owner.collection.fileURL(for: record)
            return AssetDraft(payload: .file(url), mime: record.mime, suggestedName: record.name,
                              origin: .reference(projectID: id, projectName: id == nil ? nil : entry.owner.name, assetID: record.id),
                              mock: record.mock)
        }.value
        return try await library.save(draft, to: destination)
    }

    static func purge(_ owner: AssetLibraryCollection, before cutoff: Date, in library: ProjectLibrary) async throws -> Int {
        try requireWritable(owner.destination, in: library)
        defer { library.assetsChanged() }
        return try await Task.detached(priority: .userInitiated) {
            try owner.collection.purgeTrash(olderThan: cutoff).count
        }.value
    }

    private static func requireWritable(_ destination: AssetDestination, in library: ProjectLibrary) throws {
        guard canWrite(destination, in: library) else {
            throw ProjectStoreError(.locked, "目标不可写：项目存储不可用、找不到文件夹或以只读方式打开。")
        }
    }
}
