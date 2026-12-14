import Foundation

// WC00 · 网站画布 Core 契约（docs/22 §3）。
//
// 区块是通用的「布局 + 元素」；区块模板只决定初始布局与元素（docs/22 W0）。
// 本 target 只用 Foundation，不依赖 AppKit、SwiftUI、WebKit 与网络。
//
// 本文件由集成负责人维护。WC01–WC07 不得修改本文件；需要改契约时停下并在验收记录里说明。

// MARK: - 上限

public enum WebsiteLimits {
    public static let blocks = 32
    public static let elementsPerBlock = 24
    public static let itemsPerElement = 12
    public static let linksPerElement = 8
    public static let columns = 1...6
    public static let headingLength = 120
    public static let textLength = 2000
    public static let labelLength = 24          // 按钮文字、链接组里每条链接的文字
    public static let itemFieldLength = 400     // 条目的 title / text / meta / alt
    public static let altLength = 400
    public static let blockNameLength = 60
    public static let hrefLength = 2048
    public static let undoSteps = 40
    public static let assetGroupNameLength = 20
    public static let assetGroups = 24
}

// MARK: - 草稿

public struct WebsiteDraft: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 2
    /// 默认素材分组（docs/22 §0 抽屉「素材」）。
    public static let defaultAssetGroups = ["主视觉", "图标与标识", "人物", "产品", "其它"]

    public var appearance: WebsiteAppearance?
    public var schemaVersion: Int
    /// 站点风格 id（`SiteStyles`）。为空时跟随项目风格；项目风格不在 53 套里时用 `editorial`。
    public var style: String?
    public var blocks: [WebsiteBlock]
    /// 素材分组的显示顺序；素材归属用 `AssetRecord.tags` 中的 `网站分组:<名>`（docs/22 W4）。
    public var assetGroups: [String]
    public var updatedAt: Date

    public init(schemaVersion: Int = WebsiteDraft.currentSchemaVersion, style: String? = nil, blocks: [WebsiteBlock] = [],
                assetGroups: [String] = WebsiteDraft.defaultAssetGroups, updatedAt: Date = Date()) {
        self.schemaVersion = schemaVersion; self.style = style; self.blocks = blocks
        self.assetGroups = assetGroups; self.updatedAt = updatedAt
    }

    /// 两份草稿的「设计内容」是否相同：比较区块、显式风格与设计参数。版本匹配另核对解析后的项目风格。
    public func sameDesign(as other: WebsiteDraft) -> Bool { blocks == other.blocks && style == other.style && appearance == other.appearance }
}

public struct WebsiteBlock: Codable, Equatable, Identifiable, Sendable {
    public var id: String            // "blk_" + 8 位小写十六进制
    public var preset: String        // 来源模板 id（`BlockPresets`）；只作说明与默认值依据，不限制编辑
    public var name: String          // 大纲里显示的名称
    public var layout: BlockLayout
    public var elements: [BlockElement]

    public init(id: String, preset: String, name: String, layout: BlockLayout, elements: [BlockElement]) {
        self.id = id; self.preset = preset; self.name = name; self.layout = layout; self.elements = elements
    }
}

public struct BlockLayout: Codable, Equatable, Hashable, Sendable {
    public enum Arrangement: String, Codable, CaseIterable, Sendable {
        case stack, split, bar
        public var title: String { switch self { case .stack: "上下"; case .split: "左右"; case .bar: "横条" } }
    }
    public enum Align: String, Codable, CaseIterable, Sendable {
        case leading, center, trailing
        public var title: String { switch self { case .leading: "左对齐"; case .center: "居中"; case .trailing: "右对齐" } }
    }
    public enum MediaSide: String, Codable, CaseIterable, Sendable {
        case start, end
        public var title: String { self == .start ? "图片在前" : "图片在后" }
    }
    public enum Width: String, Codable, CaseIterable, Sendable {
        case narrow, regular, wide, full
        public var title: String { switch self { case .narrow: "窄"; case .regular: "标准"; case .wide: "宽"; case .full: "通栏" } }
    }
    public enum Spacing: String, Codable, CaseIterable, Sendable {
        case compact, regular, spacious
        public var title: String { switch self { case .compact: "紧凑"; case .regular: "标准"; case .spacious: "宽松" } }
    }
    public enum Surface: String, Codable, CaseIterable, Sendable {
        case plain, muted, inverse, accent
        public var title: String { switch self { case .plain: "无"; case .muted: "浅底"; case .inverse: "深底"; case .accent: "强调色" } }
    }

