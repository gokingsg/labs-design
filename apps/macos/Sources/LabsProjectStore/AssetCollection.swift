import Foundation
import CryptoKit
import ImageIO

/// 不缓存素材表；实例锁与根目录协调锁保护整个读取—修改—写入过程（包括不同实例），因此可安全共享。
public final class AssetCollection: @unchecked Sendable {
    public let root: URL
    private let paths: StorePath
    private let readOnly: Bool
    private let mutex = NSLock()

    public convenience init(root: URL, readOnly: Bool = false) throws {
        try self.init(paths: StorePath(root), readOnly: readOnly, validateRegistry: true)
    }

    init(paths: StorePath, readOnly: Bool, validateRegistry: Bool) throws {
        guard try StoreIO.type(paths.root) == .typeDirectory else { throw StoreIO.notFound(paths.root.path) }
        self.paths = paths
        self.root = paths.root
        self.readOnly = readOnly
        if validateRegistry { try paths.coordinated { _ = try load() } }
    }

    public func records(includeTrashed: Bool = false) throws -> [AssetRecord] {
        try access { try load().filter { includeTrashed || $0.trashedAt == nil }.sorted {
            $0.createdAt == $1.createdAt ? $0.id < $1.id : $0.createdAt > $1.createdAt
        } }
    }

    /// 批量预览仅解析一次素材表，丢失的图片最多合并查找一次，不修改登记表。
    public func previewImages() throws -> [(record: AssetRecord, url: URL)] {
        try access {
            let items = try load().filter { $0.trashedAt == nil && $0.kind == .image }
            var missing: [AssetRecord] = []
            var resolved: [(record: AssetRecord, url: URL)] = []
            for item in items {
                try Task.checkCancellation()
                let url = try location(item)
                if try StoreIO.type(url) == .typeRegular { resolved.append((item, url)) }
                else { missing.append(item) }
            }
            let found = try search(for: missing)
            for item in missing {
                if let path = found[item.id] { resolved.append((item, try paths.url(path))) }
            }
            return resolved.sorted {
                $0.record.createdAt == $1.record.createdAt ? $0.record.id < $1.record.id : $0.record.createdAt > $1.record.createdAt
            }
        }
    }

    public func record(id: String) throws -> AssetRecord? { try access { try load().first { $0.id == id } } }

    public func fileURL(for record: AssetRecord) throws -> URL {
        try access {
            _ = try paths.url(record.path)
            var items = try load()
            let index = try position(record.id, in: items)
            let current = items[index]
            let url = try location(current)
            if try StoreIO.type(url) == .typeRegular { return url }
            if current.trashedAt == nil {
                let found = try findMissing(in: items)
                // 只读或另一个进程持锁时，只使用临时找到的位置，不改登记表。
                if !readOnly, !found.isEmpty {
                    do {
                        try requireWritable()
                        _ = updatePaths(&items, with: found)
                        try persist(items)
                    } catch let error as ProjectStoreError where error.code == .locked {}
                }
                if let path = found[current.id] { return try paths.url(path) }
            }
            throw StoreIO.notFound(url.path)
        }
    }

    public func add(_ draft: AssetDraft, now: Date = Date()) throws -> (record: AssetRecord, alreadyExisted: Bool) {
        try access(writing: true) {
            var items = try load()
            let media = try SafeName.mediaType(forMIME: draft.mime)
            let data = try Self.payload(draft.payload, limit: media.kind == .image ? 15_000_000 : 200_000_000)
            let dimensions = try media.kind == .image ? Self.imageDimensions(data, media: media) : nil
            let hash = Self.hex(SHA256.hash(data: data))
            if let index = items.firstIndex(where: { $0.sha256 == hash }) {
                if items[index].trashedAt != nil { try restore(index, in: &items) }
                return (items[index], true)
            }
            let directory = AssetFolder.for(draft.origin).rawValue
            let name = SafeName.sanitize(draft.suggestedName)
            let filename = try SafeName.unique(name, ext: media.fileExtension, in: paths.directory(directory))
            let path = "\(directory)/\(filename)"
            let file = try paths.url(path)
            var id: String
            repeat { id = "ast_" + String(format: "%016llx", UInt64.random(in: .min ... .max)) }
            while items.contains(where: { $0.id == id })
            let record = AssetRecord(id: id, path: path, sha256: hash, mime: media.mime, kind: media.kind, name: name,
                                     bytes: data.count, width: dimensions?.0, height: dimensions?.1, origin: draft.origin,
                                     mock: draft.mock, createdAt: now)
            try StoreIO.write(data, to: file)
            items.append(record)
            do { try persist(items) }
            catch { try? StoreIO.remove(file); throw error }
            return (record, false)
        }
    }

    public func rename(id: String, to name: String) throws { try edit(id) { $0.name = SafeName.sanitize(name) } }

