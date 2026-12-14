import Foundation
import LabsWebsiteCore

struct BlockRenderer {
    var preview = false
    private(set) var hasCoverArt = false
    private(set) var assets: [SiteAssetFile] = []
    private(set) var notes: [String] = []
    private var filesByPath: [String: SiteAssetSource] = [:]

    mutating func section(_ block: WebsiteBlock, resolveAsset: (String) -> SiteAssetSource?) -> HTMLNode {
        let layout = block.layout
        let columns = min(max(layout.columns, WebsiteLimits.columns.lowerBound), WebsiteLimits.columns.upperBound)
        var classes = ["block", "layout--\(layout.arrangement.rawValue)", "align--\(layout.align.rawValue)",
                       "media--\(layout.mediaSide.rawValue)", "width--\(layout.width.rawValue)",
                       "spacing--\(layout.spacing.rawValue)", "surface--\(layout.surface.rawValue)", "columns--\(columns)"]
        if let crop = layout.crop { classes.append("crop--" + crop.rawValue) }
        // 先按草稿顺序解析，再分栏；视觉位置不影响素材顺序和说明顺序。
        var rendered: [(kind: ElementKind, node: HTMLNode)] = block.elements.compactMap { element in
            if block.preset == "hero-split", layout.arrangement == .split, element.kind == .image,
               element.asset == nil, !block.elements.contains(where: { $0.kind == .image && $0.asset != nil }) {
                hasCoverArt = true
                return (kind: element.kind, node: HTMLNode.tag("div", [("class", "cover-art"), ("aria-hidden", "true")], []))
            }
            let node = render(element, resolveAsset: resolveAsset)
            return node.map { (kind: element.kind, node: $0) }
        }
        // 只有整个区块没有内容时才保留可点选的区域，空按钮和空链接不占版面。
        if preview && rendered.isEmpty {
            rendered.append((.text, .copy("div", [("data-placeholder", "true"), ("class", "draft-slot")], "")))
        }
        let content: [HTMLNode]
        if layout.arrangement == .split {
            let media = rendered.filter { $0.kind == .image }.map(\.node)
            let copy = groupButtons(rendered.filter { $0.kind != .image })
            content = [media.isEmpty ? nil : .tag("div", [("class", "block__media")], media),
                       copy.isEmpty ? nil : .tag("div", [("class", "block__copy")], copy)].compactMap { $0 }
        } else {
            content = groupButtons(rendered)
        }
        return .tag("section", [("data-block", block.id), ("data-preset", block.preset),
                                ("class", classes.joined(separator: " ")), ("id", block.id)],
                    content.isEmpty ? [] : [.tag("div", [("class", "block__inner")], content)])
    }

    private func groupButtons(_ nodes: [(kind: ElementKind, node: HTMLNode)]) -> [HTMLNode] {
        var grouped: [HTMLNode] = []
        var buttons: [HTMLNode] = []
        for (kind, node) in nodes {
            if kind == .button {
                buttons.append(node)
            } else {
                if !buttons.isEmpty { grouped.append(.tag("div", [("class", "buttons")], buttons)); buttons = [] }
                grouped.append(node)
            }
        }
        if !buttons.isEmpty { grouped.append(.tag("div", [("class", "buttons")], buttons)) }
        return grouped
    }

    private mutating func render(_ element: BlockElement, resolveAsset: (String) -> SiteAssetSource?) -> HTMLNode? {
        let text = element.text.siteContent
        let variants = element.kind.variants
        let variant = variants.contains(element.variant) ? element.variant : variants.first ?? ""
        switch element.kind {
        case .eyebrow:
            return text.map { .copy("p", [("class", "eyebrow")], $0) }
        case .heading:
            return text.map { .copy(variant, $0) }
        case .text:
            return text.map { .copy(variant == "quote" ? "blockquote" : "p", [("class", "text--\(variant)")], $0) }
        case .button:
            guard let text else { return nil }
            guard let href = Self.link(element.href) else {
                return preview ? .copy("span", [("class", "button button--\(variant)"), ("data-placeholder", "true")], text) : nil
            }
            return .copy("a", [("class", "button button--\(variant)"), ("href", href)], text)
        case .image:
            return image(element.asset, alt: element.alt, resolveAsset: resolveAsset)
        case .items:
            let display = element.display ?? .cards
            let children = element.items.compactMap { item($0, display: display, resolveAsset: resolveAsset) }
            guard !children.isEmpty else { return nil }
            let tag = display == .faq ? "div" : display == .steps ? "ol" : "ul"
            return .tag(tag, [("class", "items items--\(display.rawValue)")], children)
        case .links:
            let links: [HTMLNode] = element.items.compactMap { item in
                guard let title = item.title.siteContent else { return nil }
                guard let href = Self.link(item.href) else {
                    return preview ? .tag("li", [], [.copy("span", [("data-placeholder", "true")], title)]) : nil
                }
                return .tag("li", [], [.copy("a", [("href", href)], title)])
            }
            return links.isEmpty ? nil : .tag("nav", [("class", "links")], [.tag("ul", [], links)])
        case .divider:
            return .tag("hr")
        }
    }