    public var crop: WebsiteCrop?
    public var arrangement: Arrangement
    public var align: Align
    public var mediaSide: MediaSide   // 只在 split 时生效
    public var columns: Int           // 条目组的列数（cards / metrics / steps / logos / gallery），1…6
    public var width: Width
    public var spacing: Spacing
    public var surface: Surface

    public init(arrangement: Arrangement = .stack, align: Align = .leading, mediaSide: MediaSide = .end, columns: Int = 3,
                width: Width = .regular, spacing: Spacing = .regular, surface: Surface = .plain) {
        self.arrangement = arrangement; self.align = align; self.mediaSide = mediaSide; self.columns = columns
        self.width = width; self.spacing = spacing; self.surface = surface
    }
}

public enum ElementKind: String, Codable, CaseIterable, Sendable {
    case eyebrow, heading, text, button, image, items, links, divider
    public var title: String {
        switch self {
        case .eyebrow: "眉题"
        case .heading: "标题"
        case .text: "正文"
        case .button: "按钮"
        case .image: "图片"
        case .items: "条目组"
        case .links: "链接组"
        case .divider: "分隔线"
        }
    }
    /// 可选的 `variant`；第一个为默认值。没有变体的种类为空数组。
    public var variants: [String] {
        switch self {
        case .heading: ["h2", "h1", "h3"]
        case .button: ["primary", "secondary", "link"]
        case .text: ["body", "lead", "quote", "small"]
        default: []
        }
    }
    public static func variantTitle(_ variant: String) -> String {
        [
            "h1": "一级标题", "h2": "二级标题", "h3": "三级标题",
            "primary": "主要按钮", "secondary": "次要按钮", "link": "文字链接",
            "body": "正文", "lead": "导语", "quote": "引言", "small": "小字",
        ][variant] ?? variant
    }
}

public enum ItemsDisplay: String, Codable, CaseIterable, Sendable {
    case cards, list, metrics, steps, logos, faq, gallery
    public var title: String {
        switch self {
        case .cards: "卡片"
        case .list: "列表"
        case .metrics: "数据"
        case .steps: "步骤"
        case .logos: "标识"
        case .faq: "问答"
        case .gallery: "图片墙"
        }
    }
}

public struct BlockElement: Codable, Equatable, Identifiable, Sendable {
    public var id: String            // "el_" + 8 位小写十六进制
    public var kind: ElementKind
    public var variant: String       // 见 ElementKind.variants；无变体时为空
    public var text: String          // 眉题 / 标题 / 正文 / 按钮文字
    public var href: String          // 按钮链接
    public var asset: String?        // 图片：asset:<项目ID>/<素材ID>
    public var alt: String
    public var display: ItemsDisplay? // 只用于 items
    public var items: [ElementItem]  // items 与 links 使用；links 只用 title 与 href

    public init(id: String, kind: ElementKind, variant: String = "", text: String = "", href: String = "", asset: String? = nil,
                alt: String = "", display: ItemsDisplay? = nil, items: [ElementItem] = []) {
        self.id = id; self.kind = kind; self.variant = variant; self.text = text; self.href = href
        self.asset = asset; self.alt = alt; self.display = display; self.items = items
    }
}

public struct ElementItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String            // "itm_" + 8 位小写十六进制
    public var title: String
    public var text: String
    public var meta: String          // 数据的数字、步骤的时间、问答之外的附注
    public var href: String
    public var asset: String?
    public var alt: String

    public init(id: String, title: String = "", text: String = "", meta: String = "", href: String = "",
                asset: String? = nil, alt: String = "") {
        self.id = id; self.title = title; self.text = text; self.meta = meta; self.href = href; self.asset = asset; self.alt = alt
    }
}

