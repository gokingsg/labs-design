import SwiftUI

// 网站画布界面预览（2026-12-11）：只用于评审 docs/22 的界面构型，不读写项目、不渲染、不导出。
// 下列区块、模块、检查结果与版本全部是示意数据，界面上以「界面预览 · 示意数据」标明。

enum WebsiteStage: String, CaseIterable, Hashable {
    case structure, content, design
    var title: String {
        switch self {
        case .structure: return "白模"
        case .content: return "内容"
        case .design: return "设计"
        }
    }
    var summary: String {
        switch self {
        case .structure: return "插入模块、调整顺序与变体"
        case .content: return "按模块字段填写文案与素材"
        case .design: return "1440 与 375 双宽渲染与检查"
        }
    }
}

enum WebsiteWidth: String, CaseIterable, Hashable {
    case desktop, mobile
    var title: String { self == .desktop ? "桌面 1440" : "移动 375" }
}

struct PreviewSection: Identifiable, Hashable {
    var id: String
    var kind: String
    var module: String
    var title: String
    var variant: String
    var body: String = ""
    var issues = 0
}

struct PreviewModule: Identifiable, Hashable {
    var id: String
    var name: String
    var category: String
    var variants: Int
}

enum WebsitePreviewData {
    static let projectName = "设计开放日"
    static let projectBrief = "面向设计师与产品团队的一日开放活动，展示年度作品并开放报名。"
    static let styleName = "编辑部黑白"

    static let sections: [PreviewSection] = [
        PreviewSection(id: "s1", kind: "navigation", module: "网站导航", title: "设计开放日", variant: "左侧品牌"),
        PreviewSection(id: "s2", kind: "hero", module: "首屏", title: "设计开放日 2026", variant: "图文并列",
                       body: "一天时间，看见 Labs 团队这一年的设计、工具与方法。"),
        PreviewSection(id: "s3", kind: "data-metrics", module: "关键数据", title: "这一年的数字", variant: "四列数据"),
        PreviewSection(id: "s4", kind: "process-timeline", module: "流程时间线", title: "活动议程", variant: "横向步骤", issues: 1),
        PreviewSection(id: "s5", kind: "accordion", module: "手风琴", title: "常见问题", variant: "单项展开"),
        PreviewSection(id: "s6", kind: "cta", module: "行动引导", title: "现在报名", variant: "居中按钮"),
        PreviewSection(id: "s7", kind: "footer", module: "页脚", title: "页脚", variant: "多列链接"),
    ]

    static let categories: [(id: String, name: String)] = [
        ("all", "全部"), ("entry-navigation", "入口与导航"), ("browse-discover", "浏览与发现"), ("explain-explore", "说明与探索"),
        ("evidence-comparison", "证据与对比"), ("pricing-forms", "价格与表单"), ("logos", "标志与证明"),
    ]

    static let modules: [PreviewModule] = [
        PreviewModule(id: "navigation", name: "网站导航", category: "entry-navigation", variants: 2),
        PreviewModule(id: "hero", name: "首屏", category: "entry-navigation", variants: 3),
        PreviewModule(id: "cta", name: "行动引导", category: "entry-navigation", variants: 2),
        PreviewModule(id: "promo-banner", name: "推广横幅", category: "entry-navigation", variants: 2),
        PreviewModule(id: "card-grid", name: "卡片网格", category: "browse-discover", variants: 3),
        PreviewModule(id: "carousel", name: "卡片轮播", category: "browse-discover", variants: 2),
        PreviewModule(id: "tab-switcher", name: "标签切换", category: "browse-discover", variants: 2),
        PreviewModule(id: "accordion", name: "手风琴", category: "explain-explore", variants: 2),
        PreviewModule(id: "process-timeline", name: "流程时间线", category: "explain-explore", variants: 2),
        PreviewModule(id: "data-metrics", name: "关键数据", category: "evidence-comparison", variants: 2),
        PreviewModule(id: "pricing", name: "方案定价", category: "pricing-forms", variants: 2),
        PreviewModule(id: "logo-trust-wall", name: "标志墙", category: "logos", variants: 3),
    ]

    static let checks: [(String, Bool)] = [
        ("区块文案完整", true), ("所有区块已渲染", true), ("无运行错误", true),
        ("无横向溢出", true), ("图片与页面资源可加载", true), ("无白模样式残留", true),
    ]

    static let versions: [(version: Int, at: String, sections: Int, passed: Bool, current: Bool)] = [
        (3, "今天 14:20", 7, true, true), (2, "昨天 18:05", 6, false, false), (1, "12月9日 10:12", 3, true, false),
    ]

    static let exports: [(name: String, at: String, ok: Bool, note: String)] = [
        ("设计开放日-v3.zip", "今天 14:26", true, "2.4 MB · 双宽检查 6 项通过"),
        ("设计开放日-v2.zip", "昨天 18:07", false, "导出受阻：无横向溢出"),
    ]
}
