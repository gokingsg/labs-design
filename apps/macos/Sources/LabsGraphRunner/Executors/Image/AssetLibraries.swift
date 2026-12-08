import Foundation
import LabsGraphCore
#if canImport(CoreGraphics)
import CoreGraphics
import ImageIO
#endif

/// 风格库与插画库（`server/styles.js` / `server/illustrations.js` / `server/pose-composite.js`）。
/// 清单与素材由 PC09 迁入 `RunnerResources`（这里禁止直接访问网络）。
enum AssetLibraries {

    // MARK: 风格（server/styles.js）

    static func styleManifest() throws -> StyleManifest { try RunnerCatalogs.styles() }

    static func styleAsset(_ id: String) throws -> CatalogEntry {
        guard let entry = try RunnerCatalogs.styles().assets.first(where: { $0["id"] == id }) else {
            throw RunnerError("元素不存在，请重新选择。")
        }
        return entry
    }

    /// 真实清单的元素字节（测试可注入模拟字节；web 是读文件）。
    static var styleBytesOverride: ((String) throws -> ImageBytes)?

    static func styleBytes(_ id: String) throws -> ImageBytes {
        if let override = styleBytesOverride { return try override(id) }
        let asset = try styleAsset(id)
        let path = asset["path"]
        let url = try RunnerResources.url("styles/" + path)
        return ImageBytes(data: try Data(contentsOf: url), mime: ImageSupport.mimeForPath(url.path),
                          name: (path as NSString).lastPathComponent)
    }

    /// styles.resolve(value)：校验并解析风格选择；返回 null 表示未使用。
    static func resolveStyle(_ value: JSONValue?) throws -> JSONValue? {
        guard let value, value != .null else { return nil }
        let manifest = try styleManifest()
        let styleId = value["styleId"]?.stringValue
        if styleId != manifest.id { throw RunnerError("风格不存在。") }
        let elementIds = value["elementIds"]?.arrayValue?.compactMap { $0.stringValue } ?? []
        if elementIds.count > 6 || Set(elementIds).count != elementIds.count {
            throw RunnerError("元素参考应为最多6个不同素材。")
        }
        let elements = try elementIds.map { id -> [String: JSONValue] in
            let asset = try styleAsset(id)
            return ["id": .string(asset["id"]),
                    "name": .string(asset["name"]),
                    "category": .string(asset["category"]),
                    "view": .string(asset["view"])]
        }
        return .object([
            "styleId": .string(manifest.id),
            "revision": .string(manifest.revision),
            "definition": manifest.style["generation_prompt_en"] ?? .null,
            "elements": .array(elements.map(JSONValue.object)),
            "elementIds": .array(elementIds.map(JSONValue.string)),
            "brief": .string(JSStringify.sliceUTF16(value["brief"]?.stringValue ?? "", 4000)),
            "reason": .string(JSStringify.sliceUTF16(value["reason"]?.stringValue ?? "", 1500)),
        ])
    }

    /// styles.catalog() 的清单 JSON 字符串（AI 选人用；键序与源一致）。
    static func styleCatalogJSON() throws -> String {
        let manifest = try styleManifest()
        let entries: [JSONValue] = manifest.assets.map { asset in
            .object([
                "id": .string(asset["id"]),
                "name": .string(asset["name"]),
                "category": .string(asset["category"]),
                "classification": .string(asset["classification"]),
                "view": .string(asset["view"]),
            ])
        }
        return JSStringify.stringify(.array(entries))
    }

    /// server/styles.js publicAsset：清单原样展开 + url。
    static func stylePublicAsset(_ asset: CatalogEntry) -> JSONValue {
        var object = asset.fields
        object["url"] = .string("/api/styles/assets/" + encodeURI(asset["id"]))
        return .object(object)
    }

    // MARK: 插画（server/illustrations.js / shared/illustrations.js）

    struct IllustrationEntry {
        var id: String
        var name: String
        var kind: String
        var characterId: String
        var action: String
        var view: String
        var path: String
        /// 清单原始字段（publicAsset / metadata 用）。
        var fields: [String: JSONValue]
        /// 合成参考的成员（manifest 原始条目）。
        var members: [CatalogEntry]?
    }

    /// 合并人物参考的合成 id 前缀（shared/illustrations.js POSE_COMPOSITE_PREFIX）。
    static let poseCompositePrefix = "poseboard_v1_"

    static func illustrationGet(_ id: String) throws -> IllustrationEntry {
        if id.hasPrefix(poseCompositePrefix) {
            guard let members = decodePoseComposite(id) else {
                throw RunnerError("合并人物参考无效，请重新准备参考。")
            }
            // server/illustrations.js：kind 'pose-composite'，name 为成员名 ' + ' 连接。
            return IllustrationEntry(id: id, name: members.map { $0["name"] }.joined(separator: " + "),
                                     kind: "pose-composite", characterId: "",
                                     action: "Selected poses", view: "Combined", path: "",
                                     fields: [:], members: members)
        }
        guard let entry = try RunnerCatalogs.illustrations().assets.first(where: { $0["id"] == id }) else {
            throw RunnerError("人物素材不存在，请重新选择。")
        }
        return IllustrationEntry(id: id, name: entry["name"], kind: entry["kind"],
                                 characterId: entry["characterId"], action: entry["action"],
                                 view: entry["view"], path: entry["path"], fields: entry.fields,
                                 members: nil)
    }