// MARK: - 区块模板（WC01 实现 BlockPresets）

public struct BlockPreset: Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var category: String       // 「导航与页脚」「首屏」「内容」「数据与流程」「信任」「转化」
    public var summary: String        // 一句话说明，抽屉卡片上显示
    public var symbol: String         // SF Symbol 名
    public init(id: String, name: String, category: String, summary: String, symbol: String) {
        self.id = id; self.name = name; self.category = category; self.summary = summary; self.symbol = symbol
    }
}

public protocol BlockPresetCatalog {
    /// 15 个模板，顺序即抽屉中的顺序（docs/22 §3.2）。
    static var all: [BlockPreset] { get }
    /// 分类顺序。
    static var categories: [String] { get }
    static func preset(_ id: String) -> BlockPreset?
    /// 用模板生成一个新区块：文案为空，ID 由生成器提供。
    static func makeBlock(_ presetID: String, ids: inout WebsiteIDGenerator) -> WebsiteBlock?
    /// 用某种元素生成一个默认元素（默认 variant、条目组的默认条目数与展示方式）。
    static func makeElement(_ kind: ElementKind, ids: inout WebsiteIDGenerator) -> BlockElement
    /// 「使用基础白模」：nav、hero-split、metrics、steps、faq、cta、footer。
    static func basicWireframe(ids: inout WebsiteIDGenerator) -> [WebsiteBlock]
}

// MARK: - ID

/// 生成 `<前缀>_<8 位小写十六进制>`。默认随机；测试可注入确定序列。
public struct WebsiteIDGenerator: Sendable {
    private var next: @Sendable (String) -> String
    public init(_ next: @escaping @Sendable (String) -> String) { self.next = next }
    public static var random: WebsiteIDGenerator {
        WebsiteIDGenerator { prefix in prefix + "_" + String(format: "%08x", UInt32.random(in: .min ... .max)) }
    }
    /// 确定序列：blk_00000001、el_00000002……（全局递增，跨前缀共用计数）。
    public static func sequential(start: Int = 1) -> WebsiteIDGenerator {
        let counter = LockedCounter(start)
        return WebsiteIDGenerator { prefix in prefix + "_" + String(format: "%08x", counter.take()) }
    }
    public mutating func make(_ prefix: String) -> String { next(prefix) }
}

private final class LockedCounter: @unchecked Sendable {
    private var value: Int
    private let lock = NSLock()
    init(_ value: Int) { self.value = value }
    func take() -> Int { lock.lock(); defer { value += 1; lock.unlock() }; return value }
}

// MARK: - 编辑命令（WC01 实现 WebsiteEditor）

public enum WebsiteEdit: Equatable, Sendable {
    // 区块
    case insertBlock(preset: String, at: Int)
    case duplicateBlock(String)
    case removeBlock(String)
    case moveBlock(String, to: Int)
    case renameBlock(String, name: String)
    case setLayout(String, BlockLayout)
    // 元素
    case addElement(block: String, kind: ElementKind, at: Int?)          // nil = 末尾
    case removeElement(block: String, element: String)
    case moveElement(block: String, element: String, to: Int)
    case updateElement(block: String, BlockElement)                      // 以 element.id 定位，整体替换（种类不可变）
    // 条目
    case addItem(block: String, element: String, at: Int?)
    case removeItem(block: String, element: String, item: String)
    case moveItem(block: String, element: String, item: String, to: Int)
    case updateItem(block: String, element: String, ElementItem)
    // 页面
    case setStyle(String?)
    case setAssetGroups([String])
    case replaceBlocks([WebsiteBlock])                                   // 使用基础白模、恢复版本
}

/// 编辑后建议的选中项。
public struct WebsiteSelection: Equatable, Hashable, Sendable {
    public var block: String?
    public var element: String?
    public var item: String?
    public init(block: String? = nil, element: String? = nil, item: String? = nil) {
        self.block = block; self.element = element; self.item = item
    }
}