    public func setTags(id: String, _ tags: [String]) throws { try edit(id) { $0.tags = tags } }

    public func trash(id: String, now: Date = Date()) throws {
        try access(writing: true) {
            var items = try load()
            let index = try position(id, in: items)
            guard items[index].trashedAt == nil else { return }
            var source = try location(items[index])
            if try StoreIO.type(source) == nil, let found = try search(for: [items[index]])[id] {
                items[index].path = found
                source = try paths.url(found)
            }
            guard try StoreIO.type(source) == .typeRegular else { throw StoreIO.notFound(source.path) }
            let target = try trashURL(items[index])
            _ = try paths.directory(ProjectLayout.trash)
            items[index].trashedAt = now
            try moveAndPersist(source, target, items)
        }
    }

    public func restore(id: String) throws {
        try access(writing: true) {
            var items = try load()
            try restore(position(id, in: items), in: &items)
        }
    }

    public func purgeTrash(olderThan cutoff: Date) throws -> [String] {
        try access(writing: true) {
            let items = try load()
            let expired = items.filter { $0.trashedAt.map { $0 < cutoff } == true }
            guard !expired.isEmpty else { return [] }
            let ids = Set(expired.map(\.id))
            // 暂存到同一废纸篓。登记提交失败时可把文件移回原位。
            let stagePath = "\(ProjectLayout.trash)/.purge-\(UUID().uuidString)"
            let stage = try paths.directory(stagePath)
            var moved: [(original: URL, staged: URL)] = []
            do {
                for item in expired {
                    let url = try trashURL(item)
                    guard let type = try StoreIO.type(url) else { continue }
                    guard type == .typeRegular else { throw StoreIO.ioError(url, "废纸篓条目不是普通文件") }
                    let target = try paths.url("\(stagePath)/\(url.lastPathComponent)")
                    try StoreIO.move(url, to: target)
                    moved.append((url, target))
                }
                try persist(items.filter { !ids.contains($0.id) })
            } catch {
                for pair in moved.reversed() { try? StoreIO.move(pair.staged, to: pair.original) }
                if (try? StoreIO.children(stage).isEmpty) == true { try? StoreIO.remove(stage) }
                throw error
            }
            try StoreIO.remove(stage)
            return expired.map(\.id)
        }
    }

    public func relocate() throws -> [String] {
        try access(writing: true) {
            var items = try load()
            let found = try findMissing(in: items)
            let changed = updatePaths(&items, with: found)
            if !changed.isEmpty { try persist(items) }
            return changed
        }
    }

    private func access<T>(writing: Bool = false, _ body: () throws -> T) throws -> T {
        if writing && readOnly { throw StoreIO.readOnly(root) }
        return try mutex.storing {
            try paths.coordinated {
                if writing { try requireWritable() }
                return try body()
            }
        }
    }

    private func requireWritable() throws {
        if readOnly { throw StoreIO.readOnly(root) }
        let manifest = try paths.url(ProjectLayout.projectFile)
        if try StoreIO.type(manifest) != nil,
           try StoreIO.decode(ProjectManifest.self, at: manifest).formatVersion > ProjectLayout.formatVersion {
            throw StoreIO.readOnly(root)
        }
        try ProjectLease.requireWritable(paths)
    }

    private func load() throws -> [AssetRecord] {
        let url = try paths.url(ProjectLayout.assetsFile)
        return try StoreIO.type(url) == nil ? [] : StoreIO.decode([AssetRecord].self, at: url)
    }

    private func persist(_ items: [AssetRecord]) throws {
        _ = try paths.directory(ProjectLayout.meta)
        try StoreIO.encode(items, to: paths.url(ProjectLayout.assetsFile))
    }

    private func position(_ id: String, in items: [AssetRecord]) throws -> Int {
        guard let index = items.firstIndex(where: { $0.id == id }) else { throw StoreIO.notFound(id) }
        return index
    }

    private func edit(_ id: String, _ change: (inout AssetRecord) -> Void) throws {
        try access(writing: true) {
            var items = try load()
            let index = try position(id, in: items)
            change(&items[index])
            try persist(items)
        }
    }

    private func location(_ item: AssetRecord) throws -> URL {
        let original = try paths.url(item.path)
        return try item.trashedAt == nil ? original : trashURL(item)
    }

    private func trashURL(_ item: AssetRecord) throws -> URL {
        guard StoreIO.validToken(item.id) else { throw StorePath.outside(item.id) }
        let ext = try SafeName.mediaType(forMIME: item.mime).fileExtension
        return try paths.url("\(ProjectLayout.trash)/\(item.id).\(ext)")
    }

    private func moveAndPersist(_ source: URL, _ target: URL, _ items: [AssetRecord]) throws {
        try StoreIO.move(source, to: target)
        do { try persist(items) }
        catch { try? StoreIO.move(target, to: source); throw error }
    }

