import Foundation

// 编辑时拒绝越界的字段；内容检查还负责定位落盘数据中的同类问题。
enum WebsiteFieldRules {
    struct Problem {
        let field: String
        let message: String
    }

    static func blank(_ value: String) -> Bool {
        value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func length(_ field: String, _ title: String, _ value: String, _ limit: Int) -> Problem? {
        value.count > limit ? Problem(field: field, message: "\(title)不能超过 \(limit) 字") : nil
    }

    static func elementLengths(_ element: BlockElement) -> [Problem] {
        let textLimit: Int
        switch element.kind {
        case .eyebrow, .heading: textLimit = WebsiteLimits.headingLength
        case .button: textLimit = WebsiteLimits.labelLength
        default: textLimit = WebsiteLimits.textLength
        }
        return [length("text", element.kind == .button ? "按钮文字" : element.kind.title, element.text, textLimit),
                length("href", "链接", element.href, WebsiteLimits.hrefLength),
                length("alt", "替代文字", element.alt, WebsiteLimits.altLength)].compactMap { $0 }
    }

    static func itemLengths(_ item: ElementItem, in kind: ElementKind) -> [Problem] {
        let limit = WebsiteLimits.itemFieldLength
        return [length("title", kind == .links ? "链接文字" : "条目标题", item.title, kind == .links ? WebsiteLimits.labelLength : limit),
                length("text", "条目正文", item.text, limit),
                length("meta", "条目附注", item.meta, limit),
                length("href", "链接", item.href, WebsiteLimits.hrefLength),
                length("alt", "条目替代文字", item.alt, limit)].compactMap { $0 }
    }

    static let invalidHref = "链接格式不正确：仅支持 http、https、mailto、tel 或 # 开头的页内锚点"
    static let unavailableAsset = "图片不在当前项目素材中，请重新选择"

    static func isAssetReference(_ reference: String) -> Bool {
        guard reference.hasPrefix("asset:") else { return false }
        let parts = reference.dropFirst("asset:".count).split(separator: "/", omittingEmptySubsequences: false)
        return parts.count == 2 && parts[0] != "library" && parts.allSatisfy { part in
            !part.isEmpty && part != "." && part != ".." &&
                part.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil &&
                !part.contains(":") && !part.contains("\\")
        }
    }
}