public struct WebsiteEditError: Error, LocalizedError, Equatable, Sendable {
    public enum Code: String, Sendable {
        case blockLimit, elementLimit, itemLimit, notFound, invalidIndex, invalidValue, unknownPreset, kindChanged
    }
    public var code: Code
    public var message: String
    public init(_ code: Code, _ message: String) { self.code = code; self.message = message }
    public var errorDescription: String? { message }
}

public protocol WebsiteEditing {
    /// 纯函数：成功时修改草稿并返回建议选中项；失败时抛 `WebsiteEditError`，草稿不变。
    /// 不修改 `updatedAt`（由保存方设置）。
    static func apply(_ edit: WebsiteEdit, to draft: inout WebsiteDraft, ids: inout WebsiteIDGenerator) throws -> WebsiteSelection
}

// MARK: - 校验（WC01 实现 WebsiteValidation）

public struct WebsiteIssue: Equatable, Hashable, Identifiable, Sendable {
    public enum Severity: String, Sendable { case error, warning }
    public var block: String
    public var element: String?
    public var item: String?
    public var field: String?        // "text" / "href" / "asset" / "alt" / "title" / "meta" ……
    public var severity: Severity
    public var message: String       // 中文，可直接显示
    public init(block: String, element: String? = nil, item: String? = nil, field: String? = nil,
                severity: Severity, message: String) {
        self.block = block; self.element = element; self.item = item; self.field = field
        self.severity = severity; self.message = message
    }
    public var id: String { [block, element ?? "", item ?? "", field ?? "", message].joined(separator: "|") }
}

public protocol WebsiteValidating {
    /// `availableAssets`：当前项目可用的图片引用（`asset:<项目ID>/<素材ID>`）。
    static func issues(_ draft: WebsiteDraft, availableAssets: Set<String>) -> [WebsiteIssue]
    /// 链接是否合法：`http(s):`、`mailto:`、`tel:` 或 `#锚点`，长度不超过上限。
    static func isValidHref(_ href: String) -> Bool
}

public extension Array where Element == WebsiteIssue {
    var blocking: [WebsiteIssue] { filter { $0.severity == .error } }
}

// MARK: - 素材分组标签（docs/22 W4）

public enum WebsiteAssetGroupTag {
    public static let prefix = "网站分组:"
    public static func tag(_ group: String) -> String { prefix + group }
    public static func group(of tag: String) -> String? {
        tag.hasPrefix(prefix) ? String(tag.dropFirst(prefix.count)) : nil
    }
}

// MARK: - 拖放载荷（docs/22 §3.7）

public enum WebsiteDragPayload: Equatable, Sendable {
    case asset(String)       // asset:<项目ID>/<素材ID>
    case preset(String)      // 模板 id
    /// 网站来源里的一条素材（WC11，docs/22 §7）：labs-website-source:<来源id>/<text|icon|image|color>/<条目id 或 #RRGGBB>
    case source(sourceID: String, kind: SourceItemKind, item: String)

    public enum SourceItemKind: String, Codable, CaseIterable, Sendable { case text, icon, image, color }

    public static let presetPrefix = "labs-website-preset:"
    public static let sourcePrefix = "labs-website-source:"

    public var string: String {
        switch self {
        case .asset(let reference): reference
        case .preset(let id): Self.presetPrefix + id
        case let .source(sourceID, kind, item): Self.sourcePrefix + sourceID + "/" + kind.rawValue + "/" + item
        }
    }

    public init?(_ string: String) {
        if string.hasPrefix(Self.sourcePrefix) {
            let parts = string.dropFirst(Self.sourcePrefix.count).split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 3, !parts[0].isEmpty, !parts[2].isEmpty,
                  let kind = SourceItemKind(rawValue: String(parts[1])) else { return nil }
            self = .source(sourceID: String(parts[0]), kind: kind, item: String(parts[2]))
        } else if string.hasPrefix(Self.presetPrefix) {
            let id = String(string.dropFirst(Self.presetPrefix.count))
            guard !id.isEmpty else { return nil }
            self = .preset(id)
        } else if string.hasPrefix("asset:"), string.split(separator: "/").count == 2 {
            self = .asset(string)
        } else {
            return nil
        }
    }
}

// MARK: - 版本、检查与导出记录（存储见 docs/04 §15）

