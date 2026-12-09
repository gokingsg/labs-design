import Foundation
import ImageIO
import LabsProjectStore
import UniformTypeIdentifiers

/// 项目详情的只读内容。目录扫描、素材解析和缩略图解码均在后台执行。
enum ProjectDetailData {
    struct Output: Identifiable, Sendable {
        let url: URL
        var id: URL { url }
        var name: String { url.lastPathComponent }
        var mock: Bool { name.contains("（模拟）") }
    }

    struct Assets: Sendable {
        let records: [AssetRecord]
        let previewFiles: AssetCollection
    }

    enum Content: Sendable {
        case workflows([WorkflowEntry]), outputs([Output]), assets(Assets)
    }

    static func load(_ section: ProjectDetailSection, folder: ProjectFolder) throws -> Content? {
        switch section {
        case .overview: nil
        case .workflows: .workflows(try folder.workflows())
        case .outputs: .outputs(try outputs(in: folder.root))
        case .assets:
            // fileURL(for:) 在可写集合里会修复移位素材的登记；详情预览不要做这个写入。
            .assets(try Assets(records: folder.assets.records(), previewFiles: AssetCollection(root: folder.root, readOnly: true)))
        }
    }

    static func outputs(in root: URL) throws -> [Output] {
        let parent = root.appendingPathComponent(ProjectLayout.outputs, isDirectory: true)
        guard hasType(root, .typeDirectory), hasType(parent, .typeDirectory) else { return [] }
        return try children(of: parent)
            .filter { hasType($0, .typeDirectory) }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .map(Output.init)
    }

    static func images(in output: Output, root: URL) throws -> [URL] {
        let parent = root.appendingPathComponent(ProjectLayout.outputs, isDirectory: true)
        guard output.url.deletingLastPathComponent().path == parent.path,
              hasType(root, .typeDirectory), hasType(parent, .typeDirectory), hasType(output.url, .typeDirectory) else { return [] }
        return try children(of: output.url).filter { url in
            hasType(url, .typeRegular) && UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func outputThumbnail(_ url: URL, in output: Output, root: URL) -> CGImage? {
        let parent = output.url.deletingLastPathComponent()
        guard parent.path == root.appendingPathComponent(ProjectLayout.outputs).path,
              url.deletingLastPathComponent().path == output.url.path,
              hasType(root, .typeDirectory), hasType(parent, .typeDirectory), hasType(output.url, .typeDirectory),
              hasType(url, .typeRegular), url.resolvingSymlinksInPath().path == url.path else { return nil }
        return thumbnail(url)
    }

    static func thumbnail(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 360,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
    }

    private static func children(of directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
    }

    private static func hasType(_ url: URL, _ type: FileAttributeType) -> Bool {
        // attributesOfItem 返回符号链接本身的类型，不把链接当作目录或普通文件。
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == type
    }
}
