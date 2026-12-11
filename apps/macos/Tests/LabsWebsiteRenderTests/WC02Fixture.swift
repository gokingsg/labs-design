import Foundation
import CoreGraphics
import ImageIO
import LabsWebsiteCore
import LabsWebsiteRender

// 手工构造 15 个模板形态，不依赖 WC01。这里的文字和图片只用于测试和证据样例。
enum WC02Fixture {
    static let imageIDs = (1...3).map { String(format: "ast_%016x", $0) }
    static func asset(_ index: Int) -> String { "asset:示例项目/\(imageIDs[index])" }

    static func resolve(_ reference: String, folder: URL = URL(fileURLWithPath: "/")) -> SiteAssetSource? {
        guard let index = imageIDs.indices.first(where: { asset($0) == reference }) else { return nil }
        let id = imageIDs[index]
        return SiteAssetSource(reference: reference, assetID: id, fileURL: folder.appendingPathComponent("\(id).png"),
                               fileExtension: "png", width: 320, height: 180)
    }

    static func draft() -> WebsiteDraft {
        var ids = WebsiteIDGenerator.sequential(start: 256)
        func element(_ kind: ElementKind, _ text: String = "", _ variant: String = "", href: String = "",
                     image: Int? = nil, alt: String = "", display: ItemsDisplay? = nil, items: [ElementItem] = []) -> BlockElement {
            BlockElement(id: ids.make("el"), kind: kind, variant: variant, text: text, href: href,
                         asset: image.map(asset), alt: alt, display: display, items: items)
        }
        func item(_ title: String = "", _ text: String = "", meta: String = "", href: String = "",
                  image: Int? = nil, alt: String = "") -> ElementItem {
            ElementItem(id: ids.make("itm"), title: title, text: text, meta: meta, href: href, asset: image.map(asset), alt: alt)
        }
        var blocks: [WebsiteBlock] = []
        func anchor(_ number: Int) -> String { "#" + blockID(number) }
        func block(_ preset: String, _ name: String, _ layout: BlockLayout = .init(), _ elements: [BlockElement]) {
            blocks.append(WebsiteBlock(id: blockID(blocks.count + 1), preset: preset, name: name, layout: layout, elements: elements))
        }
        func heading(_ title: String, _ level: String = "h2") -> BlockElement { element(.heading, title, level) }
        func group(_ display: ItemsDisplay, _ items: [ElementItem]) -> BlockElement { element(.items, display: display, items: items) }
        block("nav", "导航栏", .init(arrangement: .bar, spacing: .compact), [
            heading("纸与光", "h3"), element(.links, items: [
                item("展览介绍", href: anchor(3)), item("作品与策展", href: anchor(6)), item("观展指南", href: anchor(7)),
                item("展厅图集", href: anchor(8)), item("活动日程", href: anchor(10)), item("常见问题", href: anchor(13)),
            ]), element(.button, "参观信息", "secondary", href: anchor(14)),
        ])
        block("hero-center", "居中首屏", .init(align: .center, spacing: .spacious, surface: .inverse), [
            element(.eyebrow, "离线演示站点 · 图文均为测试示例"), heading("纸与光：阅读一座展厅", "h1"),
            element(.text, "一场从印刷、书籍与纸面实验出发的展览。", "lead"),
            element(.button, "浏览作品", "primary", href: anchor(6)), element(.button, "观展指南", "secondary", href: anchor(7)),
        ])
        block("hero-split", "图文首屏", .init(arrangement: .split, width: .wide), [
            element(.eyebrow, "展览序章"), heading("向纸的深处走", "h1"),
            element(.text, "纹理留下手的痕迹，光让它们变得可见。", "lead"),
            element(.button, "了解展览", "primary", href: anchor(4)), element(.button, "浏览图集", "link", href: anchor(8)),
            element(.image, image: 0, alt: "叠在深绿色背景上的几何纸片"),
        ])
        block("split", "图文并列", .init(arrangement: .split, align: .trailing, mediaSide: .start, surface: .muted), [
            heading("沿着纸纹观看"), element(.image, image: 1, alt: "暖色几何图形"),
            element(.text, "从材料开始，沿着纤维、印迹和折痕观察一件作品如何形成。", "body"),
        ])
        block("text", "纯文本", .init(width: .narrow), [
            heading("关于展览"), element(.text, "展览以三个独立空间呈现不同的纸面实践。\n你可以不按顺序，从任何一处开始。", "body"),
            element(.divider), element(.text, "展览信息仅用于样式验收。", "small"),
        ])
        block("cards", "卡片组", .init(surface: .muted), [heading("作品与策展"), group(.cards, [
            item("叠印实验", "在重复中观察微小偏移。", href: anchor(8), image: 2, alt: "蓝色构图"),
            item("材料档案", "用纸样记录触感与纤维。", image: 1, alt: "暖色构图"),
            item("折叠练习", "让平面自然占据空间。", image: 0, alt: "绿色构图"),
        ])])
        block("list", "图文列表", .init(width: .narrow), [heading("观展指南"), group(.list, [
            item("从一楼出发", "领取展厅地图后可以自由参观。", image: 0, alt: "示例地图配图"),
            item("预留停留时间", "纸张和光线随观赏角度变化。", href: anchor(13)),
        ])])
        block("gallery", "图片墙", .init(width: .full, surface: .muted), [heading("展厅图集"), group(.gallery, [
            item(image: 0, alt: "绿色展厅配图"), item(image: 1, alt: "暖色展厅配图"), item(image: 2, alt: "蓝色展厅配图"),
        ])])
        block("metrics", "关键数据", .init(align: .center, columns: 4), [heading("展览一览"), group(.metrics, [
            item("纸面作品", meta: "48"), item("创作者", meta: "12"), item("展厅", meta: "3"), item("开放周数", meta: "6"),
        ])])
        block("steps", "步骤流程", .init(columns: 4, surface: .muted), [heading("沿着参观路线"), group(.steps, [
            item("领取地图", "从序厅进入。", meta: "10:00"), item("自由参观", "探索三间展厅。", meta: "10:15"),
            item("体验印刷", "参加纸面工作坊。", meta: "11:00"), item("留下书签", "写下观展感受。", meta: "11:45"),
        ])])
        block("logos", "标识墙", .init(align: .center, columns: 6), [heading("合作单位"), group(.logos, [
            item(image: 0, alt: "工作室示例标识"), item(image: 1, alt: "展厅示例标识"), item(image: 2, alt: "出版方示例标识"),
        ])])
        block("quote", "引言", .init(align: .center, width: .narrow, surface: .muted), [
            element(.text, "纸并不沉默。它记得每一次触摸。", "quote"), element(.eyebrow, "策展手记"),
        ])
        block("faq", "常见问题", .init(width: .narrow), [heading("常见问题"), group(.faq, [
            item("需要预约吗？", "这是测试站点，没有真实预约服务。"), item("如何查看图片？", "可以离线打开这个页面。"),
        ])])
        block("cta", "行动引导", .init(align: .center, spacing: .spacious, surface: .accent), [
            heading("再走一遍纸上展厅"), element(.text, "从你留意的那件作品开始。"),
            element(.button, "回到开头", "primary", href: anchor(1)),
        ])
        block("footer", "页脚", .init(arrangement: .bar, spacing: .compact, surface: .inverse), [
            element(.links, items: [item("关于展览", href: anchor(5)), item("常见问题", href: anchor(13))]),
            element(.text, "纸与光 · 离线测试示例", "small"),
        ])
        return WebsiteDraft(blocks: blocks, updatedAt: Date(timeIntervalSince1970: 0))
    }