public struct WebsiteCheck: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case content, sections, runtime, overflow, resources, placeholder
        public var title: String {
            switch self {
            case .content: "内容完整"
            case .sections: "所有区块已渲染"
            case .runtime: "无运行错误"
            case .overflow: "无横向溢出"
            case .resources: "图片与资源可加载"
            case .placeholder: "无占位残留"
            }
        }
    }
    public var kind: Kind
    public var width: Int            // 1440 或 375
    public var passed: Bool
    public var detail: String        // 失败原因或计数，中文
    public var id: String { "\(kind.rawValue)-\(width)" }
    public init(kind: Kind, width: Int, passed: Bool, detail: String) {
        self.kind = kind; self.width = width; self.passed = passed; self.detail = detail
    }
}

public enum WebsiteWidths {
    public static let desktop = 1440
    public static let mobile = 375
    public static let all = [desktop, mobile]
}

public struct WebsiteVersionRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: String            // "v<N>-<runID>"
    public var version: Int
    public var runID: String         // 8 位小写十六进制
    public var createdAt: Date
    public var style: String
    public var blockCount: Int
    public var widths: [Int]         // 成功渲染的宽度
    public var checks: [WebsiteCheck]
    public var folder: String        // 相对项目根目录：产出/网站/v<N>-<runID>
    public var snapshot: WebsiteDraft?  // manifest.json 中不写

    public init(id: String, version: Int, runID: String, createdAt: Date, style: String, blockCount: Int,
                widths: [Int], checks: [WebsiteCheck], folder: String, snapshot: WebsiteDraft?) {
        self.id = id; self.version = version; self.runID = runID; self.createdAt = createdAt; self.style = style
        self.blockCount = blockCount; self.widths = widths; self.checks = checks; self.folder = folder; self.snapshot = snapshot
    }

    /// 导出门禁：两个宽度都渲染成功，且每个宽度的 6 项检查齐全并全部通过（2026-12-11 修订，WC07 提出）。
    public var exportable: Bool {
        guard Set(widths) == Set(WebsiteWidths.all), checks.allSatisfy(\.passed) else { return false }
        let present = Set(checks.map(\.id))
        let required = WebsiteWidths.all.flatMap { width in WebsiteCheck.Kind.allCases.map { "\($0.rawValue)-\(width)" } }
        return required.allSatisfy(present.contains)
    }
    /// 不满足导出门禁的原因（中文，可直接显示）；满足时为空。
    public var exportBlockers: [String] {
        var reasons: [String] = []
        for width in WebsiteWidths.all where !widths.contains(width) { reasons.append("缺少 \(width) 宽度的渲染") }
        let unsupported = Set(widths).subtracting(WebsiteWidths.all).sorted()
        if !unsupported.isEmpty { reasons.append("包含不支持的宽度：" + unsupported.map(String.init).joined(separator: "、")) }
        let present = Set(checks.map(\.id))
        let missing = WebsiteWidths.all.flatMap { width in
            WebsiteCheck.Kind.allCases.filter { !present.contains("\($0.rawValue)-\(width)") }.map { "\(width) · \($0.title)" }
        }
        if !missing.isEmpty { reasons.append("缺少检查：" + missing.joined(separator: "、")) }
        let failed = checks.filter { !$0.passed }.count
        if failed > 0 { reasons.append("有 \(failed) 项检查未通过") }
        return reasons
    }
    public static func screenshotName(width: Int) -> String { "preview-\(width).png" }
}

public struct WebsiteExportRecord: Codable, Equatable, Identifiable, Sendable {
    public enum Status: String, Codable, Sendable { case ok, blocked }
    public var id: String
    public var version: Int
    public var at: Date
    public var file: String          // 相对项目根目录；blocked 时为空
    public var status: Status
    public var error: String?
    public init(id: String, version: Int, at: Date, file: String, status: Status, error: String?) {
        self.id = id; self.version = version; self.at = at; self.file = file; self.status = status; self.error = error
    }
}

// MARK: - JSON 编解码约定

public enum WebsiteJSON {
    /// 日期 ISO 8601，键排序，便于比较与版本管理。
    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
