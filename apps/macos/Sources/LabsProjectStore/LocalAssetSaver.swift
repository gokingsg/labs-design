import Foundation

/// 保存和跨集合复制由实例锁串行化，集合自身还负责跨实例的磁盘协调。
public final class LocalAssetSaver: AssetSaving, @unchecked Sendable {
    private let index: ProjectIndex
    private let libraryRoot: URL
    private let mutex = NSLock()

    public init(index: ProjectIndex, libraryRoot: URL) {
        self.index = index
        self.libraryRoot = libraryRoot
    }

    public func save(_ draft: AssetDraft, to destination: AssetDestination) async throws -> AssetSaveResult {
        try store(draft, to: destination)
    }

    private func store(_ draft: AssetDraft, to destination: AssetDestination) throws -> AssetSaveResult {
        try mutex.storing { try add(draft, to: destination) }
    }

    public func collection(for destination: AssetDestination) throws -> AssetCollection {
        try mutex.storing { try target(destination) }
    }

    public func resolve(_ reference: AssetReference) throws -> (record: AssetRecord, url: URL) {
        try mutex.storing {
            let source = try sourceCollection(reference.destination)
            return try resolve(reference.assetID, in: source.collection)
        }
    }

    public func importReference(_ reference: AssetReference, into projectID: String) throws -> AssetSaveResult {
        try mutex.storing {
            let destination = AssetDestination.project(projectID)
            let source = try sourceCollection(reference.destination)
            if reference.destination == destination {
                guard let record = try source.collection.record(id: reference.assetID) else { throw StoreIO.notFound(reference.assetID) }
                return AssetSaveResult(record: record, destination: destination, alreadyExisted: true)
            }
            let resolved = try resolve(reference.assetID, in: source.collection)
            let draft = AssetDraft(payload: .file(resolved.url), mime: resolved.record.mime, suggestedName: resolved.record.name,
                                   origin: .reference(projectID: source.manifest?.id, projectName: source.manifest?.name,
                                                      assetID: resolved.record.id), mock: resolved.record.mock)
            return try add(draft, to: destination)
        }
    }

    private func add(_ draft: AssetDraft, to destination: AssetDestination) throws -> AssetSaveResult {
        let result = try target(destination).add(draft)
        return AssetSaveResult(record: result.record, destination: destination, alreadyExisted: result.alreadyExisted)
    }

    private func target(_ destination: AssetDestination) throws -> AssetCollection {
        switch destination {
        case .library: return try library()
        case let .project(id):
            let folder = try project(id)
            if folder.isReadOnly { throw StoreIO.readOnly(folder.root) }
            return folder.assets
        }
    }

    private func sourceCollection(_ destination: AssetDestination) throws -> (collection: AssetCollection, manifest: ProjectManifest?) {
        switch destination {
        case .library: return (try library(), nil)
        case let .project(id):
            let folder = try project(id)
            return (folder.assets, folder.manifest)
        }
    }

    private func resolve(_ id: String, in collection: AssetCollection) throws -> (record: AssetRecord, url: URL) {
        guard let record = try collection.record(id: id) else { throw StoreIO.notFound(id) }
        let url = try collection.fileURL(for: record)
        return (try collection.record(id: id) ?? record, url)
    }

    private func project(_ id: String) throws -> ProjectFolder {
        switch try index.resolve(id: id) {
        case let .found(url), let .moved(url):
            let folder = try ProjectFolder.open(url)
            guard folder.manifest.id == id else { throw ProjectFolder.notAProject(url) }
            return folder
        case .missing:
            let name = try index.entries().first { $0.id == id }?.name ?? id
            throw ProjectStoreError(.missingFolder, "找不到项目「\(name)」的文件夹，请重新定位")
        }
    }

    private func library() throws -> AssetCollection {
        let paths = try StorePath(libraryRoot)
        if try StoreIO.type(paths.root) == nil { try StoreIO.mkdir(paths.root) }
        try paths.coordinated {
            let file = try paths.url(ProjectLayout.assetsFile)
            if try StoreIO.type(file) == nil {
                try ProjectFolder.prepareAssets(paths)
                try StoreIO.encode([AssetRecord](), to: file)
            }
        }
        return try AssetCollection(root: paths.root)
    }
}
