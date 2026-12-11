import Foundation

struct WebsiteCaptureMedia {
    struct Occurrence {
        let id: String
        let isIcon: Bool
        let box: WebsiteCaptureRect
    }
    private enum Bitmap {
        case ready(Data, mime: String, ext: String, digest: String)
        case missing, unsupported
    }

    private(set) var images: [SourceImage] = []
    private(set) var icons: [SourceIcon] = []
    private(set) var files: [String: Data] = [:]
    private(set) var missing = 0
    private(set) var unsupported = 0
    private(set) var truncated = false
    private var ids: [String: (id: String, isIcon: Bool)] = [:]
    private var bitmaps: [String: Bitmap] = [:]

    mutating func visit(_ node: WebsiteCaptureNode, assets: [String: WebsiteCaptureDocument.View.Asset]) throws -> [Occurrence] {
        var result: [Occurrence] = []
        if node.type == "svg", node.box.area > 0, let raw = node.svg, let svg = Self.namespacedSVG(raw) {
            let data = Data(svg.utf8)
            let digest = try WebsiteSourceDigest.sha256(data)
            if let item = add(data, digest: digest, mime: "image/svg+xml", ext: "svg", box: node.box, label: node.label, isIcon: true) {
                result.append(item)
            }
        } else if node.type == "image", let item = try bitmap(node.src, box: node.box, label: node.label, assets: assets) {
            result.append(item)
        }
        if let snapshots = node.styles?.bgSnapshot, !snapshots.isEmpty {
            for snapshot in snapshots {
                let box = WebsiteCaptureRect(x: node.box.x, y: node.box.y, w: snapshot.w ?? node.box.w, h: snapshot.h ?? node.box.h)
                if let item = try bitmap(snapshot.file, box: box, label: "", assets: assets) { result.append(item) }
            }
        } else if let ref = node.styles?.bgImage,
                  let item = try bitmap(ref, box: node.box, label: "", assets: assets) {
            result.append(item)
        }
        return result
    }

    private mutating func bitmap(_ reference: String?, box: WebsiteCaptureRect, label: String,
                                 assets: [String: WebsiteCaptureDocument.View.Asset]) throws -> Occurrence? {
        let threshold = Double(WebsiteSourceLimits.iconMaxSide)
        let isIcon = box.w <= threshold && box.h <= threshold
        guard box.area > 0, isIcon || (box.w > threshold && box.h > threshold) else { return nil }
        guard let reference, reference.hasPrefix("/web-assets/") else { missing += 1; return nil }
        let key = String(reference.dropFirst("/web-assets/".count))
        let bitmap: Bitmap
        if let cached = bitmaps[key] { bitmap = cached }
        else {
            if let asset = assets[key], let base64 = asset.data, let data = Data(base64Encoded: base64), !data.isEmpty {
                let mime = asset.mime?.lowercased() ?? ""
                if let ext = Self.bitmapExtension(mime: mime, data: data) {
                    bitmap = .ready(data, mime: mime, ext: ext, digest: try WebsiteSourceDigest.sha256(data))
                } else { bitmap = .unsupported }
            } else { bitmap = .missing }
            bitmaps[key] = bitmap
        }
        switch bitmap {
        case .missing: missing += 1; return nil
        case .unsupported: unsupported += 1; return nil
        case let .ready(data, mime, ext, digest):
            return add(data, digest: digest, mime: mime, ext: ext, box: box, label: label, isIcon: isIcon)
        }
    }

    private mutating func add(_ data: Data, digest: String, mime: String, ext: String, box: WebsiteCaptureRect,
                              label: String, isIcon: Bool) -> Occurrence? {
        if let existing = ids[digest] { return .init(id: existing.id, isIcon: existing.isIcon, box: box) }
        guard isIcon ? icons.count < WebsiteSourceLimits.icons : images.count < WebsiteSourceLimits.images else {
            truncated = true; return nil
        }
        let file = "\(isIcon ? "icons" : "images")/\(digest.prefix(16)).\(ext)"
        guard files[file] == nil else { return nil } // 不覆盖极少见的 64 位文件名前缀碰撞。
        let id: String
        if isIcon {
            id = "ico_\(icons.count + 1)"
            icons.append(.init(id: id, file: file, mime: mime, width: box.w, height: box.h, label: label))
        } else {
            id = "img_\(images.count + 1)"
            images.append(.init(id: id, file: file, mime: mime, width: box.w, height: box.h, alt: label, bytes: data.count))
        }
        ids[digest] = (id, isIcon)
        files[file] = data
        return .init(id: id, isIcon: isIcon, box: box)
    }

    private static func namespacedSVG(_ svg: String) -> String? {
        guard let opening = svg.range(of: #"^\s*<svg(?=[\s/>])[^>]*>"#, options: .regularExpression) else { return nil }
        guard svg[opening].range(of: #"\sxmlns\s*="#, options: .regularExpression) == nil else { return svg }
        guard let start = svg.range(of: "<svg", range: opening) else { return nil }
        var svg = svg
        svg.insert(contentsOf: " xmlns=\"http://www.w3.org/2000/svg\"", at: start.upperBound)
        return svg
    }

    private static func bitmapExtension(mime: String, data: Data) -> String? {
        switch mime {
        case "image/png" where data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]): return "png"
        case "image/jpeg" where data.starts(with: [255, 216, 255]): return "jpg"
        case "image/gif" where data.starts(with: "GIF87a".utf8) || data.starts(with: "GIF89a".utf8): return "gif"
        case "image/webp" where data.starts(with: "RIFF".utf8) && data.dropFirst(8).starts(with: "WEBP".utf8): return "webp"
        default: return nil
        }
    }
}
