import Foundation

// WC11 · 网站来源契约（docs/22 §7，存储见 docs/04 §16）。本文件由集成负责人维护。
//
// 「来源」是网站画布自己采集的网页：与侧栏「网页抓取」在产品上互相独立（不进抓取列表、不共用记录），
// 只在底层复用 LabsWebCapture 的抓取引擎。一次采集得到四类素材（文案、图标、图片、配色）和分段结构；
// 分段结构用来推断白模初稿。

public enum WebsiteSourceLimits {
    public static let texts = 400
    public static let icons = 120
    public static let images = 120
    public static let colors = 12
    public static let sections = 32
    /// 单个文案条目的最大字数（超出截断，结尾加「…」）。
    public static let textLength = 600
    /// 图片小于这个边长（两边都小于）视为图标候选。
    public static let iconMaxSide = 96
}

/// 一次采集的记录（写在来源目录 `source.json` 的 `record` 字段）。
public struct WebsiteSourceRecord: Codable, Equatable, Identifiable, Sendable {
    public enum Status: String, Codable, Sendable { case complete, partial }

    public var id: String                 // src_<8 位小写十六进制>
    public var url: String                // 用户输入并规范化后的网址
    public var finalURL: String           // 跳转后的网址
    public var title: String
    public var capturedAt: Date
    public var status: Status
    public var counts: Counts
    /// 给用户看的提醒，如「有 3 张图片下载失败」「页面只抓到登录页」。
    public var warnings: [String]

    public struct Counts: Codable, Equatable, Sendable {
        public var texts: Int, icons: Int, images: Int, colors: Int, sections: Int
        public init(texts: Int = 0, icons: Int = 0, images: Int = 0, colors: Int = 0, sections: Int = 0) {
            self.texts = texts; self.icons = icons; self.images = images; self.colors = colors; self.sections = sections
        }
    }

    public init(id: String, url: String, finalURL: String, title: String, capturedAt: Date,
                status: Status, counts: Counts, warnings: [String] = []) {
        self.id = id; self.url = url; self.finalURL = finalURL; self.title = title; self.capturedAt = capturedAt
        self.status = status; self.counts = counts; self.warnings = warnings
    }

    /// 显示用的域名。
    public var host: String { URL(string: finalURL.isEmpty ? url : finalURL)?.host ?? url }
}

/// 采集到的一段文案。
public struct SourceText: Codable, Equatable, Identifiable, Sendable {
    public enum Role: String, Codable, CaseIterable, Sendable {
        case heading, body, button, link, navigation, caption
        public var title: String {
            switch self {
            case .heading: "标题"
            case .body: "正文"
            case .button: "按钮"
            case .link: "链接"
            case .navigation: "导航"
            case .caption: "说明"
            }
        }
    }
    public var id: String                 // txt_<序号>
    public var role: Role
    /// 标题层级 1…6，只对 heading 有意义。
    public var level: Int?
    public var text: String
    /// 链接或按钮的目标（只保留 http/https/mailto/tel 与 `#` 锚点）。
    public var href: String
    public init(id: String, role: Role, level: Int? = nil, text: String, href: String = "") {
        self.id = id; self.role = role; self.level = level; self.text = text; self.href = href
    }
}

/// 一个图标：SVG 原文或小尺寸位图，文件在来源目录 `icons/` 下。
public struct SourceIcon: Codable, Equatable, Identifiable, Sendable {
    public var id: String                 // ico_<序号>
    public var file: String               // 相对来源目录，如 icons/<sha256 前 16 位>.svg
    public var mime: String               // image/svg+xml、image/png 等
    public var width: Double
    public var height: Double
    /// 名称提示：aria-label、alt 或图层名，可能为空。
    public var label: String
    public init(id: String, file: String, mime: String, width: Double, height: Double, label: String = "") {
        self.id = id; self.file = file; self.mime = mime; self.width = width; self.height = height; self.label = label
    }
}

/// 一张静态图片，文件在来源目录 `images/` 下。
public struct SourceImage: Codable, Equatable, Identifiable, Sendable {
    public var id: String                 // img_<序号>
    public var file: String               // 相对来源目录，如 images/<sha256 前 16 位>.jpg
    public var mime: String               // 只收 image/png、image/jpeg、image/webp、image/gif
    public var width: Double              // 页面上的显示尺寸（1440 宽度下）
    public var height: Double
    public var alt: String
    public var bytes: Int
    public init(id: String, file: String, mime: String, width: Double, height: Double, alt: String = "", bytes: Int) {
        self.id = id; self.file = file; self.mime = mime; self.width = width; self.height = height; self.alt = alt; self.bytes = bytes
    }
}

/// 页面配色里的一种颜色。
public struct SourceColor: Codable, Equatable, Identifiable, Sendable {
    public enum Role: String, Codable, CaseIterable, Sendable {
        case background, surface, text, accent, border
        public var title: String {
            switch self {
            case .background: "背景"
            case .surface: "卡片"
            case .text: "文字"
            case .accent: "强调"
            case .border: "边线"
            }
        }
    }
    public var hex: String                // #RRGGBB，大写
    public var role: Role
    /// 占比 0…1：背景按面积、文字按字数估算，同一来源内各色占比之和不必为 1。
    public var share: Double
    public var id: String { hex + "-" + role.rawValue }
    public init(hex: String, role: Role, share: Double) { self.hex = hex; self.role = role; self.share = share }
}

