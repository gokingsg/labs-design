import Foundation

public enum WebsiteEditor: WebsiteEditing {
    public static func apply(_ edit: WebsiteEdit, to draft: inout WebsiteDraft,
                             ids: inout WebsiteIDGenerator) throws -> WebsiteSelection {
        // 只在整条命令成功后发布修改；包括含多个子元素的整体替换。
        var next = draft
        let selection = try applyEdit(edit, to: &next, ids: &ids)
        draft = next
        return selection
    }

    private static func applyEdit(_ edit: WebsiteEdit, to draft: inout WebsiteDraft,
                                  ids: inout WebsiteIDGenerator) throws -> WebsiteSelection {
        switch edit {
        case let .insertBlock(preset, at):
            try checkLimit(draft.blocks.count + 1, WebsiteLimits.blocks, .blockLimit, "页面区块")
            try checkIndex(at, 0...draft.blocks.count)
            guard let block = BlockPresets.makeBlock(preset, ids: &ids) else {
                throw WebsiteEditError(.unknownPreset, "找不到区块模板")
            }
            try registerNew(block, in: draft)
            draft.blocks.insert(block, at: at)
            return WebsiteSelection(block: block.id)
        case let .duplicateBlock(id):
            let index = try index(of: id, in: draft.blocks, title: "区块")
            try checkLimit(draft.blocks.count + 1, WebsiteLimits.blocks, .blockLimit, "页面区块")
            var block = draft.blocks[index]
            block.id = ids.make("blk")
            for e in block.elements.indices {
                block.elements[e].id = ids.make("el")
                if block.elements[e].href == "#" + id { block.elements[e].href = "#" + block.id }
                for i in block.elements[e].items.indices {
                    block.elements[e].items[i].id = ids.make("itm")
                    if block.elements[e].items[i].href == "#" + id { block.elements[e].items[i].href = "#" + block.id }
                }
            }
            try registerNew(block, in: draft)
            draft.blocks.insert(block, at: index + 1)
            return WebsiteSelection(block: block.id)
        case let .removeBlock(id):
            let b = try index(of: id, in: draft.blocks, title: "区块")
            draft.blocks.remove(at: b)
            return WebsiteSelection(block: neighbor(in: draft.blocks, at: b))
        case let .moveBlock(id, to):
            let b = try index(of: id, in: draft.blocks, title: "区块")
            try move(&draft.blocks, from: b, to: to)
            return WebsiteSelection(block: id)
        case let .renameBlock(id, name):
            let b = try index(of: id, in: draft.blocks, title: "区块")
            try checkName(name)
            draft.blocks[b].name = name
            return WebsiteSelection(block: id)
        case let .setLayout(id, layout):
            let b = try index(of: id, in: draft.blocks, title: "区块")
            try checkLayout(layout)
            draft.blocks[b].layout = layout
            return WebsiteSelection(block: id)
        case let .addElement(block, kind, at):
            let b = try index(of: block, in: draft.blocks, title: "区块")
            let count = draft.blocks[b].elements.count
            try checkLimit(count + 1, WebsiteLimits.elementsPerBlock, .elementLimit, "区块元素")
            let target = at ?? count
            try checkIndex(target, 0...count)
            let element = BlockPresets.makeElement(kind, ids: &ids)
            var used = usedIDs(in: draft)
            try register(element, in: &used)
            draft.blocks[b].elements.insert(element, at: target)
            return WebsiteSelection(block: block, element: element.id)
        case let .removeElement(block, element):
            let (b, e) = try locate(block: block, element: element, in: draft)
            draft.blocks[b].elements.remove(at: e)
            return WebsiteSelection(block: block, element: neighbor(in: draft.blocks[b].elements, at: e))
        case let .moveElement(block, element, to):
            let (b, e) = try locate(block: block, element: element, in: draft)
            try move(&draft.blocks[b].elements, from: e, to: to)
            return WebsiteSelection(block: block, element: element)
        case let .updateElement(block, element):
            let (b, e) = try locate(block: block, element: element.id, in: draft)
            let old = draft.blocks[b].elements[e]
            guard old.kind == element.kind else { throw WebsiteEditError(.kindChanged, "不能更改元素种类") }
            try checkElement(element)
            var used = usedIDs(in: draft)
            used.remove(old.id)
            for item in old.items { used.remove(item.id) }
            try register(element, in: &used)
            draft.blocks[b].elements[e] = element
            return WebsiteSelection(block: block, element: element.id)
        case let .addItem(block, element, at):
            let (b, e) = try locate(block: block, element: element, in: draft)
            let group = draft.blocks[b].elements[e]
            let count = group.items.count
            try checkItemLimit(kind: group.kind, count: count + 1)
            let target = at ?? count
            try checkIndex(target, 0...count)
            let item = ElementItem(id: ids.make("itm"))
            var used = usedIDs(in: draft)
            try register(item.id, prefix: "itm", in: &used)
            draft.blocks[b].elements[e].items.insert(item, at: target)
            return WebsiteSelection(block: block, element: element, item: item.id)
        case let .removeItem(block, element, item):
            let (b, e, i) = try locate(block: block, element: element, item: item, in: draft)
            draft.blocks[b].elements[e].items.remove(at: i)
            return WebsiteSelection(block: block, element: element, item: neighbor(in: draft.blocks[b].elements[e].items, at: i))
        case let .moveItem(block, element, item, to):
            let (b, e, i) = try locate(block: block, element: element, item: item, in: draft)
            try move(&draft.blocks[b].elements[e].items, from: i, to: to)
            return WebsiteSelection(block: block, element: element, item: item)
        case let .updateItem(block, element, item):
            let (b, e, i) = try locate(block: block, element: element, item: item.id, in: draft)
            try checkItem(item, kind: draft.blocks[b].elements[e].kind)
            draft.blocks[b].elements[e].items[i] = item
            return WebsiteSelection(block: block, element: element, item: item.id)
        case let .setStyle(style):
            guard style == nil || SiteStyles.style(style) != nil else { throw invalid("找不到站点风格") }
            draft.style = style
            return WebsiteSelection()
        case let .setAssetGroups(groups):
            var seen: Set<String> = []
            let clean = groups.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && seen.insert($0).inserted }
            try checkLimit(clean.count, WebsiteLimits.assetGroups, .invalidValue, "素材分组")
            for name in clean {
                try check(WebsiteFieldRules.length("assetGroups", "素材分组名称", name, WebsiteLimits.assetGroupNameLength))
            }
            draft.assetGroups = clean
            return WebsiteSelection()
        case let .replaceBlocks(blocks):
            try checkLimit(blocks.count, WebsiteLimits.blocks, .blockLimit, "页面区块")
            var used: Set<String> = []
            for block in blocks {
                try checkBlock(block)
                try register(block, in: &used)
            }
            draft.blocks = blocks
            return WebsiteSelection(block: blocks.first?.id)
        }
    }

    private static func index<T: Identifiable>(of id: String, in values: [T], title: String) throws -> Int where T.ID == String {
        guard let index = values.firstIndex(where: { $0.id == id }) else {
            throw WebsiteEditError(.notFound, "找不到\(title)")
        }
        return index
    }

    private static func locate(block: String, element: String, in draft: WebsiteDraft) throws -> (Int, Int) {
        let b = try index(of: block, in: draft.blocks, title: "区块")
        return (b, try index(of: element, in: draft.blocks[b].elements, title: "元素"))
    }

    private static func locate(block: String, element: String, item: String, in draft: WebsiteDraft) throws -> (Int, Int, Int) {
        let (b, e) = try locate(block: block, element: element, in: draft)
        let group = draft.blocks[b].elements[e]
        guard group.kind == .items || group.kind == .links else { throw invalid("只有条目组和链接组可以编辑条目") }
        return (b, e, try index(of: item, in: group.items, title: "条目"))
    }

    private static func neighbor<T: Identifiable>(in values: [T], at index: Int) -> T.ID? {
        values.isEmpty ? nil : values[min(index, values.count - 1)].id
    }

    private static func move<T>(_ values: inout [T], from: Int, to: Int) throws {
        // 目标是移动后的索引，不是插入缝隙；末项的索引为 count - 1。
        try checkIndex(to, 0...(values.count - 1))
        let value = values.remove(at: from)
        values.insert(value, at: to)
    }

    private static func checkIndex(_ index: Int, _ range: ClosedRange<Int>) throws {
        guard range.contains(index) else { throw WebsiteEditError(.invalidIndex, "位置超出范围") }
    }

    private static func checkLimit(_ count: Int, _ limit: Int, _ code: WebsiteEditError.Code, _ title: String) throws {
        guard count <= limit else { throw WebsiteEditError(code, "\(title)最多 \(limit) 个") }
    }

    private static func invalid(_ message: String) -> WebsiteEditError { WebsiteEditError(.invalidValue, message) }

    private static func check(_ problem: WebsiteFieldRules.Problem?) throws {
        if let problem { throw invalid(problem.message) }
    }

    private static func checkName(_ name: String) throws {
        guard !WebsiteFieldRules.blank(name) else { throw invalid("区块名称不能为空") }
        try check(WebsiteFieldRules.length("name", "区块名称", name, WebsiteLimits.blockNameLength))
    }

    private static func checkLayout(_ layout: BlockLayout) throws {
        guard WebsiteLimits.columns.contains(layout.columns) else { throw invalid("列数必须在 1 到 6 之间") }
    }

    private static func checkBlock(_ block: WebsiteBlock) throws {
        try checkName(block.name)
        try checkLayout(block.layout)
        try checkLimit(block.elements.count, WebsiteLimits.elementsPerBlock, .elementLimit, "区块元素")
        for element in block.elements { try checkElement(element) }
    }

    private static func checkElement(_ element: BlockElement) throws {
        let variants = element.kind.variants
        guard variants.isEmpty ? element.variant.isEmpty : variants.contains(element.variant) else {
            throw invalid("\(element.kind.title)不支持该样式")
        }
        guard element.kind == .items || element.display == nil else { throw invalid("只有条目组可以设置展示方式") }
        try check(WebsiteFieldRules.elementLengths(element).first)
        try checkReferences(href: element.href, asset: element.asset)
        if !element.items.isEmpty { try checkItemLimit(kind: element.kind, count: element.items.count) }
        for item in element.items { try checkItem(item, kind: element.kind) }
    }

    private static func checkItemLimit(kind: ElementKind, count: Int) throws {
        switch kind {
        case .items: try checkLimit(count, WebsiteLimits.itemsPerElement, .itemLimit, "条目组条目")
        case .links: try checkLimit(count, WebsiteLimits.linksPerElement, .itemLimit, "链接组链接")
        default: throw invalid("只有条目组和链接组可以包含条目")
        }
    }

    private static func checkItem(_ item: ElementItem, kind: ElementKind) throws {
        try check(WebsiteFieldRules.itemLengths(item, in: kind).first)
        try checkReferences(href: item.href, asset: item.asset)
    }

    private static func checkReferences(href: String, asset: String?) throws {
        guard href.isEmpty || WebsiteValidation.isValidHref(href) else { throw invalid(WebsiteFieldRules.invalidHref) }
        guard asset.map(WebsiteFieldRules.isAssetReference) ?? true else { throw invalid("图片引用格式不正确") }
    }

    private static func usedIDs(in draft: WebsiteDraft) -> Set<String> {
        var used: Set<String> = []
        for block in draft.blocks {
            used.insert(block.id)
            for element in block.elements {
                used.insert(element.id)
                for item in element.items { used.insert(item.id) }
            }
        }
        return used
    }

    private static func register(_ id: String, prefix: String, in used: inout Set<String>) throws {
        let suffix = id.utf8.dropFirst(prefix.utf8.count + 1)
        guard id.hasPrefix(prefix + "_"), suffix.count == 8,
              suffix.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw invalid("标识格式不正确")
        }
        guard used.insert(id).inserted else { throw invalid("标识重复，请重试") }
    }

    private static func register(_ element: BlockElement, in used: inout Set<String>) throws {
        try register(element.id, prefix: "el", in: &used)
        for item in element.items { try register(item.id, prefix: "itm", in: &used) }
    }

    private static func register(_ block: WebsiteBlock, in used: inout Set<String>) throws {
        try register(block.id, prefix: "blk", in: &used)
        for element in block.elements { try register(element, in: &used) }
    }

    private static func registerNew(_ block: WebsiteBlock, in draft: WebsiteDraft) throws {
        try checkBlock(block)
        var used = usedIDs(in: draft)
        try register(block, in: &used)
    }
}
