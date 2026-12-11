import Foundation

/// 从已提取的网页分段生成可编辑白模，不读取素材文件，也不写入项目。
public struct WebsiteWireframeInferrer: WebsiteWireframeInferring {
    public init() {}

    public func infer(_ kit: WebsiteSourceKit, ids: inout WebsiteIDGenerator) -> WebsiteInference {
        let lookup = InferenceLookup(kit)
        var result = WebsiteInference(blocks: [])
        var sawContent = false
        for (offset, section) in kit.sections.prefix(WebsiteLimits.blocks).enumerated() {
            let source = InferenceSection(section, lookup: lookup)
            let prefix = "第 \(offset + 1) 段："
            guard source.hasContent else {
                result.notes.append(prefix + "没有可用素材，已跳过。")
                continue
            }
            let isContent = section.hint == .hero || section.hint == .content
            let surface = lookup.surface(at: offset, in: kit.sections)
            let choice = source.choose(firstContent: isContent && !sawContent, surface: surface)
            sawContent = sawContent || isContent
            guard var block = BlockPresets.makeBlock(choice.preset, ids: &ids) else {
                result.notes.append(prefix + "找不到对应模板，已跳过。")
                continue
            }
            block.layout.align = BlockLayout.Align(rawValue: section.align) ?? block.layout.align
            block.layout.mediaSide = BlockLayout.MediaSide(rawValue: section.mediaSide) ?? block.layout.mediaSide
            if let columns = section.repeats.filter({ $0 > 0 }).max() {
                block.layout.columns = min(columns, WebsiteLimits.columns.upperBound)
            }
            block.layout.surface = surface ?? block.layout.surface

            let pending = source.fill(&block, ids: &ids)
            let draft = WebsiteDraft(blocks: [block], updatedAt: Date(timeIntervalSince1970: 0))
            let issues = WebsiteValidation.issues(draft, availableAssets: []).blocking
            // 生成门禁把内容欠缺也视作 error；白模必须保留待导入图片和未提供网址的原始按钮。
            // 仅放行这三类内容问题，不放行任何字段长度、链接格式或素材引用错误。
            let incomplete = ["区块没有任何有内容的元素", "按钮缺少链接", "条目组没有填写内容"]
            guard issues.allSatisfy({ incomplete.contains($0.message) }) else {
                result.notes.append(prefix + "结构校验未通过，已跳过。")
                continue
            }
            result.blocks.append(block)
            result.pendingImages.merge(pending) { first, _ in first }
            let followUp = issues.contains { $0.message == "按钮缺少链接" } ? "，部分按钮待补链接" : ""
            result.notes.append(prefix + choice.reason + " → " + block.name + followUp + "。")
        }
        if kit.sections.count > WebsiteLimits.blocks {
            result.notes.append("最多处理前 \(WebsiteLimits.blocks) 段，已截断余下 \(kit.sections.count - WebsiteLimits.blocks) 段。")
        }
        if result.blocks.isEmpty {
            result.blocks = BlockPresets.basicWireframe(ids: &ids)
            result.notes.append("没有可推断的区块，已使用基础白模，请填写内容。")
        }
        return result
    }
}

private struct InferenceLookup {
    let texts: [String: SourceText]
    let images: [String: SourceImage]
    let icons: [String: SourceIcon]
    let pageBackground: InferenceColor?
    let accents: [InferenceColor]

