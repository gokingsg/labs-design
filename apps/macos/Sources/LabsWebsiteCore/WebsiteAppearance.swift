import Foundation

/// v2 的覆盖值，空字段继续跟随站点风格。
public struct WebsiteAppearance: Codable, Equatable, Sendable {
    public var accent: String?
    public var titleSize: Int?
    public var bodySize: Int?
    public var spacing: Int?
    public var serif: Bool?
    public init() {}
}

public enum WebsiteCrop: String, Codable, CaseIterable, Sendable {
    case natural, landscape, portrait, square, contain
    public var title: String {
        switch self {
        case .natural: "原比例"
        case .landscape: "横幅 16∶9"
        case .portrait: "竖幅 4∶5"
        case .square: "方形"
        case .contain: "完整显示"
        }
    }
}

public extension BlockElement {
    /// 同一条目在不同展示方式间可逆切换，仅投影到当前可见字段。
    func visibleItem(_ item: ElementItem) -> ElementItem {
        var value = item
        if kind == .links { return ElementItem(id: item.id, title: item.title, href: item.href) }
        guard kind == .items else { return item }
        switch display ?? .cards {
        case .gallery, .logos: value.title = ""; value.text = ""; value.meta = ""; value.href = ""
        case .cards: value.meta = ""
        case .list: value.meta = ""; value.href = ""
        case .metrics, .steps, .faq:
            value.asset = nil; value.alt = ""; value.href = ""
            if display == .metrics { value.text = "" }
            if display == .faq { value.meta = "" }
        }
        return value
    }
}

public extension WebsiteDraft {
    var displayed: WebsiteDraft {
        var value = self
        for b in blocks.indices {
            for (e, element) in blocks[b].elements.enumerated() where !element.items.isEmpty {
                value.blocks[b].elements[e].items = element.items.map(element.visibleItem)
            }
        }
        return value
    }

    /// 在格式校验之外解析页面级引用。旧版本再次交付时同样执行。
    var deliveryIssues: [WebsiteIssue] {
        let targets = Dictionary(grouping: blocks, by: \.id)
        var issues: [WebsiteIssue] = []
        for block in blocks {
            for element in block.elements {
                func report(_ text: String, _ item: String?, _ field: String) {
                    issues.append(.init(block: block.id, element: element.id, item: item,
                                        field: field, severity: .error, message: text))
                }
                func check(_ href: String, _ item: String?) {
                    if href.hasPrefix("#"), targets[String(href.dropFirst())]?.count != 1 {
                        report("页内链接没有唯一目标，请重新选择区块", item, "href")
                    }
                }
                if element.kind == .button { check(element.href, nil) }
                for item in element.items.map(element.visibleItem) {
                    check(item.href, item.id)
                    if element.kind == .links {
                        if !WebsiteFieldRules.blank(item.title), item.href.isEmpty { report("请为链接选择目标", item.id, "href") }
                        if WebsiteFieldRules.blank(item.title), !item.href.isEmpty { report("请填写链接文字", item.id, "title") }
                    }
                    if element.kind == .items, element.display == .gallery || element.display == .logos, item.asset == nil {
                        report("请添加图片或移除空条目", item.id, "asset")
                    }
                    if element.kind == .items, element.display == .faq,
                       WebsiteFieldRules.blank(item.title) != WebsiteFieldRules.blank(item.text) {
                        report("请补全问题和回答", item.id, WebsiteFieldRules.blank(item.title) ? "title" : "text")
                    }
                }
            }
        }
        return issues
    }
}
