import ImageIO
import SwiftUI

/// 限制缓存开销；同一张图在不同分组出现时复用已解码的缩略图。
private actor WebsiteThumbnailCache {
    static let shared = WebsiteThumbnailCache()
    private let cache = NSCache<NSString, CGImage>()

    init() { cache.totalCostLimit = 24 * 1024 * 1024 }

    func load(_ url: URL, fingerprint: String, pixels: Int) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        let key = "\(url.absoluteString)|\(fingerprint)|\(pixels)" as NSString
        if let image = cache.object(forKey: key) { return image }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary) else { return nil }
        cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }
}

struct WebsiteThumbnail: View {
    let url: URL?
    let fingerprint: String
    var pixels = 256
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Rectangle().fill(Labs.wash)
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
            else { Image(systemName: "photo").font(Labs.title).foregroundStyle(Labs.quiet) }
        }
        .accessibilityHidden(true)
        .task(id: Key(url: url, fingerprint: fingerprint, pixels: pixels)) {
            image = nil
            guard let url else { return }
            let decoded = await WebsiteThumbnailCache.shared.load(url, fingerprint: fingerprint, pixels: pixels)
            if !Task.isCancelled { image = decoded }
        }
    }

    private struct Key: Hashable {
        let url: URL?
        let fingerprint: String
        let pixels: Int
    }
}
