import Foundation
import LabsWebsiteCore

struct FileWebsiteSourceStore: WebsiteSourceStoring {
    private struct Metadata: Codable {
        let record: WebsiteSourceRecord
        let kit: WebsiteSourceKit
    }

    private static let schemaVersion = WebsiteSourceKit().schemaVersion
    private var files: FileManager { .default }

    func list(_ project: WebsiteProject) throws -> [WebsiteSource] {
        do {
            let folders = try files.contentsOfDirectory(at: try root(project), includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                                                       options: [.skipsHiddenFiles])
            return folders.compactMap { folder in
                guard Self.validID(folder.lastPathComponent), Self.isDirectory(folder),
                      let meta = try? read(folder), meta.record.id == folder.lastPathComponent,
                      (try? validateFiles(in: folder, kit: meta.kit)) != nil else { return nil }
                return WebsiteSource(record: meta.record, kit: meta.kit, folder: folder.resolvingSymlinksInPath())
            }.sorted {
                if $0.record.capturedAt != $1.record.capturedAt { return $0.record.capturedAt > $1.record.capturedAt }
                return $0.record.id < $1.record.id
            }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile { return [] }
        catch let error as WebsiteError { throw error }
        catch { throw WebsiteError("无法读取网站来源列表。") }
    }

    func save(_ extraction: WebsiteSourceExtraction, record: WebsiteSourceRecord, screenshot: Data?, thumbnail: Data?,
              _ project: WebsiteProject) throws -> WebsiteSource {
        try requireWritable(project)
        try Task.checkCancellation()
        guard Self.validID(record.id), extraction.kit.schemaVersion == Self.schemaVersion else {
            throw WebsiteError("网站来源的编号或版本无效。")
        }
        do {
            let root = try root(project)
            let folder = root.appendingPathComponent(record.id, isDirectory: true)
            let temporary = root.appendingPathComponent(".tmp-\(record.id)", isDirectory: true)
            try files.createDirectory(at: root, withIntermediateDirectories: true)
            guard !files.fileExists(atPath: folder.path) else { throw WebsiteError("该网站来源编号已存在。") }
            try files.createDirectory(at: temporary, withIntermediateDirectories: false)
            var committed = false
            defer { if !committed { try? files.removeItem(at: temporary) } }
            for directory in ["images", "icons"] {
                try files.createDirectory(at: temporary.appendingPathComponent(directory, isDirectory: true), withIntermediateDirectories: false)
            }
            let paths = try Self.assetPaths(extraction.kit)
            guard paths == Set(extraction.files.keys) else { throw WebsiteError("网站来源的素材清单与文件不符。") }
            for (path, data) in extraction.files.sorted(by: { $0.key < $1.key }) {
                try Task.checkCancellation()
                try data.write(to: temporary.appendingPathComponent(path))
            }
            try Task.checkCancellation()
            try screenshot?.write(to: temporary.appendingPathComponent("screenshot.png"))
            try Task.checkCancellation()
            try thumbnail?.write(to: temporary.appendingPathComponent("thumbnail.png"))
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .custom { date, encoder in
                var value = encoder.singleValueContainer()
                let fractional = date.timeIntervalSince1970.rounded(.down) != date.timeIntervalSince1970
                try value.encode(date.ISO8601Format(.init(includingFractionalSeconds: fractional)))
            }
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try encoder.encode(Metadata(record: record, kit: extraction.kit)).write(to: temporary.appendingPathComponent("source.json"))
            try Task.checkCancellation()
            try files.moveItem(at: temporary, to: folder)
            committed = true
            return WebsiteSource(record: record, kit: extraction.kit, folder: folder.resolvingSymlinksInPath())
        } catch is CancellationError { throw CancellationError() }
        catch let error as WebsiteError { throw error }
        catch { throw WebsiteError("无法保存网站来源，请检查项目文件夹权限和剩余空间。") }
    }

    func delete(_ sourceID: String, _ project: WebsiteProject) throws {
        try requireWritable(project)
        guard Self.validID(sourceID) else { throw WebsiteError("网站来源的编号无效。") }
        do {
            let folder = try root(project).appendingPathComponent(sourceID, isDirectory: true)
            guard Self.isDirectory(folder) else { throw WebsiteError("找不到要删除的网站来源。") }
            if let meta = try? read(folder), meta.kit.schemaVersion > Self.schemaVersion {
                throw WebsiteError("该网站来源由较新版本创建，只能查看。")
            }
            try files.trashItem(at: folder, resultingItemURL: nil)
        } catch let error as WebsiteError { throw error }
        catch { throw WebsiteError("无法将网站来源移到废纸篓。") }
    }

    private func root(_ project: WebsiteProject) throws -> URL {
        let labs = project.root.appendingPathComponent(".labs", isDirectory: true)
        let root = labs.appendingPathComponent("website-sources", isDirectory: true)
        for path in [labs, root] {
            if (try? path.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
                throw WebsiteError("网站来源目录不能是符号链接。")
            }
        }
        return root
    }

    private func read(_ folder: URL) throws -> Metadata {
        let file = folder.appendingPathComponent("source.json")
        guard Self.isRegularFile(file) else { throw WebsiteError("网站来源记录缺失。") }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value) { return date }
            return try Date.ISO8601FormatStyle().parse(value)
        }
        return try decoder.decode(Metadata.self, from: Data(contentsOf: file))
    }

    private func validateFiles(in folder: URL, kit: WebsiteSourceKit) throws {
        for name in ["screenshot.png", "thumbnail.png"] {
            let preview = folder.appendingPathComponent(name)
            if let info = try? preview.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
               info.isRegularFile != true || info.isSymbolicLink == true {
                throw WebsiteError("网站来源的预览文件无效。")
            }
        }
        for path in try Self.assetPaths(kit) {
            let asset = folder.appendingPathComponent(path)
            guard Self.isDirectory(asset.deletingLastPathComponent()), Self.isRegularFile(asset) else {
                throw WebsiteError("网站来源的素材文件缺失。")
            }
        }
    }

    private func requireWritable(_ project: WebsiteProject) throws {
        guard project.writable else { throw WebsiteError("项目为只读，不能修改网站来源。") }
    }

    private static func validID(_ id: String) -> Bool {
        id.utf8.count == 12 && id.hasPrefix("src_") && isHex(id.utf8.dropFirst(4))
    }

    private static func isHex(_ bytes: some Sequence<UInt8>) -> Bool {
        bytes.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private static func assetPaths(_ kit: WebsiteSourceKit) throws -> Set<String> {
        func valid(_ path: String, folder: String, extensions: [String]) -> Bool {
            let parts = path.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 2, parts[0] == folder else { return false }
            let name = parts[1].split(separator: ".", omittingEmptySubsequences: false)
            return name.count == 2 && name[0].utf8.count == 16 && isHex(name[0].utf8) && extensions.contains(String(name[1]))
        }
        let bitmap = ["png", "jpg", "jpeg", "gif", "webp"]
        let images = kit.images.map(\.file), icons = kit.icons.map(\.file)
        guard images.allSatisfy({ valid($0, folder: "images", extensions: bitmap) }),
              icons.allSatisfy({ valid($0, folder: "icons", extensions: bitmap + ["svg"]) }) else {
            throw WebsiteError("网站来源含有无效的素材路径。")
        }
        return Set(images + icons)
    }

    private static func isDirectory(_ url: URL) -> Bool {
        guard let info = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return false }
        return info.isDirectory == true && info.isSymbolicLink != true
    }

    private static func isRegularFile(_ url: URL) -> Bool {
        guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else { return false }
        return info.isRegularFile == true && info.isSymbolicLink != true
    }
}