/// 页面的一段（顶层视觉分段），供白模推断使用。所有 id 引用同一来源的素材。
public struct SourceSection: Codable, Equatable, Sendable {
    /// 按标签与位置给出的提示；推断器可以不采纳。
    public enum Hint: String, Codable, CaseIterable, Sendable {
        case navigation, hero, footer, content
    }
    public var index: Int
    public var tag: String                // header、nav、section、footer、div 等（小写）
    public var hint: Hint
    public var top: Double                // 1440 宽度下距页面顶部的像素
    public var height: Double
    /// 本段背景色（无背景时为 nil）。
    public var background: String?
    /// 本段内的素材，按页面阅读顺序。
    public var headings: [String]         // SourceText.id（role == heading）
    public var texts: [String]            // SourceText.id（body / caption）
    public var buttons: [String]          // SourceText.id（button）
    public var links: [String]            // SourceText.id（link / navigation）
    public var images: [String]           // SourceImage.id
    public var icons: [String]            // SourceIcon.id
    /// 检测到的重复卡片组：每组为一行内结构相同的兄弟节点数（如 3 张并排卡片记为 3）。
    public var repeats: [Int]
    /// 文字主要在左半（leading）、居中（center）还是靠右（trailing）。
    public var align: String              // "leading" / "center" / "trailing"
    /// 图片相对文字的位置：图在左 "start"、图在右 "end"、无并排图片 ""。
    public var mediaSide: String

    public init(index: Int, tag: String, hint: Hint, top: Double, height: Double, background: String? = nil,
                headings: [String] = [], texts: [String] = [], buttons: [String] = [], links: [String] = [],
                images: [String] = [], icons: [String] = [], repeats: [Int] = [], align: String = "leading", mediaSide: String = "") {
        self.index = index; self.tag = tag; self.hint = hint; self.top = top; self.height = height; self.background = background
        self.headings = headings; self.texts = texts; self.buttons = buttons; self.links = links
        self.images = images; self.icons = icons; self.repeats = repeats; self.align = align; self.mediaSide = mediaSide
    }
}

/// 一次采集的全部素材与结构（来源目录 `source.json` 的 `kit` 字段）。
public struct WebsiteSourceKit: Codable, Equatable, Sendable {
    public var schemaVersion: Int = 1
    public var texts: [SourceText]
    public var icons: [SourceIcon]
    public var images: [SourceImage]
    public var colors: [SourceColor]
    public var sections: [SourceSection]

    public init(texts: [SourceText] = [], icons: [SourceIcon] = [], images: [SourceImage] = [],
                colors: [SourceColor] = [], sections: [SourceSection] = []) {
        self.texts = texts; self.icons = icons; self.images = images; self.colors = colors; self.sections = sections
    }

    public func text(_ id: String) -> SourceText? { texts.first { $0.id == id } }
    public func image(_ id: String) -> SourceImage? { images.first { $0.id == id } }
    public func icon(_ id: String) -> SourceIcon? { icons.first { $0.id == id } }
}

/// 提取结果：素材清单加要写进来源目录的文件（相对路径 → 字节）。
public struct WebsiteSourceExtraction: Equatable, Sendable {
    public var title: String
    public var kit: WebsiteSourceKit
    public var files: [String: Data]
    public var warnings: [String]
    public init(title: String, kit: WebsiteSourceKit, files: [String: Data], warnings: [String] = []) {
        self.title = title; self.kit = kit; self.files = files; self.warnings = warnings
    }
}

/// WC12：从抓取引擎的 `figma-import.json`（`labs-figma-capture/1`，取 `views.pc`）提取素材与分段。纯函数、不联网。
public protocol WebsiteSourceExtracting: Sendable {
    func extract(figmaImport: Data) throws -> WebsiteSourceExtraction
}

/// WC13：按分段结构推断白模初稿，并把文案、链接填进元素（图片只填 `asset`，由调用方换成项目素材引用）。
/// 返回的区块满足 `WebsiteLimits` 与 `WebsiteValidation` 的结构要求；一段也推断不出时返回基础白模。
public protocol WebsiteWireframeInferring: Sendable {
    func infer(_ kit: WebsiteSourceKit, ids: inout WebsiteIDGenerator) -> WebsiteInference
}

public struct WebsiteInference: Equatable, Sendable {
    public var blocks: [WebsiteBlock]
    /// 元素图片位置 → 来源图片 id（`SourceImage.id` 或 `SourceIcon.id`）。调用方把这些图存入项目素材后，
    /// 用 `asset:<项目ID>/<素材ID>` 填回。键为 `<区块id>/<元素id>` 或 `<区块id>/<元素id>/<条目id>`。
    public var pendingImages: [String: String]
    /// 给用户看的说明，如「第 4 段识别为图片墙」「2 段未识别，按图文区块处理」。
    public var notes: [String]
    public init(blocks: [WebsiteBlock], pendingImages: [String: String] = [:], notes: [String] = []) {
        self.blocks = blocks; self.pendingImages = pendingImages; self.notes = notes
    }
}
