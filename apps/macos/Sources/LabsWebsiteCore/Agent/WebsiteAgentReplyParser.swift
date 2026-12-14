import Foundation

extension WebsiteAgentPlanner {
    public func parse(_ text: String, model: String, prompt: WebsiteAgentPrompt, request: WebsiteAgentRequest,
                      ids: inout WebsiteIDGenerator) throws -> WebsiteAgentResult {
        let scope = try fillScope(for: request)
        var result = WebsiteAgentResult(task: request.task, blocks: [], notes: prompt.notes, model: model)
        let data = Data(Self.unfenced(text).utf8)
        if let scope {
            let reply = try Self.decode(FillBlock.self, from: data)
            result.notes += reply.notes ?? []
            result.blocks = request.draft.blocks
            try Self.fill(reply.blocks, scope: scope, result: &result)
        } else {
            let reply = try Self.decode(GeneratedBlock.self, from: data)
            result.notes += reply.notes ?? []
            let sources = Set((request.source?.kit.images.map(\.id) ?? []) + (request.source?.kit.icons.map(\.id) ?? []))
            try Self.generate(reply.blocks, sources: sources, result: &result, ids: &ids)
        }

        // 采用时走同一条编辑命令：整次拒绝长度、数量、标识与结构越界，而不是静默截断。
        // 白模允许尚未填写的元素；完整度（包括项目素材可用性）由后续内容/渲染检查负责。
        var scratch = request.draft
        do {
            _ = try WebsiteEditor.apply(.replaceBlocks(result.blocks), to: &scratch, ids: &ids)
        } catch let error as WebsiteEditError {
            throw WebsiteAgentError(.invalidResponse, "AI 回答不符合网站编辑规则：\(error.message)。")
        }
        let usable = if scope != nil { !result.changes.isEmpty } else {
            result.blocks.contains { Self.hasContent($0, pending: result.pendingImages) }
        }
        guard usable else {
            throw WebsiteAgentError(.empty, scope == nil ? "AI 没有生成可用的区块。" : "AI 没有提出任何文字改动。")
        }
        return result
    }

