import ImageIO
import LabsWebsiteCore
import SwiftUI

/// 校验版本相对路径，避免从项目之外读取预览或交付证据。
struct WebsiteVersionFiles {
    let project: WebsiteProject
    let version: WebsiteVersionRecord

    var folder: URL? {
        guard let parts = WebsiteLocalFiles.components(version.folder), parts == ["产出", "网站", version.id] else { return nil }
        let url = root.appendingPathComponent(version.folder, isDirectory: true)
        return url.resolvingSymlinksInPath().standardizedFileURL.path == url.path ? url : nil
    }

    func screenshotURL(_ width: Int) -> URL? {
        let name = WebsiteVersionRecord.screenshotName(width: width)
        guard let folder, WebsiteLocalFiles(root: root).contains(version.folder + "/" + name) else { return nil }
        return folder.appendingPathComponent(name)
    }

    func screenshotData(_ width: Int) throws -> Data {
        guard folder != nil else { throw WebsiteError("版本目录无效。") }
        return try WebsiteLocalFiles(root: root).read(version.folder + "/" + WebsiteVersionRecord.screenshotName(width: width))
    }

    private var root: URL { project.root.resolvingSymlinksInPath().standardizedFileURL }
}

struct WebsiteArtifactImage: View {
    let url: URL?
    let maxPixels: Int
    let label: String
    var showsLabelWhenMissing = true
    @State private var image: CGImage?
    @State private var loadedURL: URL?

    var body: some View {
        Group {
            if let image, loadedURL == url {
                Image(decorative: image, scale: 1).resizable().scaledToFit().accessibilityLabel(label)
            } else {
                VStack(spacing: 4) {
                    Image(systemName: "photo").font(Labs.title)
                    if showsLabelWhenMissing {
                        Text(url == nil || loadedURL == url ? "截图不可用" : "载入截图").font(Labs.caption)
                    }
                }.foregroundStyle(Labs.muted).frame(maxWidth: .infinity, minHeight: Labs.controlHeight)
                    .accessibilityLabel(label)
            }
        }.task(id: url) {
            image = nil; loadedURL = nil
            guard let url else { return }
            let size = maxPixels
            let decoded = await Task.detached(priority: .utility) {
                guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil as CGImage? }
                let pixels = size == 0 ? nil : CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: size,
                    kCGImageSourceShouldCacheImmediately: true
                ] as CFDictionary)
                if size != 0 { return pixels }
                return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
            }.value
            guard !Task.isCancelled else { return }
            image = decoded; loadedURL = url
        }
    }
}

struct WebsiteStyleSummary: View {
    let style: SiteStyle?

    var body: some View {
        HStack(spacing: 8) {
            Text(style?.name ?? "风格不可用").font(Labs.bodyMedium).foregroundStyle(Labs.ink)
            Spacer(minLength: 0)
            if let style {
                HStack(spacing: 4) {
                    ForEach(Array(style.colors.enumerated()), id: \.offset) { _, hex in
                        let rgb = UInt32(hex.dropFirst(), radix: 16)
                        // 色块展示站点风格数据，不用作应用界面的颜色令牌。
                        Circle().fill(rgb.map(Color.init(hex:)) ?? Labs.wash)
                            .frame(width: Labs.radiusXL, height: Labs.radiusXL)
                            .overlay(Circle().strokeBorder(Labs.hairline))
                    }
                }.accessibilityHidden(true)
            }
        }
    }
}
