import AppKit
import ImageIO
import LabsProjectStore
import SwiftUI

extension Labs {
    // 素材页三栏尺寸与按需解码预算；不改变通用卡片尺寸。
    static let assetLibraryScopeWidth: CGFloat = 166
    static let assetLibraryTileWidth: CGFloat = 144
    static let assetLibraryTileHeight: CGFloat = 106
    static let assetLibraryTitleRowHeight: CGFloat = 22 // 对齐有「模拟」徽标和无徽标的卡片。
    static let assetLibraryInspectorWidth: CGFloat = 278
    static let assetLibraryPreviewHeight: CGFloat = 186
    static let assetLibraryThumbnailPixels = 320
    static let assetLibraryPreviewPixels = 768
}

private actor AssetLibraryRaster {
    static let shared = AssetLibraryRaster()
    private let cache = NSCache<NSString, CGImage>()

    init() { cache.totalCostLimit = 48 * 1024 * 1024 }

    func image(for entry: AssetLibraryEntry, pixels: Int) -> CGImage? {
        guard !Task.isCancelled, entry.record.kind == .image else { return nil }
        let key = "\(entry.record.sha256):\(pixels)" as NSString
        if let image = cache.object(forKey: key) { return image }
        guard let url = try? entry.fileURL(),
              let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels
              ] as CFDictionary) else { return nil }
        cache.setObject(image, forKey: key, cost: image.height * image.bytesPerRow)
        return image
    }
}

struct AssetLibraryPreview: View {
    let entry: AssetLibraryEntry
    var large = false
    let revision: Int
    @State private var bitmap: CGImage?
    @State private var resolved = false

    private struct LoadKey: Equatable {
        let reference: AssetReference
        let sha256: String
        let revision: Int
    }

    var body: some View {
        ZStack {
            Rectangle().fill(Labs.wash)
            if let bitmap {
                Image(decorative: bitmap, scale: 1).resizable().scaledToFit()
            } else {
                Image(systemName: entry.record.kind == .image ? "photo" : "doc")
                    .font(Labs.pageTitle).foregroundStyle(Labs.quiet)
                    .help(resolved && entry.record.kind == .image ? "无法读取图片预览" : "\(entry.title)")
            }
        }
        .frame(height: large ? Labs.assetLibraryPreviewHeight : Labs.assetLibraryTileHeight)
        .clipped()
        .accessibilityHidden(true)
        .task(id: LoadKey(reference: entry.id, sha256: entry.record.sha256, revision: revision)) {
            let image = await AssetLibraryRaster.shared.image(for: entry, pixels: large ? Labs.assetLibraryPreviewPixels : Labs.assetLibraryThumbnailPixels)
            if !Task.isCancelled { bitmap = image; resolved = true }
        }
    }
}

