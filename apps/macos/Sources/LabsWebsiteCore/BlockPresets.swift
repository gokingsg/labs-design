import Foundation

public enum BlockPresets: BlockPresetCatalog {
    private struct Recipe {
        let preset: BlockPreset
        let layout: BlockLayout
        let elements: [ElementKind]
        let variants: [Int: String]
        let display: ItemsDisplay

        init(_ id: String, _ name: String, _ category: String, _ summary: String, _ symbol: String,
             _ layout: BlockLayout, _ elements: [ElementKind], variants: [Int: String] = [:], display: ItemsDisplay = .cards) {
            preset = BlockPreset(id: id, name: name, category: category, summary: summary, symbol: symbol)
            self.layout = layout
            self.elements = elements
            self.variants = variants
            self.display = display
        }
    }

    public static let categories = ["导航与页脚", "首屏", "内容", "数据与流程", "信任", "转化"]
    private static let recipes: [Recipe] = [
        Recipe("nav", "导航栏", categories[0], "在页首放置品牌、导航链接和入口按钮。", "menubar",
               .init(arrangement: .bar, width: .wide, spacing: .compact), [.heading, .links, .button], variants: [0: "h3"]),
        Recipe("footer", "页脚", categories[0], "在页尾收纳常用链接和版权说明。", "rectangle.bottomthird.inset.filled",
               .init(arrangement: .bar, width: .wide, spacing: .compact, surface: .muted), [.links, .text], variants: [1: "small"]),
        Recipe("hero-center", "居中首屏", categories[1], "用居中的标题和按钮介绍网站。", "text.aligncenter",
               .init(align: .center, spacing: .spacious), [.eyebrow, .heading, .text, .button, .button],
               variants: [1: "h1", 2: "lead", 4: "secondary"]),
        Recipe("hero-split", "图文首屏", categories[1], "把开场文案和主视觉放在首屏两侧。", "rectangle.split.2x1",
               .init(arrangement: .split, mediaSide: .end, width: .wide, spacing: .spacious),
               [.eyebrow, .heading, .text, .button, .button, .image], variants: [1: "h1", 2: "lead", 4: "secondary"]),
        Recipe("split", "图文并列", categories[2], "用一张图片配合标题与正文。", "sidebar.right",
               .init(arrangement: .split), [.heading, .text, .image]),
        Recipe("text", "纯文本", categories[2], "以较窄的版心呈现标题和长文。", "doc.text",
               .init(width: .narrow), [.heading, .text]),
        Recipe("cards", "卡片组", categories[2], "用三列卡片并排介绍同类内容。", "square.grid.3x3",
               .init(columns: 3, width: .wide), [.heading, .items]),
        Recipe("list", "图文列表", categories[2], "将带图的条目逐行排列。", "list.bullet",
               .init(columns: 1), [.heading, .items], display: .list),
        Recipe("gallery", "图片墙", categories[2], "用三列网格集中展示一组图片。", "photo.on.rectangle.angled",
               .init(columns: 3, width: .wide), [.heading, .items], display: .gallery),
        Recipe("metrics", "关键数据", categories[3], "用四列突出关键数字和说明。", "chart.bar",
               .init(align: .center, columns: 4, width: .wide, surface: .muted), [.heading, .items], display: .metrics),
        Recipe("steps", "步骤流程", categories[3], "按顺序展示四个步骤或时间节点。", "list.number",
               .init(columns: 4, width: .wide), [.heading, .items], display: .steps),
        Recipe("logos", "标识墙", categories[4], "集中陈列客户、伙伴或品牌标识。", "square.grid.3x2",
               .init(align: .center, columns: 6, width: .wide), [.heading, .items], display: .logos),
        Recipe("quote", "引言", categories[4], "居中呈现一段引言及其署名。", "quote.opening",
               .init(align: .center, width: .narrow, surface: .muted), [.text, .eyebrow], variants: [0: "quote"]),
        Recipe("faq", "常见问题", categories[5], "用可展开的问答回应常见疑问。", "questionmark.bubble",
               .init(columns: 1, width: .narrow), [.heading, .items], display: .faq),
        Recipe("cta", "行动引导", categories[5], "用醒目的按钮指向报名或其他下一步。", "arrow.right.circle",
               .init(align: .center, spacing: .spacious, surface: .inverse), [.heading, .text, .button]),
    ]

    public static let all = recipes.map(\.preset)
    public static func preset(_ id: String) -> BlockPreset? { all.first { $0.id == id } }

    public static func makeBlock(_ presetID: String, ids: inout WebsiteIDGenerator) -> WebsiteBlock? {
        guard let recipe = recipes.first(where: { $0.preset.id == presetID }) else { return nil }
        let id = ids.make("blk")
        let elements = recipe.elements.enumerated().map { index, kind in
            makeElement(kind, variant: recipe.variants[index], display: recipe.display, linkCount: 4, ids: &ids)
        }
        return WebsiteBlock(id: id, preset: presetID, name: recipe.preset.name, layout: recipe.layout, elements: elements)
    }

    public static func makeElement(_ kind: ElementKind, ids: inout WebsiteIDGenerator) -> BlockElement {
        makeElement(kind, variant: nil, display: .cards, linkCount: 3, ids: &ids)
    }

    private static func makeElement(_ kind: ElementKind, variant: String?, display: ItemsDisplay, linkCount: Int,
                                    ids: inout WebsiteIDGenerator) -> BlockElement {
        let id = ids.make("el")
        let count: Int
        switch kind {
        case .items:
            switch display {
            case .cards, .list: count = 3
            case .metrics, .steps, .faq: count = 4
            case .logos, .gallery: count = 6
            }
        case .links: count = linkCount
        default: count = 0
        }
        return BlockElement(id: id, kind: kind, variant: variant ?? kind.variants.first ?? "",
                            display: kind == .items ? display : nil,
                            items: (0..<count).map { _ in ElementItem(id: ids.make("itm")) })
    }

    public static func basicWireframe(ids: inout WebsiteIDGenerator) -> [WebsiteBlock] {
        ["nav", "hero-split", "metrics", "steps", "faq", "cta", "footer"].compactMap { makeBlock($0, ids: &ids) }
    }
}
