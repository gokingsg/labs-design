import AppKit
import ImageIO
import LabsProjectStore
import LabsWebCapture
import SwiftUI

/// 清单和图层文件也可以来自用户打开的项目；不跟随越出抓取目录的路径。
enum CaptureFiles {
    static func file(_ name: String, in folder: URL) throws -> URL {
        guard folder.isFileURL, !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\\") else {
            throw CaptureError.io("抓取产物的文件名无效。")
        }
        let root = folder.resolvingSymlinksInPath().standardizedFileURL
        let file = root.appendingPathComponent(name).resolvingSymlinksInPath().standardizedFileURL
        guard file.deletingLastPathComponent().path == root.path, file.pathExtension == URL(fileURLWithPath: name).pathExtension else {
            throw CaptureError.io("抓取产物不在抓取目录内。")
        }
        return file
    }

    static func image(at url: URL, thumbnail: Bool) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetType(source) == "public.png" as CFString else { return nil }
        return thumbnail ? thumbnailImage(source) : CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    static func thumbnail(_ asset: CaptureAsset) -> CGImage? {
        guard let data = Data(base64Encoded: asset.data), data.count == asset.bytes,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return thumbnailImage(source)
    }

    private static func thumbnailImage(_ source: CGImageSource) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 400, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary)
    }
}

struct CaptureAssetItem: Identifiable, Sendable {
    enum Payload: Sendable { case screenshot(URL), archive(CaptureAsset) }
    let id: String
    let title: String
    let sourceURL: String
    let example: Bool
    let payload: Payload

    var screenshot: URL? { if case .screenshot(let url) = payload { return url }; return nil }
    var archive: CaptureAsset? { if case .archive(let asset) = payload { return asset }; return nil }

    func draft() throws -> AssetDraft {
        let origin = AssetOrigin.capture(url: sourceURL)
        switch payload {
        case .screenshot(let url):
            return .init(payload: .file(url), mime: "image/png", suggestedName: title, origin: origin, mock: example)
        case .archive(let asset):
            guard let data = Data(base64Encoded: asset.data), !data.isEmpty, data.count == asset.bytes else {
                throw CaptureError.io("归档图片数据无效。")
            }
            return .init(payload: .data(data), mime: asset.mime, suggestedName: title, origin: origin, mock: example)
        }
    }
}

struct CaptureAssetSelection {
    let items: [CaptureAssetItem]
    var ids: Set<String> = []
    var selectedItems: [CaptureAssetItem] { items.filter { ids.contains($0.id) } }

    mutating func toggle(_ id: String) {
        if ids.remove(id) == nil { ids.insert(id) }
    }
}

struct CaptureAssetCatalog: Sendable {
    let items: [CaptureAssetItem]
    let warning: String?

    private struct Import: Decodable {
        let format: String
        let views: [String: View]
        struct View: Decodable { let assets: [String: CaptureAsset] }
    }

    static func load(_ detail: CaptureDetail) -> Self {
        let title = detail.manifest.title.isEmpty ? "网页抓取" : detail.manifest.title
        let source = detail.manifest.finalURL.isEmpty ? detail.manifest.url : detail.manifest.finalURL
        var items = detail.viewports.compactMap { viewport -> CaptureAssetItem? in
            guard let url = detail.screenshot(viewport), FileManager.default.isReadableFile(atPath: url.path) else { return nil }
            return .init(id: "截图-\(viewport.rawValue)", title: "\(title) · \(viewport.title)截图", sourceURL: source,
                         example: detail.isExample, payload: .screenshot(url))
        }
        do {
            let file = try CaptureFiles.file(CaptureLayout.figmaImportFile, in: detail.folder)
            let content = try JSONDecoder().decode(Import.self, from: Data(contentsOf: file))
            guard content.format == "labs-figma-capture/1" else { throw CaptureError.io("不支持此图层格式。") }
            var seen = Set<String>()
            for viewport in detail.viewports {
                for (key, asset) in (content.views[viewport.rawValue]?.assets ?? [:]).sorted(by: { $0.key < $1.key }) {
                    guard asset.mime.hasPrefix("image/"), (try? SafeName.mediaType(forMIME: asset.mime)) != nil,
                          seen.insert(asset.sha256).inserted else { continue }
                    items.append(.init(id: "图片-\(key)", title: "\(title) · 页面图片 \(seen.count)", sourceURL: source,
                                       example: detail.isExample, payload: .archive(asset)))
                }
            }
            return .init(items: items, warning: nil)
        } catch {
            return .init(items: items, warning: "无法读取归档图片，仍可选择可用截图。")
        }
    }
}

struct CaptureImage: View {
    let url: URL?
    var archivedImage: CaptureAsset? = nil
    var thumbnail = true
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            } else {
                Image(systemName: thumbnail ? "photo" : "photo.badge.exclamationmark")
                    .font(Labs.title).foregroundStyle(Labs.quiet)
                    .frame(maxWidth: .infinity, minHeight: Labs.listRowHeight, maxHeight: thumbnail ? .infinity : Labs.coverHeight)
                    .accessibilityLabel(thumbnail ? "无缩略图" : "截图未加载或不可用")
            }
        }
        .task(id: url?.absoluteString ?? archivedImage?.sha256) {
            image = nil
            let thumbnail = thumbnail, archive = archivedImage
            let available = await Task.detached(priority: .userInitiated) {
                if let url { return CaptureFiles.image(at: url, thumbnail: thumbnail) }
                if let archive { return CaptureFiles.thumbnail(archive) }
                return nil
            }.value
            if !Task.isCancelled { image = available }
        }
    }
}