    private static func unfenced(_ text: String) -> String {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.hasPrefix("```"), value.hasSuffix("```"), value.count >= 6 else { return value }
        var body = value.dropFirst(3).dropLast(3)
        if body.prefix(4).lowercased() == "json" { body = body.dropFirst(4) }
        return body.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decode<Block: Decodable>(_ type: Block.Type, from data: Data) throws -> AgentReply<Block> {
        do { return try JSONDecoder().decode(AgentReply<Block>.self, from: data) }
        catch { throw WebsiteAgentError(.invalidResponse, "AI 回答不是约定的 JSON 对象，或区块字段格式不正确。") }
    }

    private static func generate(_ blocks: [GeneratedBlock], sources: Set<String>, result: inout WebsiteAgentResult,
                                 ids: inout WebsiteIDGenerator) throws {
        try checkCount(blocks.count, limit: WebsiteLimits.blocks, title: "页面区块")
        for proposed in blocks {
            let preset: String
            if BlockPresets.preset(proposed.preset) != nil {
                preset = proposed.preset
            } else {
                preset = "text"
                note("回答使用了未知模板，已改用纯文本模板。", in: &result)
            }
            guard var block = BlockPresets.makeBlock(preset, ids: &ids) else {
                throw WebsiteAgentError(.invalidResponse, "无法建立回答中的区块模板。")
            }
            if let name = proposed.name { block.name = name }
            try checkCount(proposed.elements.count, limit: WebsiteLimits.elementsPerBlock, title: "区块元素")
            for (index, value) in proposed.elements.enumerated() {
                guard let kind = ElementKind(rawValue: value.kind) else {
                    note("回答包含未知元素种类，已忽略该元素。", in: &result)
                    continue
                }
                let existing = block.elements.indices.contains(index) ? block.elements[index] : nil
                var element = if let existing, existing.kind == kind { existing } else { BlockPresets.makeElement(kind, ids: &ids) }
                if let variant = value.variant, variant != element.variant {
                    if kind.variants.contains(variant) {
                        element.variant = variant
                    } else {
                        element.variant = kind.variants.first ?? ""
                        note("回答包含不支持的元素变体，已使用默认变体。", in: &result)
                    }
                }
                element.text = value.text ?? ""
                element.alt = value.alt ?? ""
                element.href = try cleanHref(value.href ?? "", result: &result)
                let key = "\(block.id)/\(element.id)"
                recordImage(value.image, at: key, supported: kind == .image, sources: sources, result: &result)
                if kind == .items, let display = value.display {
                    if let valid = ItemsDisplay(rawValue: display) { element.display = valid }
                    else { note("回答包含未知条目展示方式，已保留默认展示。", in: &result) }
                }
                if let items = value.items, kind == .items || kind == .links {
                    let limit = kind == .links ? WebsiteLimits.linksPerElement : WebsiteLimits.itemsPerElement
                    try checkCount(items.count, limit: limit, title: kind == .links ? "链接组链接" : "条目组条目")
                    element.items = try items.enumerated().map { i, item in
                        let id = element.items.indices.contains(i) ? element.items[i].id : ids.make("itm")
                        recordImage(item.image, at: "\(key)/\(id)", supported: kind == .items, sources: sources, result: &result)
                        return ElementItem(id: id, title: item.title ?? "", text: item.text ?? "", meta: item.meta ?? "",
                                           href: try cleanHref(item.href ?? "", result: &result), alt: item.alt ?? "")
                    }
                } else if value.items?.isEmpty == false {
                    throw WebsiteAgentError(.invalidResponse, "只有条目组和链接组可以包含条目。")
                }
                if existing != nil { block.elements[index] = element } else { block.elements.append(element) }
            }
            result.blocks.append(block)
        }
    }

    private static func fill(_ patches: [FillBlock], scope: Set<String>, result: inout WebsiteAgentResult) throws {
        var seenBlocks: Set<String> = []
        for patch in patches {
            guard scope.contains(patch.id), let b = result.blocks.firstIndex(where: { $0.id == patch.id }) else {
                note("已忽略回答中不在请求范围内的区块 id。", in: &result)
                continue
            }
            guard seenBlocks.insert(patch.id).inserted else {
                note("回答重复填写同一区块，已保留第一次填写。", in: &result)
                continue
            }
            var block = result.blocks[b]
            let at = FieldLocation(block: block.id)
            at.patch(&block.name, with: patch.name, field: "name", result: &result)
            var seenElements: Set<String> = []
            for proposed in patch.elements ?? [] {
                guard let e = block.elements.firstIndex(where: { $0.id == proposed.id }) else {
                    note("已忽略回答中不属于对应区块的元素 id。", in: &result)
                    continue
                }
                guard seenElements.insert(proposed.id).inserted else {
                    note("回答重复填写同一元素，已保留第一次填写。", in: &result)
                    continue
                }
                var element = block.elements[e]
                let at = FieldLocation(block: block.id, element: element.id)
                at.patch(&element.text, with: proposed.text, field: "text", result: &result)
                at.patch(&element.alt, with: proposed.alt, field: "alt", result: &result)
                try at.patch(&element.href, with: proposed.href.map { try cleanHref($0, result: &result) }, field: "href", result: &result)
                var seenItems: Set<String> = []
                for proposed in proposed.items ?? [] {
                    guard let i = element.items.firstIndex(where: { $0.id == proposed.id }) else {
                        note("已忽略回答中不属于对应元素的条目 id。", in: &result)
                        continue
                    }
                    guard seenItems.insert(proposed.id).inserted else {
                        note("回答重复填写同一条目，已保留第一次填写。", in: &result)
                        continue
                    }
                    let links = element.kind == .links, display = element.display ?? .cards
                    var item = element.items[i]
                    let at = FieldLocation(block: block.id, element: element.id, item: item.id)
                    if links || ![.gallery, .logos].contains(display) {
                        at.patch(&item.title, with: proposed.title, field: "title", result: &result)
                    }
                    if !links && [.cards, .list, .steps, .faq].contains(display) {
                        at.patch(&item.text, with: proposed.text, field: "text", result: &result)
                    }
                    if !links && [.metrics, .steps].contains(display) {
                        at.patch(&item.meta, with: proposed.meta, field: "meta", result: &result)
                    }
                    if !links && [.cards, .list, .gallery, .logos].contains(display) {
                        at.patch(&item.alt, with: proposed.alt, field: "alt", result: &result)
                    }
                    if links || display == .cards {
                        try at.patch(&item.href, with: proposed.href.map { try cleanHref($0, result: &result) }, field: "href", result: &result)
                    }
                    element.items[i] = item
                }
                block.elements[e] = element
            }
            result.blocks[b] = block
        }
    }

    private static func checkCount(_ count: Int, limit: Int, title: String) throws {
        guard count <= limit else { throw WebsiteAgentError(.invalidResponse, "\(title)最多 \(limit) 个。") }
    }

    private static func cleanHref(_ href: String, result: inout WebsiteAgentResult) throws -> String {
        guard href.count <= WebsiteLimits.hrefLength else {
            throw WebsiteAgentError(.invalidResponse, "链接不能超过 \(WebsiteLimits.hrefLength) 字。")
        }
        guard !href.isEmpty else { return "" }
        if let scheme = href.split(separator: ":", maxSplits: 1).first?.lowercased(),
           (href.hasPrefix("#") || ["http", "https", "mailto"].contains(scheme)), WebsiteValidation.isValidHref(href) {
            return href
        }
        note("已清空不符合规则的链接，只支持 HTTP(S)、页内锚点和 mailto:。", in: &result)
        return ""
    }

    private static func recordImage(_ image: String?, at key: String, supported: Bool, sources: Set<String>,
                                    result: inout WebsiteAgentResult) {
        guard let image, !image.isEmpty else { return }
        guard sources.contains(image) else {
            note("已忽略来源中不存在的图片或图标 id。", in: &result)
            return
        }
        guard supported else {
            note("已忽略非图片位置上的图片引用。", in: &result)
            return
        }
        result.pendingImages[key] = image
    }

    private static func hasContent(_ block: WebsiteBlock, pending: [String: String]) -> Bool {
        block.elements.contains { element in
            let key = "\(block.id)/\(element.id)"
            switch element.kind {
            case .eyebrow, .heading, .text: return !WebsiteFieldRules.blank(element.text)
            case .button: return !WebsiteFieldRules.blank(element.text) && !element.href.isEmpty
            case .image: return pending[key] != nil
            case .items: return element.items.contains { item in
                pending["\(key)/\(item.id)"] != nil || [item.title, item.text, item.meta].contains { !WebsiteFieldRules.blank($0) }
            }
            case .links: return element.items.contains { !WebsiteFieldRules.blank($0.title) && !$0.href.isEmpty }
            case .divider: return false
            }
        }
    }

    private static func note(_ note: String, in result: inout WebsiteAgentResult) {
        if !result.notes.contains(note) { result.notes.append(note) }
    }
}

private struct FieldLocation {
    let block: String
    var element: String? = nil
    var item: String? = nil

    func patch(_ value: inout String, with proposed: String?, field: String, result: inout WebsiteAgentResult) {
        guard let proposed, value != proposed else { return }
        result.changes.append(WebsiteAgentChange(block: block, element: element, item: item, field: field, before: value, after: proposed))
        value = proposed
    }
}

private struct AgentReply<Block: Decodable>: Decodable {
    let blocks: [Block]
    let notes: [String]?
}

private struct GeneratedBlock: Decodable {
    let preset: String
    let name: String?
    let elements: [GeneratedElement]
}

private struct GeneratedElement: Decodable {
    let kind: String
    let variant, text, href, alt, image, display: String?
    let items: [GeneratedItem]?
}

private struct GeneratedItem: Decodable {
    let title, text, meta, href, alt, image: String?
}

private struct FillBlock: Decodable {
    let id: String
    let name: String?
    let elements: [FillElement]?
}

private struct FillElement: Decodable {
    let id: String
    let text, href, alt: String?
    let items: [FillItem]?
}

private struct FillItem: Decodable {
    let id: String
    let title, text, meta, href, alt: String?
}