    private mutating func item(_ item: ElementItem, display: ItemsDisplay, resolveAsset: (String) -> SiteAssetSource?) -> HTMLNode? {
        let media = image(item.asset, alt: item.alt, resolveAsset: resolveAsset)
        let href = Self.link(item.href)
        let title = item.title.siteContent
        let text = item.text.siteContent
        let meta = item.meta.siteContent
        guard media != nil || title != nil || text != nil || meta != nil || href != nil else { return nil }

        func link(_ label: String) -> HTMLNode? { href.map { .copy("a", [("href", $0)], label) } }
        if display == .faq {
            let summary = title ?? text ?? meta ?? item.alt.siteContent ?? "详情"
            // 标题缺失时将首个非空文案用作摘要，不重复显示同一字段。
            let answer = [media, title == nil ? nil : text.map { .copy("p", $0) },
                          title == nil && text == nil ? nil : meta.map { .copy("p", [("class", "item__meta")], $0) },
                          link("查看详情")].compactMap { $0 }
            return .tag("details", [], [.copy("summary", summary)] +
                        (answer.isEmpty ? [] : [.tag("div", [("class", "item__copy")], answer)]))
        }

        let heading = title.map { label in HTMLNode.tag("h3", [], [link(label) ?? .text(label)]) }
        let annotation = meta.map { HTMLNode.copy("p", [("class", "item__meta")], $0) }
        let body = text.map { HTMLNode.copy("p", $0) }
        let caption = (display == .metrics || display == .steps ? [annotation, heading, body] : [heading, body, annotation])
        let linkedMedia = media.map { node in
            // 无可用替代文字时保留可访问的文字链接，不产生无名称的图片链接。
            if title == nil, let href, item.alt.siteContent != nil {
                return HTMLNode.tag("a", [("href", href)], [node])
            }
            return node
        }
        let fallbackLink = title == nil && (media == nil || item.alt.siteContent == nil) ? link("查看详情") : nil
        let copy = (caption + [fallbackLink]).compactMap { $0 }
        let content = [linkedMedia, copy.isEmpty ? nil : .tag("div", [("class", "item__copy")], copy)].compactMap { $0 }
        return .tag("li", [], content)
    }

    private mutating func image(_ value: String?, alt: String, resolveAsset: (String) -> SiteAssetSource?) -> HTMLNode? {
        guard let reference = value?.siteContent else { return nil }
        let assetLabel = reference.split(separator: "/").last.map(String.init) ?? reference
        guard reference.hasPrefix("asset:"), let source = resolveAsset(reference), source.fileURL.isFileURL,
              Self.safeComponent(source.assetID), Self.safeComponent(source.fileExtension) else {
            notes.append("图片「\(alt.siteContent ?? assetLabel)」无法读取，已跳过")
            return nil
        }
        let path = "assets/\(source.assetID).\(source.fileExtension)"
        let firstSource: SiteAssetSource
        if let existing = filesByPath[path] {
            firstSource = existing
        } else {
            filesByPath[path] = source
            assets.append(SiteAssetFile(source: source, path: path))
            firstSource = source
        }
        var attributes = [("src", path), ("alt", alt), ("loading", "lazy")]
        if let width = firstSource.width, width > 0 { attributes.append(("width", String(width))) }
        if let height = firstSource.height, height > 0 { attributes.append(("height", String(height))) }
        return .tag("img", attributes)
    }

    private static func safeComponent(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.allSatisfy { (48...57).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 }
    }

    // 这是 HTML 输出边界的协议白名单；生成前的内容校验和定位仍由 WC01 负责。
    private static func link(_ raw: String) -> String? {
        guard let value = raw.siteContent, value.count <= WebsiteLimits.hrefLength,
              value.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        if value.hasPrefix("#") { return value.count > 1 ? value : nil }
        guard let colon = value.firstIndex(of: ":") else { return nil }
        switch value[..<colon].lowercased() {
        case "http", "https":
            guard let host = URLComponents(string: value)?.host, !host.isEmpty else { return nil }
        case "mailto", "tel":
            guard value.index(after: colon) < value.endIndex else { return nil }
        default: return nil
        }
        return value
    }
}

private extension String {
    var siteContent: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