    static func blockID(_ number: Int) -> String { String(format: "blk_%08x", number) }

    static func makePNG(_ url: URL, index: Int) -> Bool {
        guard let context = CGContext(data: nil, width: 320, height: 180, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
        let palettes: [[(CGFloat, CGFloat, CGFloat)]] = [
            [(0.16, 0.29, 0.24), (0.56, 0.68, 0.60), (0.89, 0.88, 0.79)],
            [(0.50, 0.25, 0.18), (0.81, 0.53, 0.35), (0.95, 0.82, 0.59)],
            [(0.19, 0.30, 0.47), (0.37, 0.56, 0.70), (0.84, 0.88, 0.89)],
        ]
        let palette = palettes[index]
        func fill(_ color: Int, _ rect: CGRect) {
            let (r, g, b) = palette[color]
            context.setFillColor(red: r, green: g, blue: b, alpha: 1)
            context.fill(rect)
        }
        fill(0, CGRect(x: 0, y: 0, width: 320, height: 180))
        context.translateBy(x: 160, y: 90)
        context.rotate(by: CGFloat(index - 1) * 0.19 - 0.18)
        fill(1, CGRect(x: -105, y: -48, width: 205, height: 106))
        context.rotate(by: 0.32)
        fill(2, CGRect(x: -62, y: -36, width: 134, height: 74))
        for row in 0..<5 { fill(1, CGRect(x: -46, y: -21 + 10 * row, width: 65 + 6 * row, height: 1)) }
        guard let image = context.makeImage(), let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
            return false
        }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination)
    }
}