    init(_ kit: WebsiteSourceKit) {
        texts = Dictionary(kit.texts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        images = Dictionary(kit.images.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        icons = Dictionary(kit.icons.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        pageBackground = kit.colors.filter { $0.role == .background && $0.share.isFinite }
            .compactMap { swatch in InferenceColor(swatch.hex).map { ($0, swatch.share) } }
            .max { $0.1 < $1.1 }?.0 ?? InferenceColor("#FFFFFF")
        accents = kit.colors.filter { $0.role == .accent }.compactMap { InferenceColor($0.hex) }
    }

    func surface(at offset: Int, in sections: [SourceSection]) -> BlockLayout.Surface? {
        guard let background = sections[offset].background.flatMap(InferenceColor.init) else { return nil }
        let neighbors = [offset - 1, offset + 1].filter(sections.indices.contains).compactMap { index in
            sections[index].background.flatMap(InferenceColor.init) ?? pageBackground
        }
        guard !neighbors.isEmpty, neighbors.allSatisfy({ background.distance(to: $0) >= 0.10 }) else { return nil }
        if accents.contains(where: { background.distance(to: $0) < 0.10 }) { return .accent }
        if background.chroma >= 0.24 { return .accent }
        return background.brightness < 0.35 ? .inverse : .muted
    }
}

private struct InferenceColor {
    let r: Double, g: Double, b: Double
    init?(_ hex: String) {
        guard hex.first == "#", hex.utf8.count == 7, hex.dropFirst().allSatisfy(\.isHexDigit),
              let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        r = Double((value >> 16) & 255) / 255
        g = Double((value >> 8) & 255) / 255
        b = Double(value & 255) / 255
    }
    var brightness: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }
    var chroma: Double { max(r, g, b) - min(r, g, b) }
    func distance(to other: Self) -> Double {
        hypot(hypot(r - other.r, g - other.g), b - other.b) / sqrt(3)
    }
}

private struct InferenceSection {
    struct Media {
        let id: String, alt: String, width: Double, height: Double
        var small: Bool { width > 0 && height > 0 && width <= 240 && height <= 96 }
        var wide: Bool { width >= height * 1.4 }
        var labeledLogo: Bool {
            let label = alt.lowercased()
            return label.contains("logo") || label.contains("标识") || label.contains("徽标")
        }
    }

    let section: SourceSection
    // 重复项按位置配对；无效 ID 不左移，以免把后一项的素材配到前一项。
    let headingSlots: [SourceText?], bodySlots: [SourceText?], linkSlots: [SourceText?]
    let imageSlots: [Media?], icons: [Media], buttons: [SourceText]
    var headings: [SourceText] { headingSlots.compactMap { $0 } }
    var bodies: [SourceText] { bodySlots.compactMap { $0 } }
    var links: [SourceText] { linkSlots.compactMap { $0 } }
    var images: [Media] { imageSlots.compactMap { $0 } }
    var hasContent: Bool { !headings.isEmpty || !bodies.isEmpty || !buttons.isEmpty || !links.isEmpty || !images.isEmpty || !icons.isEmpty }
    var repeatCount: Int {
        section.repeats.filter { $0 > 0 }.reduce(0) { sum, count in
            let (next, overflow) = sum.addingReportingOverflow(count)
            return overflow ? Int.max : next
        }
    }

    init(_ section: SourceSection, lookup: InferenceLookup) {
        self.section = section
        func text(_ id: String, roles: Set<SourceText.Role>) -> SourceText? {
            guard var entry = lookup.texts[id], roles.contains(entry.role) else { return nil }
            entry.text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !entry.text.isEmpty else { return nil }
            if !WebsiteValidation.isValidHref(entry.href) { entry.href = "" }
            return entry
        }
        headingSlots = section.headings.map { text($0, roles: [.heading]) }
        bodySlots = section.texts.map { text($0, roles: [.body, .caption]) }
        linkSlots = section.links.map { text($0, roles: [.link, .navigation]) }
        buttons = section.buttons.compactMap { text($0, roles: [.button]) }
        imageSlots = section.images.map { id in lookup.images[id].map { Media(id: id, alt: $0.alt, width: $0.width, height: $0.height) } }
        icons = section.icons.compactMap { id in lookup.icons[id].map { Media(id: id, alt: $0.label, width: $0.width, height: $0.height) } }
    }

    // 从上到下命中首条：
    // 信号                                           模板
    // navigation / footer                            nav / footer
    // hero 或首段内容有 H1，有并排大图 / 否则         hero-split / hero-center
    // 至少两条短问句，各有一段回答                    faq
    // 有横排重复、小图像标识、没有逐项长文案          logos
    // 至少三项：都有步骤前缀 / 都以数据为主            steps / metrics
    // 至少三项且每项有图：有条目文案 / 只有图或说明    cards / gallery
    // 短正文、居中、带按钮且背景有明显对比             cta
    // 其余有静态图片 / 无静态图片                     split / text
    func choose(firstContent: Bool, surface: BlockLayout.Surface?) -> (preset: String, reason: String) {
        if section.hint == .navigation { return ("nav", "导航提示") }
        if section.hint == .footer { return ("footer", "页脚提示") }
        if section.hint == .hero || (firstContent && headings.contains { $0.level == 1 }) {
            return heroImage != nil ? ("hero-split", "首段标题与并排大图") : ("hero-center", "首段标题，无并排大图")
        }
        if let faq { return ("faq", "\(faq.questions.count) 组短问答") }
        if isLogoRow { return ("logos", "\(logoMedia.count) 个横排小标识") }
        let count = repeatCount
        if count >= 3 {
            let copy = repeatedCopy(count)
            if (0..<count).allSatisfy({ copy.token(at: $0, matching: Self.stepToken) != nil }) {
                return ("steps", "\(count) 项以序号或步骤词开头")
            }
            if (0..<count).allSatisfy({ copy.token(at: $0, matching: Self.metricToken) != nil }) {
                return ("metrics", "\(count) 项以数字为主")
            }
            if imageSlots.prefix(count).count == count && imageSlots.prefix(count).allSatisfy({ $0 != nil }) {
                let hasCopy = copy.titles.contains { $0 != nil } || copy.bodies.contains { $0?.role == .body }
                return hasCopy ? ("cards", "\(count) 项配图及条目文案") : ("gallery", "\(count) 张并排图片")
            }
        }
        if surface != nil, section.align == "center", !buttons.isEmpty, headings.count <= 1,
           bodies.count <= 2, bodies.reduce(0, { $0 + $1.text.count }) <= 160 {
            return ("cta", "居中短段带按钮，底色与相邻段不同")
        }
        return images.isEmpty ? ("text", "无静态图片，按文字处理") : ("split", "有静态图片，按图文处理")
    }

    var heroImage: Media? {
        guard BlockLayout.MediaSide(rawValue: section.mediaSide) != nil else { return nil }
        return images.first { $0.width >= 240 && $0.height >= 120 }
    }

    var logoMedia: [Media] { images.filter { $0.small && ($0.wide || $0.labeledLogo) } + icons.filter(\.small) }
    var isLogoRow: Bool {
        (section.repeats.max() ?? 0) >= 2 && logoMedia.count >= 2 &&
            images.count + icons.count == logoMedia.count && headings.count <= 1 && bodies.filter { $0.role == .body }.count <= 1
    }

    var faq: (intro: SourceText?, questions: [SourceText], answers: [SourceText])? {
        func isQuestion(_ title: SourceText) -> Bool {
            title.text.count <= 80 && (title.text.hasSuffix("？") || title.text.hasSuffix("?"))
        }
        let intro = headings.first.flatMap { isQuestion($0) ? nil : $0 }
        let questions = Array(headings.dropFirst(intro == nil ? 0 : 1))
        let answers = bodies.filter { $0.role == .body }
        guard questions.count >= 2, questions.allSatisfy(isQuestion), questions.count == answers.count else { return nil }
        return (intro, questions, answers)
    }

    struct RepeatedCopy {
        let introTitle: SourceText?, introBody: SourceText?
        let titles: [SourceText?], bodies: [SourceText?]
        func token(at index: Int, matching parse: (String) -> Token?) -> (Token, inTitle: Bool)? {
            if let title = titles[safe: index] ?? nil, let token = parse(title.text) { return (token, true) }
            if let body = bodies[safe: index] ?? nil, let token = parse(body.text) { return (token, false) }
            return nil
        }
    }

    func repeatedCopy(_ count: Int) -> RepeatedCopy {
        // 单独的标题或超出条目数的首条文案视为区块引导；其余按各角色数组位置对齐。
        let headingOffset = headingSlots.count == 1 || headingSlots.count > count ? 1 : 0
        let bodyOffset = bodySlots.count > count ? 1 : 0
        return RepeatedCopy(introTitle: headingOffset == 1 ? headingSlots.first ?? nil : nil,
                            introBody: bodyOffset == 1 ? bodySlots.first ?? nil : nil,
                            titles: Array(headingSlots.dropFirst(headingOffset).prefix(count)),
                            bodies: Array(bodySlots.dropFirst(bodyOffset).prefix(count)))
    }

    struct Token {
        let value: String, remainder: String
        init?(_ text: String, pattern: String) {
            guard let range = text.range(of: pattern, options: .regularExpression) else { return nil }
            value = String(text[range]).trimmingCharacters(in: .whitespaces)
            remainder = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
    static func stepToken(_ text: String) -> Token? {
        Token(text, pattern: #"^(?:(?i:step)\s*[0-9]+\s*[.．、:：)）-]?|第[一二三四五六七八九十零0-9]+步\s*[:：、]?|步骤\s*[一二三四五六七八九十零0-9]+\s*[:：、.]?|[（(][0-9]+[)）]|[0-9]{1,2}[、)）]|[0-9]{1,2}[.．](?![0-9])|(?:首先|其次|然后|最后|(?i:first|second|third|next|finally)\b)\s*[,，:：、]?)"#)
    }
    static func metricToken(_ text: String) -> Token? {
        Token(text, pattern: #"^(?:[<>≤≥≈~+-]?\s*[¥￥$€£]?\s*[0-9]+(?:[,.，．][0-9]+)*(?:\s*(?i:%|％|[kmb](?![a-z])|ms\b|[x×]|亿|万|千|倍|秒|分钟|小时|天|年|家|次|个|位|人|件))?\+?)(?![0-9A-Za-z])"#)
    }
}

private extension InferenceSection {
    func fill(_ block: inout WebsiteBlock, ids: inout WebsiteIDGenerator) -> [String: String] {
        var remaining = block.elements
        var elements: [BlockElement] = []
        var pending: [String: String] = [:]
        let blockID = block.id
        func take(_ kind: ElementKind, ids: inout WebsiteIDGenerator) -> BlockElement {
            if let index = remaining.firstIndex(where: { $0.kind == kind }) { return remaining.remove(at: index) }
            return BlockPresets.makeElement(kind, ids: &ids)
        }
        func appendText(_ kind: ElementKind, _ text: String, href: String = "", ids: inout WebsiteIDGenerator) {
            guard !text.isEmpty, elements.count < WebsiteLimits.elementsPerBlock else { return }
            var element = take(kind, ids: &ids)
            let limit = switch kind {
            case .heading, .eyebrow: WebsiteLimits.headingLength
            case .button: WebsiteLimits.labelLength
            default: WebsiteLimits.textLength
            }
            element.text = Self.clip(text, to: limit)
            element.href = href
            elements.append(element)
        }
        func appendLinks(ids: inout WebsiteIDGenerator) {
            guard !links.isEmpty else { return }
            var group = take(.links, ids: &ids)
            let templateItems = group.items
            group.items = links.prefix(WebsiteLimits.linksPerElement).enumerated().map { index, link in
                ElementItem(id: templateItems[safe: index]?.id ?? ids.make("itm"),
                            title: Self.clip(link.text, to: WebsiteLimits.labelLength), href: link.href)
            }
            elements.append(group)
        }

        var titles = headings
        var paragraphs = bodies
        var media = images.isEmpty ? icons : images
        let display = remaining.first(where: { $0.kind == .items })?.display
        var itemMedia: [Media?] = []
        var itemCopy = repeatedCopy(repeatCount)
        var itemCount = repeatCount
        switch display {
        case .faq:
            if let faq {
                titles = [faq.intro].compactMap { $0 }
                paragraphs = bodies.filter { $0.role == .caption }
                itemCount = faq.questions.count
                itemCopy = RepeatedCopy(introTitle: nil, introBody: nil, titles: faq.questions.map(Optional.some),
                                        bodies: faq.answers.map(Optional.some))
            }
        case .logos:
            itemMedia = logoMedia.map(Optional.some)
            itemCount = itemMedia.count
            if bodies.count > 1 { paragraphs = bodies.filter { $0.role == .body } }
            itemCopy = RepeatedCopy(introTitle: nil, introBody: nil, titles: [],
                                    bodies: bodies.filter { $0.role == .caption }.map(Optional.some))
            media = []
        case .cards, .gallery, .metrics, .steps:
            titles = [itemCopy.introTitle].compactMap { $0 }
            paragraphs = [itemCopy.introBody].compactMap { $0 }
            if display == .cards || display == .gallery {
                itemMedia = Array(imageSlots.prefix(itemCount))
                media = imageSlots.dropFirst(itemCount).compactMap { $0 }
            }
        default: break
        }

        if block.preset == "hero-split" || block.preset == "hero-center" {
            if let primaryIndex = titles.firstIndex(where: { $0.level == 1 }), primaryIndex > 0 {
                let main = titles.remove(at: primaryIndex)
                appendText(.eyebrow, titles.removeFirst().text, ids: &ids)
                titles.insert(main, at: 0)
            } else if let lead = paragraphs.first, lead.role == .caption, lead.text.count <= WebsiteLimits.headingLength {
                appendText(.eyebrow, paragraphs.removeFirst().text, ids: &ids)
            }
            if let heroImage, let index = media.firstIndex(where: { $0.id == heroImage.id }), index > 0 {
                media.insert(media.remove(at: index), at: 0)
            }
        }
        if block.preset == "footer" { appendLinks(ids: &ids) }
        appendText(.heading, titles.first?.text ?? "", ids: &ids)
        // 模板只预留一个标题槽；多余的小标题仍保留在正文中。
        let body = (titles.dropFirst().map(\.text) + paragraphs.map(\.text)).joined(separator: "\n\n")
        if block.preset == "nav" { appendLinks(ids: &ids) }
        appendText(.text, body, ids: &ids)

        if let display {
            var group = take(.items, ids: &ids)
            let templateItems = group.items
            group.items = (0..<min(itemCount, WebsiteLimits.itemsPerElement)).map { index in
                let heading = itemCopy.titles[safe: index] ?? nil
                let paragraph = itemCopy.bodies[safe: index] ?? nil
                let link = linkSlots[safe: index] ?? nil
                let photo = itemMedia[safe: index] ?? nil
                let itemID = templateItems[safe: index]?.id ?? ids.make("itm")
                var title = heading?.text ?? "", text = paragraph?.text ?? "", meta = ""
                let parse = display == .steps ? Self.stepToken : Self.metricToken
                if (display == .steps || display == .metrics), let (token, inTitle) = itemCopy.token(at: index, matching: parse) {
                    meta = token.value
                    if inTitle { title = token.remainder } else { text = token.remainder }
                }
                if title.isEmpty { title = link?.text ?? "" }
                if let photo { pending["\(blockID)/\(group.id)/\(itemID)"] = photo.id }
                return ElementItem(id: itemID, title: Self.clip(title, to: WebsiteLimits.itemFieldLength),
                                   text: Self.clip(text, to: WebsiteLimits.itemFieldLength), meta: Self.clip(meta, to: WebsiteLimits.itemFieldLength),
                                   href: [heading, paragraph, link].compactMap { $0?.href }.first { !$0.isEmpty } ?? "",
                                   alt: Self.clip(photo?.alt ?? "", to: WebsiteLimits.itemFieldLength))
            }
            if !group.items.isEmpty { elements.append(group) }
        } else if block.preset != "nav", block.preset != "footer" {
            appendLinks(ids: &ids)
        }

        // 至少为首图保留一个槽（如果有图），其余按钮与图片在区块上限内按顺序添加。
        let buttonBudget = WebsiteLimits.elementsPerBlock - elements.count - (media.isEmpty ? 0 : 1)
        for button in buttons.prefix(max(0, buttonBudget)) {
            appendText(.button, button.text, href: button.href, ids: &ids)
            if elements.filter({ $0.kind == .button }).count > 1, elements.last?.variant == "primary" {
                elements[elements.count - 1].variant = "secondary"
            }
        }
        for photo in media.prefix(WebsiteLimits.elementsPerBlock - elements.count) {
            var element = take(.image, ids: &ids)
            element.alt = Self.clip(photo.alt, to: WebsiteLimits.altLength)
            pending["\(blockID)/\(element.id)"] = photo.id
            elements.append(element)
        }
        block.elements = elements
        return pending
    }

    static func clip(_ text: String, to limit: Int) -> String {
        text.count <= limit ? text : String(text.prefix(limit - 1)) + "…"
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