    /// shared/illustrations.js decodePoseCompositeId。
    private static func decodePoseComposite(_ id: String) -> [CatalogEntry]? {
        let body = String(id.dropFirst(poseCompositePrefix.count))
        let parts = body.split(separator: "~").map(String.init)
        guard parts.count >= 2, parts.count <= 6 else { return nil }
        var members: [CatalogEntry] = []
        var characters: Set<String> = []
        for part in parts {
            guard let entry = try? RunnerCatalogs.illustrations().assets.first(where: { $0["id"] == part }),
                  entry["kind"] == "pose", !entry["characterId"].isEmpty,
                  !characters.contains(entry["characterId"])
            else { return nil }
            characters.insert(entry["characterId"])
            members.append(entry)
        }
        return members
    }

    /// illustrations.bytes(id)：普通素材读文件；合成 id 走 12 项缓存的接触单合成。
    static var illustrationBytesOverride: ((String) throws -> ImageBytes)?

    static func illustrationBytes(_ id: String) throws -> ImageBytes {
        if let override = illustrationBytesOverride { return try override(id) }
        let entry = try illustrationGet(id)
        if let members = entry.members {
            return try poseCompositeBytes(members: members)
        }
        let url = try RunnerResources.url("illustrations/" + entry.path)
        return ImageBytes(data: try Data(contentsOf: url), mime: "image/png",
                          name: (entry.path as NSString).lastPathComponent)
    }

    // 源 CACHE_CAP = 12。
    private static var compositeCache: [(id: String, bytes: ImageBytes)] = []

    private static func poseCompositeBytes(members: [CatalogEntry]) throws -> ImageBytes {
        let id = poseCompositePrefix + members.map { $0["id"] }.joined(separator: "~")
        if let hit = compositeCache.first(where: { $0.id == id }) { return hit.bytes }
        let tiles: [Data] = try members.map { member in
            try Data(contentsOf: RunnerResources.url("illustrations/" + member["path"]))
        }
        guard let png = PoseComposite.render(images: tiles) else {
            throw RunnerError("合并人物参考无效，请重新准备参考。")
        }
        let bytes = ImageBytes(data: png, mime: "image/png", name: "selected-poses.png")
        compositeCache.append((id, bytes))
        if compositeCache.count > 12 { compositeCache.removeFirst() }
        return bytes
    }

    /// server/illustrations.js publicAsset：manifest 原样展开 + url。
    static func illustrationPublicAsset(_ entry: IllustrationEntry) -> JSONValue {
        var object: [String: JSONValue]
        if let members = entry.members {
            object = [
                "id": .string(entry.id),
                "kind": .string("pose-composite"),
                "name": .string(entry.name),
                "action": .string("Selected poses"),
                "view": .string("Combined"),
                "members": .array(members.map { .object($0.fields) }),
            ]
        } else {
            object = entry.fields
        }
        object["url"] = .string("/api/illustrations/assets/" + encodeURI(entry.id))
        return .object(object)
    }

    /// JS encodeURIComponent（id 只需要保守转义）。
    static func encodeURI(_ text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.!~*'()")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}

/// server/pose-composite.js：把多张姿势参考排成接触单（3 列网格，640×704 单元）。
/// 源用 resvg（loadSystemFonts:false），字体不加载时文字不渲染；这里同样只排图片（对照表记录）。
enum PoseComposite {
    static let cell = 640
    static let cellHeight = 704
    static let tile = 608

    static func render(images: [Data]) -> Data? {
        #if canImport(CoreGraphics)
        let count = images.count
        guard count > 0 else { return nil }
        let cols = min(3, count)
        let rows = (count + cols - 1) / cols
        let width = cols * cell
        let height = rows * cellHeight
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for (index, data) in images.enumerated() {
            let col = index % cols
            let row = index / cols
            // SVG 单元：图框 (col*640+16, row*704+16, 608, 608)；CG 坐标原点在左下。
            let boxX = CGFloat(col * cell + 16)
            let boxY = CGFloat(height - row * cellHeight - 624)
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { continue }
            let iw = CGFloat(image.width), ih = CGFloat(image.height)
            // preserveAspectRatio="xMidYMid meet"：按比例放入框内（允许放大）。
            let scale = min(CGFloat(tile) / iw, CGFloat(tile) / ih)
            let w = iw * scale, h = ih * scale
            let rect = CGRect(x: boxX + (CGFloat(tile) - w) / 2, y: boxY + (CGFloat(tile) - h) / 2, width: w, height: h)
            context.draw(image, in: rect)
        }
        guard let output = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, output, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
        #else
        return nil
        #endif
    }
}
