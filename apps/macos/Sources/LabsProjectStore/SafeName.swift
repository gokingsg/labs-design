import Foundation

public enum SafeName: Sendable {
    public struct MediaType: Equatable, Sendable {
        public let mime: String
        public let fileExtension: String
        public let kind: AssetKind
    }

    public static func sanitize(_ name: String) -> String {
        let filtered = String(name.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0) && !("/:\\".unicodeScalars.contains($0))
        })
        let trimmed = String(filtered.unicodeScalars.drop(while: { $0 == "." || CharacterSet.whitespacesAndNewlines.contains($0) }))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let result = String(trimmed.prefix(80)).trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? "未命名" : result
    }

    /// 返回包含扩展名的文件名；空扩展名用于目录。
    public static func unique(_ base: String, ext: String, in directory: URL) throws -> String {
        try unique(base, ext: ext, in: directory, fixedSuffix: "")
    }

    static func unique(_ base: String, ext: String, in directory: URL, fixedSuffix: String) throws -> String {
        guard ext.isEmpty || (ext.utf8.count <= 32 && StoreIO.validToken(ext)) else { throw StorePath.outside(ext) }
        let path = try StorePath(directory)
        let stem = sanitize(base)
        let ending = ext.isEmpty ? "" : ".\(ext)"
        for number in 1...Int.max {
            let suffix = fixedSuffix + (number == 1 ? "" : " \(number)")
            let candidate = fitted(stem, suffix: suffix, ending: ending) + ending
            // 当作占位，即使它是悬空符号链接，也不会用这个名字去读写。
            if try StoreIO.type(path.root.appendingPathComponent(candidate)) == nil { return candidate }
        }
        throw StoreIO.ioError(directory, "无法分配唯一名称")
    }

    static func fitted(_ base: String, suffix: String, ending: String = "") -> String {
        var available = 255 - suffix.utf8.count - ending.utf8.count
        let prefix = base.prefix(max(0, 80 - suffix.count)).prefix { character in
            available -= String(character).utf8.count
            return available >= 0
        }
        return (prefix.isEmpty ? "未命名" : String(prefix)) + suffix
    }

    private static let types: [MediaType] = [
        .init(mime: "image/png", fileExtension: "png", kind: .image),
        .init(mime: "image/jpeg", fileExtension: "jpg", kind: .image),
        .init(mime: "image/webp", fileExtension: "webp", kind: .image),
        .init(mime: "image/gif", fileExtension: "gif", kind: .image),
        .init(mime: "text/html", fileExtension: "html", kind: .design),
        .init(mime: "application/zip", fileExtension: "zip", kind: .file),
        .init(mime: "application/json", fileExtension: "json", kind: .file),
        .init(mime: "application/pdf", fileExtension: "pdf", kind: .file)
    ]

    public static func mediaType(forMIME mime: String) throws -> MediaType {
        guard let type = types.first(where: { $0.mime == mime.lowercased() }) else {
            throw ProjectStoreError(.unsupportedType, "不支持的素材类型：\(mime)")
        }
        return type
    }

    public static func mediaType(forExtension ext: String) throws -> MediaType {
        let normalized = ext.lowercased()
        guard let type = types.first(where: { $0.fileExtension == (normalized == "jpeg" ? "jpg" : normalized) }) else {
            throw ProjectStoreError(.unsupportedType, "不支持的文件扩展名：\(ext)")
        }
        return type
    }
}
