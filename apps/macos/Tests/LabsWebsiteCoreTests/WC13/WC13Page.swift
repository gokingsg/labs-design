import Foundation
import LabsWebsiteCore

/// 手写网站来源夹具；不依赖 WC12、素材文件或网络。
struct WC13Page {
    var kit = WebsiteSourceKit()

    mutating func text(_ text: String, role: SourceText.Role, level: Int? = nil, href: String = "") -> String {
        let id = "txt_\(kit.texts.count + 1)"
        kit.texts.append(SourceText(id: id, role: role, level: level, text: text, href: href))
        return id
    }

    mutating func image(width: Double = 640, height: Double = 360, alt: String = "") -> String {
        let id = "img_\(kit.images.count + 1)"
        kit.images.append(SourceImage(id: id, file: "images/\(id).png", mime: "image/png", width: width, height: height, alt: alt, bytes: 100))
        return id
    }

    mutating func icon(_ label: String) -> String {
        let id = "ico_\(kit.icons.count + 1)"
        kit.icons.append(SourceIcon(id: id, file: "icons/\(id).svg", mime: "image/svg+xml", width: 64, height: 40, label: label))
        return id
    }

    mutating func section(hint: SourceSection.Hint = .content, headings: [String] = [], h1: Bool = false, bodies: [String] = [],
                          caption: String? = nil, buttons: [(String, String)] = [], links: [(String, String)] = [],
                          images: [String] = [], icons: [String] = [], repeats: [Int] = [], align: String = "leading",
                          side: String = "", background: String? = nil) {
        let index = kit.sections.count
        let tag = switch hint { case .navigation: "nav"; case .footer: "footer"; default: "section" }
        let captionIDs = caption.map { [text($0, role: .caption)] } ?? []
        let headingIDs = headings.enumerated().map { text($0.element, role: .heading, level: h1 && $0.offset == 0 ? 1 : 2) }
        let bodyIDs = bodies.map { text($0, role: .body) }
        let buttonIDs = buttons.map { text($0.0, role: .button, href: $0.1) }
        let linkIDs = links.map { text($0.0, role: hint == .navigation ? .navigation : .link, href: $0.1) }
        kit.sections.append(SourceSection(index: index, tag: tag, hint: hint, top: Double(index * 480), height: 480,
                                          background: background, headings: headingIDs, texts: captionIDs + bodyIDs, buttons: buttonIDs,
                                          links: linkIDs, images: images, icons: icons, repeats: repeats, align: align, mediaSide: side))
    }

    static func marketingSite() -> Self {
        var page = Self()
        page.kit.colors = [.init(hex: "#FFFFFF", role: .background, share: 0.8), .init(hex: "#4F46E5", role: .accent, share: 0.12)]
        page.section(hint: .navigation, headings: ["云栈工作区"], buttons: [("登录", "https://example.com/login")],
                     links: [("功能", "#features"), ("作品", "#gallery"), ("帮助", "#faq")])
        let dashboard = page.image(alt: "云栈任务看板")
        page.section(headings: ["让团队从计划走到交付"], h1: true, bodies: ["在一个工作区讨论、评审和归档。"], caption: "为跨职能团队而建",
                     buttons: [("免费试用", "#trial"), ("观看演示", "#demo")], images: [dashboard], side: "end")
        let partners = [page.icon("岸线设计"), page.icon("长桥工作室"), page.icon("原野科技")]
        page.section(headings: ["与这些团队一起成长"], icons: partners, repeats: [3], align: "center")
        let features = [page.image(alt: "计划列表"), page.image(alt: "评审看板"), page.image(alt: "交付档案")]
        page.section(headings: ["把事情放回同一个地方", "计划", "评审", "交付"],
                     bodies: ["分配任务和截止日期。", "对着同一份原稿讨论。", "保存版本、证据与成果。"],
                     links: [("了解计划", "#plan"), ("了解评审", "#review"), ("了解交付", "#delivery")], images: features, repeats: [3])
        page.section(headings: ["团队日常的变化", "98% 满意度", "1,200 家团队", "24 小时响应"], repeats: [3], align: "center", background: "#D9DEDF")
        page.section(headings: ["三步开始", "01. 新建工作区", "02. 邀请团队", "03. 分享成果"],
                     bodies: ["选择一个项目模板。", "导入同事和任务。", "发送可访问的交付链接。"], repeats: [3])
        let examples = [page.image(alt: "设计系统"), page.image(alt: "品牌活动"), page.image(alt: "上新发布")]
        page.section(headings: ["团队作品一览"], images: examples, repeats: [3], align: "center")
        page.section(headings: ["关于云栈", "需要安装客户端吗？", "交付成果可以下载吗？"],
                     bodies: ["可直接在浏览器里使用。", "支持导出项目文件。"])
        page.section(headings: ["给团队一个共同的工作区"], bodies: ["现在开始，邀请你的同事。"],
                     buttons: [("创建工作区", "https://example.com/start")], align: "center", background: "#4F46E5")
        page.section(hint: .footer, bodies: ["云栈工作区 · 保留所有权利"], links: [("条款", "#terms"), ("联系我们", "mailto:team@example.com")])
        return page
    }

    static func evidence(_ result: WebsiteInference) -> String {
        var lines = ["# WC13 · 示例推断", "", "输入为手写的十段营销官网示例，不是线上采集数据。以下由 `testCompleteSiteEvidence` 对实际推断结果生成。", ""]
        for (index, block) in result.blocks.enumerated() {
            let layout = block.layout
            lines += ["## \(index + 1). \(block.name) · `\(block.preset)`", "",
                      "对齐：\(layout.align.title)；列数：\(layout.columns)；排列：\(layout.arrangement.title)；背景：\(layout.surface.title)。", ""]
            if layout.arrangement == .split { lines += ["媒体：\(layout.mediaSide.title)。", ""] }
            for element in block.elements {
                let key = "\(block.id)/\(element.id)"
                let details = [element.text, element.href, element.alt, result.pendingImages[key].map { "待导入 `\($0)`" } ?? ""].filter { !$0.isEmpty }
                lines.append("- \(element.kind.title)\(element.display.map { "（\($0.title)）" } ?? "")\(details.isEmpty ? "" : "：" + details.joined(separator: " · "))")
                for item in element.items {
                    let fields = [item.title, item.text, item.meta.isEmpty ? "" : "附注：\(item.meta)", item.href, item.alt,
                                  result.pendingImages["\(key)/\(item.id)"].map { "待导入 `\($0)`" } ?? ""].filter { !$0.isEmpty }
                    lines.append("  - " + fields.joined(separator: " · "))
                }
            }
            lines.append("")
        }
        lines += ["## 推断说明", ""] + result.notes.map { "- \($0)" } + [""]
        return lines.joined(separator: "\n")
    }
}
