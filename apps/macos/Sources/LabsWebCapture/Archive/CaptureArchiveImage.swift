import AppKit
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct CaptureImageInput: Sendable {
    var data: Data
    var mime: String?
}

enum CaptureImageError: Error {
    case unavailable
}

struct CaptureArchiveImage: Sendable {
    static let byteLimit = 6 * 1024 * 1024
    private static let svgMIME = "image/svg+xml"
    private static let sourceMIMEs: Set<String> = [
        "image/png", "image/jpeg", "image/jpg", "image/gif", "image/webp", "image/avif",
        svgMIME, "image/bmp", "image/x-icon", "image/vnd.microsoft.icon",
    ]
    private static let rasterTypes: Set<String> = [
        UTType.webP.identifier, "public.avif", UTType.bmp.identifier, UTType.ico.identifier,
    ]

    var data: Data
    var mime: String
    var ext: String

    static func dataURL(_ ref: String) throws -> CaptureImageInput {
        guard ref.prefix(5).lowercased() == "data:", let comma = ref.firstIndex(of: ",") else {
            throw CaptureImageError.unavailable
        }
        let header = ref[ref.index(ref.startIndex, offsetBy: 5)..<comma].lowercased()
        let fields = header.split(separator: ";", omittingEmptySubsequences: false)
        guard let mime = fields.first.map(String.init), sourceMIMEs.contains(mime),
              fields.count == 1 || (fields.count == 2 && fields.last == "base64") else {
            throw CaptureImageError.unavailable
        }
        let payload = ref[ref.index(after: comma)...].utf8
        let base64 = fields.count == 2
        let limit = base64 ? 4 * ((byteLimit + 2) / 3) : byteLimit
        guard payload.count <= limit * 3 else { throw CaptureImageError.unavailable }
        var bytes = Data()
        if !payload.contains(37) {
            guard payload.count <= limit else { throw CaptureImageError.unavailable }
            bytes = Data(payload)
        } else {
            // 按字节解百分号编码；二进制图片不一定是有效 UTF-8。
            var iterator = payload.makeIterator()
            while let byte = iterator.next() {
                guard bytes.count < limit else { throw CaptureImageError.unavailable }
                if byte == 37 {
                    guard let a = iterator.next().flatMap(hex), let b = iterator.next().flatMap(hex) else {
                        throw CaptureImageError.unavailable
                    }
                    bytes.append(a * 16 + b)
                } else {
                    bytes.append(byte)
                }
            }
        }
        if base64 {
            guard let decoded = Data(base64Encoded: bytes) else { throw CaptureImageError.unavailable }
            bytes = decoded
        }
        guard !bytes.isEmpty, bytes.count <= byteLimit else { throw CaptureImageError.unavailable }
        return CaptureImageInput(data: bytes, mime: mime)
    }

    private static func hex(_ value: UInt8) -> UInt8? {
        switch value {
        case 48...57: return value - 48
        case 65...70: return value - 55
        case 97...102: return value - 87
        default: return nil
        }
    }

    // 非隔离异步函数：图片解码与压缩不占用 WebKit 所在的主线程。
    static func normalize(_ input: CaptureImageInput) async throws -> Self {
        let data = input.data
        guard !data.isEmpty, data.count <= byteLimit else { throw CaptureImageError.unavailable }
        if data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) { return Self(data: data, mime: "image/png", ext: "png") }
        if data.count > 3 && data.starts(with: [255, 216, 255]) { return Self(data: data, mime: "image/jpeg", ext: "jpg") }
        if data.starts(with: "GIF87a".utf8) || data.starts(with: "GIF89a".utf8) { return Self(data: data, mime: "image/gif", ext: "gif") }

        let maxPixel = 2500
        let mime = input.mime?.split(separator: ";").first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let raster = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        let output: CGImage?
        if let raster, let type = CGImageSourceGetType(raster), rasterTypes.contains(type as String) {
            output = CGImageSourceCreateThumbnailAtIndex(raster, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            ] as CFDictionary)
        } else if mime == svgMIME || mime == nil || mime == "application/octet-stream" {
            let prefix = String(decoding: data.prefix(4096), as: UTF8.self)
            guard prefix.range(of: #"^\uFEFF?\s*(?:<\?xml[\s\S]*?\?>\s*)?(?:<!--[\s\S]*?-->\s*)*<svg(?:\s|>)"#,
                               options: .regularExpression) != nil else { throw CaptureImageError.unavailable }
            output = svgImage(data, maxPixel: maxPixel)
        } else {
            throw CaptureImageError.unavailable
        }
        guard let output, let png = encodePNG(output), png.count <= byteLimit else {
            throw CaptureImageError.unavailable
        }
        return Self(data: png, mime: "image/png", ext: "png")
    }

    private static func svgImage(_ data: Data, maxPixel: Int) -> CGImage? {
        // NSImage 的 SVG 读入器只用于原生绘制，不在网页或脚本环境中打开 SVG。
        guard let image = NSImage(data: data) else { return nil }
        let size = image.size
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, CGFloat(maxPixel) / max(size.width, size.height))
        let width = max(1, Int((size.width * scale).rounded())), height = max(1, Int((size.height * scale).rounded()))
        guard let bitmap = context(width: width, height: height) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: bitmap, flipped: false)
        image.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
        return bitmap.makeImage()
    }

    static func context(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    static func encodePNG(_ image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let encoder = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(encoder, image, nil)
        return CGImageDestinationFinalize(encoder) ? output as Data : nil
    }
}

struct CaptureArchivedFiles {
    static let byteLimit = 18 * 1024 * 1024
    private(set) var assets: [String: CaptureAsset] = [:]
    private var total = 0

    mutating func add(_ image: CaptureArchiveImage) throws -> String {
        guard !image.data.isEmpty, image.data.count <= CaptureArchiveImage.byteLimit else {
            throw CaptureImageError.unavailable
        }
        let sha = SHA256.hash(data: image.data).map { String(format: "%02x", $0) }.joined()
        let key = sha + "." + image.ext
        if assets[key] == nil {
            guard total + image.data.count <= Self.byteLimit else {
                throw CaptureError.loadFailed("超过单个画板的素材大小限制。")
            }
            total += image.data.count
            assets[key] = CaptureAsset(sha256: sha, mime: image.mime, data: image.data.base64EncodedString(), bytes: image.data.count)
        }
        return key
    }
}
