import Foundation
import ImageIO
import LabsProjectStore
import LabsWebsiteCore
import UniformTypeIdentifiers

struct WebsiteAssetArchive: Sendable {
    enum Bucket: Hashable {
        case used, unfiled, group(String)

        var title: String {
            switch self { case .used: "本页已用"; case .unfiled: "未归档"; case .group(let name): name }
        }
    }

    static let imageTypes: [UTType] = [.png, .jpeg, .webP, .gif]
    let project: WebsiteProject
    let enabled: Bool

    static func images(_ images: [WebsiteCanvasModel.ProjectImage], in bucket: Bucket, draft: WebsiteDraft)
        -> [WebsiteCanvasModel.ProjectImage] {
        switch bucket {
        case .used:
            let used = Set(draft.assetReferences)
            return images.filter { used.contains($0.reference) }
        case .unfiled: return images.filter { $0.groups.isEmpty }
        case .group(let name): return images.filter { $0.groups.contains(name) }
        }
    }

    private func writableCollection() throws -> AssetCollection {
        guard enabled, project.writable else { throw WebsiteError("当前项目不可写，无法修改网站素材。") }
        return try AssetCollection(root: project.root)
    }

    @discardableResult
    func importFile(_ file: URL, group: String?) throws -> AssetRecord {
        let collection = try writableCollection()
        let accessed = file.startAccessingSecurityScopedResource()
        defer { if accessed { file.stopAccessingSecurityScopedResource() } }
        guard file.isFileURL, let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let kind = CGImageSourceGetType(source), let type = UTType(kind as String),
              Self.imageTypes.contains(type), let mime = type.preferredMIMEType else {
            throw WebsiteError("无法添加「\(file.lastPathComponent)」：请选择 PNG、JPEG、WebP 或 GIF 图片。")
        }
        return try add(.init(payload: .file(file), mime: mime, suggestedName: file.deletingPathExtension().lastPathComponent,
                             origin: .upload(filename: file.lastPathComponent), mock: false), group: group, collection: collection)
    }

    @discardableResult
    func saveCapture(_ item: CaptureAssetItem, group: String) throws -> AssetRecord {
        try add(item.draft(), group: group, collection: writableCollection())
    }

    private func add(_ draft: AssetDraft, group: String?, collection: AssetCollection) throws -> AssetRecord {
        var result = try collection.add(draft).record
        if let group {
            let tag = WebsiteAssetGroupTag.tag(group)
            if !result.tags.contains(tag) {
                result.tags.append(tag)
                try collection.setTags(id: result.id, result.tags)
            }
        }
        return result
    }

    /// 移动替换网站归档标签；右键移出指定分组只去掉该组的标签。
    func move(id: String, to group: String?, removing only: String? = nil) throws {
        let collection = try writableCollection()
        guard let asset = try collection.record(id: id), asset.trashedAt == nil, asset.kind == .image else {
            throw WebsiteError("找不到要修改的图片素材。")
        }
        var tags = asset.tags.filter { tag in
            guard let current = WebsiteAssetGroupTag.group(of: tag) else { return true }
            return only.map { current != $0 } ?? false
        }
        if let group { tags.append(WebsiteAssetGroupTag.tag(group)) }
        if tags != asset.tags { try collection.setTags(id: id, tags) }
    }

    static func groupName(_ input: String) -> String? {
        let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return !name.isEmpty && name.count <= WebsiteLimits.assetGroupNameLength ? name : nil
    }
}