struct AssetLibraryTile: View {
    let entry: AssetLibraryEntry
    let selected: Bool
    let revision: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                AssetLibraryPreview(entry: entry, revision: revision)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Text(entry.record.name).font(Labs.bodyMedium).foregroundStyle(Labs.ink).lineLimit(1)
                        Spacer(minLength: 0)
                        if entry.record.mock { LabsBadge(text: "模拟", tone: .warning) }
                    }.frame(minHeight: Labs.assetLibraryTitleRowHeight)
                    Text(entry.owner.name).font(Labs.micro).foregroundStyle(Labs.muted).lineLimit(1)
                    Text(AssetLibraryOrigin.label(for: entry.record.origin)).font(Labs.micro).foregroundStyle(Labs.muted).lineLimit(1)
                }.padding(10)
            }
            .background(selected ? Labs.accentSoft : Labs.paper)
            .clipShape(RoundedRectangle(cornerRadius: Labs.radiusL))
            .overlay(RoundedRectangle(cornerRadius: Labs.radiusL)
                .strokeBorder(selected ? Labs.link : Labs.hairline, lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(LabsPlainPressStyle())
        .help("\(entry.title) · \(entry.owner.name)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct AssetLibraryInspector: View {
    let entry: AssetLibraryEntry
    let revision: Int
    let editable: Bool
    let referenceProject: ProjectLibrary.Item?
    let openProject: (String) -> Void
    let save: (String, [String]) -> Void

    @Environment(\.locale) private var locale
    @State private var name = ""
    @State private var tags = ""
    @State private var workflows: [String]?
    @State private var workflowError: String?

    private struct Fields: Equatable { let name: String; let tags: [String] }
    private var fields: Fields { .init(name: entry.record.name, tags: entry.record.tags) }
    private var parsedTags: [String] {
        var seen: Set<String> = []
        return tags.split(whereSeparator: { $0 == "," || $0 == "，" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AssetLibraryPreview(entry: entry, large: true, revision: revision)
                .clipShape(RoundedRectangle(cornerRadius: Labs.radiusM))
            HStack {
                Text(entry.owner.name).font(Labs.bodyMedium)
                if entry.record.mock { LabsBadge(text: "模拟", tone: .warning) }
                if !entry.owner.canWrite { LabsBadge(text: "只读") }
            }
            if editable {
                field("名称", binding: $name, symbol: "textformat")
                field("标签（用逗号分隔）", binding: $tags, symbol: "tag")
                LabsButton(title: "保存修改", symbol: "checkmark") { save(name, parsedTags) }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              (name == fields.name && parsedTags == fields.tags))
            } else {
                Text(entry.record.name).font(Labs.title)
                if !fields.tags.isEmpty { Text(fields.tags.joined(separator: "、")).font(Labs.caption).foregroundStyle(Labs.muted) }
            }
            Divider()
            info("尺寸与大小", dimensions)
            info("创建时间", displayDate(entry.record.createdAt))
            if let date = entry.record.trashedAt { info("移入废纸篓", displayDate(date)) }
            VStack(alignment: .leading, spacing: 4) {
                caption("来源")
                if let referenceProject {
                    Button(originDescription) { openProject(referenceProject.id) }
                        .buttonStyle(.link).font(Labs.body)
                } else { Text(originDescription).font(Labs.body) }
            }
            if entry.owner.folder != nil {
                info("被引用", workflowError ?? workflows.map { $0.isEmpty ? "暂无工作流引用" : $0.joined(separator: "、") } ?? "正在检查工作流引用…")
            }
        }
        .foregroundStyle(Labs.ink)
        .onChange(of: fields, initial: true) { _, fields in
            name = fields.name; tags = fields.tags.joined(separator: "，")
        }
        .task(id: revision) {
            do {
                let result = try await Task.detached(priority: .userInitiated) { [entry] in try entry.workflows() }.value
                if !Task.isCancelled { workflows = result; workflowError = nil }
            } catch {
                if !Task.isCancelled { workflowError = "无法检查工作流引用：\(error.localizedDescription)" }
            }
        }
    }

    private func field(_ label: String, binding: Binding<String>, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            caption(label)
            LabsTextField(placeholder: label, text: binding, symbol: symbol).accessibilityLabel(label)
        }
    }

    private func caption(_ value: String) -> some View {
        Text(value).font(Labs.groupLabel).foregroundStyle(Labs.muted)
    }

    private func info(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            caption(label)
            Text(value).font(Labs.body).textSelection(.enabled)
        }
    }

    private func displayDate(_ date: Date) -> String {
        date.formatted(.dateTime.year().month().day().hour().minute().locale(locale))
    }

    private var dimensions: String {
        let size = ByteCountFormatter.string(fromByteCount: Int64(entry.record.bytes), countStyle: .file)
        if let width = entry.record.width, let height = entry.record.height { return "\(width) × \(height) · \(size)" }
        return size
    }

    private var originDescription: String {
        switch entry.record.origin {
        case let .canvasRun(_, workflow, _, node): return "专业画布 · 工作流「\(workflow)」· 节点 \(node)"
        case let .reference(projectID, name, _):
            return "引用自「\(referenceProject?.name ?? name ?? (projectID == nil ? AssetLibraryAccess.publicName : "原项目"))」"
        case let .upload(filename): return filename.map { "上传 · \($0)" } ?? "上传"
        case let .legacyImport(source, _): return "迁入自「\(source)」"
        case let .website(_, version, artifact): return "网站项目 · 版本 \(version) · \(artifact)"
        case let .capture(url): return "网页抓取 · \(url)"
        }
    }
}