    private func restore(_ index: Int, in items: inout [AssetRecord]) throws {
        let item = items[index]
        guard item.trashedAt != nil else { return }
        let source = try trashURL(item)
        guard try StoreIO.type(source) == .typeRegular else { throw StoreIO.notFound(source.path) }
        var target = try paths.url(item.path)
        let directory = target.deletingLastPathComponent()
        try StoreIO.mkdir(directory)
        if try StoreIO.type(target) != nil {
            let filename = try SafeName.unique(target.deletingPathExtension().lastPathComponent, ext: target.pathExtension, in: directory)
            let parent = item.path.split(separator: "/").dropLast().joined(separator: "/")
            let relative = parent.isEmpty ? filename : "\(parent)/\(filename)"
            target = try paths.url(relative)
            items[index].path = relative
        }
        items[index].trashedAt = nil
        try moveAndPersist(source, target, items)
    }

    private func findMissing(in items: [AssetRecord]) throws -> [String: String] {
        try search(for: items.filter { try $0.trashedAt == nil && StoreIO.type(location($0)) == nil })
    }

    private func updatePaths(_ items: inout [AssetRecord], with found: [String: String]) -> [String] {
        var changed: [String] = []
        for index in items.indices {
            if let path = found[items[index].id] {
                changed.append(items[index].id)
                items[index].path = path
            }
        }
        return changed
    }

    private func search(for missing: [AssetRecord]) throws -> [String: String] {
        guard !missing.isEmpty else { return [:] }
        let bySize = Dictionary(grouping: missing, by: \.bytes)
        var found: [String: String] = [:]
        var pending = [ProjectLayout.outputs, ProjectLayout.assets]
        while let path = pending.popLast(), found.count < missing.count {
            let url = try paths.url(path)
            guard let attributes = try StoreIO.attributes(url) else { continue }
            switch attributes[.type] as? FileAttributeType {
            case .typeDirectory:
                let children = try StoreIO.children(url).sorted { $0.lastPathComponent > $1.lastPathComponent }
                for child in children where try StoreIO.type(child) != .typeSymbolicLink {
                    pending.append("\(path)/\(child.lastPathComponent)")
                }
            case .typeRegular:
                if let size = (attributes[.size] as? NSNumber)?.intValue, let candidates = bySize[size],
                   candidates.contains(where: { found[$0.id] == nil }),
                   let hash = try Self.fingerprint(url, bytes: size) {
                    for item in candidates where found[item.id] == nil && item.sha256 == hash { found[item.id] = path }
                }
            default: break
            }
        }
        return found
    }

    private static func fingerprint(_ url: URL, bytes: Int) throws -> String? {
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            var hash = SHA256()
            var total = 0
            while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
                guard chunk.count <= bytes - total else { return nil }
                total += chunk.count
                hash.update(data: chunk)
            }
            return total == bytes ? hex(hash.finalize()) : nil
        } catch { throw StoreIO.ioError(url, "无法读取素材指纹") }
    }

    private static func payload(_ payload: AssetDraft.Payload, limit: Int) throws -> Data {
        let data: Data
        let tooLarge = ProjectStoreError(.tooLarge, "素材大小超过上限（\(limit) 字节）")
        switch payload {
        case let .data(value): data = value
        case let .file(url):
            try StorePath.checkFileURL(url)
            guard let attrs = try StoreIO.attributes(url), attrs[.type] as? FileAttributeType == .typeRegular else {
                throw StoreIO.ioError(url, "无法读取素材文件")
            }
            if let size = attrs[.size] as? NSNumber, size.intValue > limit { throw tooLarge }
            do {
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                var buffer = Data()
                while buffer.count <= limit, let chunk = try handle.read(upToCount: min(1_048_576, limit - buffer.count + 1)), !chunk.isEmpty {
                    buffer.append(chunk)
                }
                data = buffer
            } catch { throw StoreIO.ioError(url, "无法读取素材文件") }
        }
        guard data.count <= limit else { throw tooLarge }
        guard !data.isEmpty else { throw ProjectStoreError(.unreadable, "素材文件为空") }
        return data
    }

    private static func hex(_ digest: SHA256.Digest) -> String { digest.map { String(format: "%02x", $0) }.joined() }

    private static func imageDimensions(_ data: Data, media: SafeName.MediaType) throws -> (Int, Int) {
        let types = ["png": "public.png", "jpg": "public.jpeg", "webp": "org.webmproject.webp", "gif": "com.compuserve.gif"]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == types[media.fileExtension],
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else {
            throw ProjectStoreError(.unsupportedType, "无法解码图片，或图片内容与声明的类型不一致：\(media.mime)")
        }
        return (image.width, image.height)
    }
}
