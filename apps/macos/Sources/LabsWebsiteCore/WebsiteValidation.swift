import Foundation

public enum WebsiteValidation: WebsiteValidating {
    public static func issues(_ draft: WebsiteDraft, availableAssets: Set<String>) -> [WebsiteIssue] {
        var issues: [WebsiteIssue] = []
        for block in draft.displayed.blocks {
            func report(_ message: String, _ severity: WebsiteIssue.Severity = .error,
                        element: String? = nil, item: String? = nil, field: String? = nil) {
                issues.append(WebsiteIssue(block: block.id, element: element, item: item, field: field,
                                           severity: severity, message: message))
            }

            if !block.elements.contains(where: hasContent) { report("区块没有任何有内容的元素") }
            if let problem = WebsiteFieldRules.length("name", "区块名称", block.name, WebsiteLimits.blockNameLength) {
                report(problem.message, field: problem.field)
            }
            if block.layout.arrangement == .split && !block.elements.contains(where: hasImage) {
                report("左右排列的区块没有图片", .warning, field: "layout")
            }
            if block.preset == "nav", !block.elements.contains(where: hasNavigationLink) {
                report("导航没有链接", .warning, field: "href")
            }

            for element in block.elements {
                func checkHref(_ href: String, item: String? = nil) {
                    // 超长由字段规则报告，避免同一字段重复提示。
                    if !href.isEmpty && href.count <= WebsiteLimits.hrefLength && !isValidHref(href) {
                        report(WebsiteFieldRules.invalidHref, element: element.id, item: item, field: "href")
                    }
                }
                func checkAsset(_ asset: String?, alt: String, item: String? = nil) {
                    guard let asset else { return }
                    if !WebsiteFieldRules.isAssetReference(asset) || !availableAssets.contains(asset) {
                        report(WebsiteFieldRules.unavailableAsset, element: element.id, item: item, field: "asset")
                    }
                    if WebsiteFieldRules.blank(alt) {
                        report("图片缺少替代文字", .warning, element: element.id, item: item, field: "alt")
                    }
                }

                if element.kind == .heading && WebsiteFieldRules.blank(element.text) {
                    report("标题不能为空", element: element.id, field: "text")
                }
                if element.kind == .button {
                    let hasText = !WebsiteFieldRules.blank(element.text)
                    if hasText && element.href.isEmpty {
                        report("按钮缺少链接", element: element.id, field: "href")
                    } else if !hasText && !element.href.isEmpty {
                        report("按钮缺少文字", element: element.id, field: "text")
                    }
                }
                if element.kind == .items && !element.items.contains(where: hasItemContent) {
                    report("条目组没有填写内容", element: element.id, field: "items")
                }
                for problem in WebsiteFieldRules.elementLengths(element) {
                    report(problem.message, element: element.id, field: problem.field)
                }
                checkHref(element.href)
                checkAsset(element.asset, alt: element.alt)

                for item in element.items {
                    for problem in WebsiteFieldRules.itemLengths(item, in: element.kind) {
                        report(problem.message, element: element.id, item: item.id, field: problem.field)
                    }
                    checkHref(item.href, item: item.id)
                    checkAsset(item.asset, alt: item.alt, item: item.id)
                }
            }
        }
        return issues
    }

    public static func isValidHref(_ href: String) -> Bool {
        guard !href.isEmpty, href.count <= WebsiteLimits.hrefLength,
              href.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil else { return false }
        if href.hasPrefix("#") { return href.count > 1 }
        guard !href.contains("\\"), let colon = href.firstIndex(of: ":") else { return false }
        let rest = href[href.index(after: colon)...]
        switch href[..<colon].lowercased() {
        case "http", "https":
            guard rest.hasPrefix("//"), let url = URL(string: href), let host = url.host, !host.isEmpty else { return false }
            // URL.host 去掉 IPv6 方括号，用原始主机字段区分字面地址与转义后的普通主机名。
            if let rawHost = URLComponents(string: href)?.percentEncodedHost, rawHost.hasPrefix("["), rawHost.hasSuffix("]") {
                return isIPv6(String(rawHost.dropFirst().dropLast()))
            }
            // 检查解析后的主机，而不是只判断 URL 看起来有协议。
            let name = host.hasSuffix(".") ? host.dropLast() : host[...]
            return !name.isEmpty && name.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
                !label.isEmpty && label.first != "-" && label.last != "-" &&
                    label.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 }
            }
        case "mailto", "tel":
            return !rest.isEmpty && !rest.hasPrefix("//") && rest.first != "?" && rest.first != "#"
        default:
            return false
        }
    }

    private static func isIPv6(_ host: String) -> Bool {
        let halves = host.components(separatedBy: "::")
        guard halves.count <= 2 else { return false }
        var count = 0
        for (index, half) in halves.enumerated() where !half.isEmpty {
            let groups = half.split(separator: ":", omittingEmptySubsequences: false)
            for (offset, group) in groups.enumerated() {
                if group.contains("."), index == halves.count - 1, offset == groups.count - 1 {
                    let bytes = group.split(separator: ".", omittingEmptySubsequences: false)
                    guard bytes.count == 4, bytes.allSatisfy({ part in
                        part.utf8.allSatisfy { (48...57).contains($0) } && UInt8(part) != nil
                    }) else { return false }
                    count += 2
                } else {
                    guard (1...4).contains(group.utf8.count), group.utf8.allSatisfy({
                        (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
                    }) else { return false }
                    count += 1
                }
            }
        }
        return halves.count == 2 ? count < 8 : count == 8
    }

    private static func hasContent(_ element: BlockElement) -> Bool {
        switch element.kind {
        case .eyebrow, .heading, .text: !WebsiteFieldRules.blank(element.text)
        case .button: !WebsiteFieldRules.blank(element.text) && !element.href.isEmpty
        case .image: element.asset.map { !$0.isEmpty } ?? false
        case .items: element.items.contains(where: hasItemContent)
        case .links: element.items.contains { !WebsiteFieldRules.blank($0.title) && !$0.href.isEmpty }
        case .divider: false
        }
    }

    private static func hasItemContent(_ item: ElementItem) -> Bool {
        // 链接和替代文字为附属字段，单独填写不会构成可见内容。
        [item.title, item.text, item.meta].contains { !WebsiteFieldRules.blank($0) } || (item.asset.map { !$0.isEmpty } ?? false)
    }

    private static func hasImage(_ element: BlockElement) -> Bool {
        switch element.kind {
        case .image: element.asset.map { !$0.isEmpty } ?? false
        case .items: element.items.contains { $0.asset.map { !$0.isEmpty } ?? false }
        default: false
        }
    }

    private static func hasNavigationLink(_ element: BlockElement) -> Bool {
        element.kind == .links && element.items.contains { !WebsiteFieldRules.blank($0.title) && isValidHref($0.href) }
    }
}
