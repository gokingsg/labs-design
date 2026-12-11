import Foundation

// WC18 · 网站 AI 助手契约（docs/22 §8）。本文件由集成负责人维护。
//
// 网站画布用本机 pi 作 AI 助手，做三件事：
// 1. 生成白模与内容：根据一句简述（可选一个采集的网页作参考）生成整页区块并填好文案；
// 2. 填写内容：保留当前区块结构，只填写 / 改写文字字段；
// 3. 从网页提取内容：以上两件事都可以指定一个「来源」（网站画布采集的网页），让 AI 从来源的文案里提取、改写。
//
// 这里只放纯数据与纯函数接口（Foundation only）：怎样把请求写成提示词、怎样把 AI 的回答解析并校验成区块。
// 启动 pi 进程在 LabsDesign 里（`WebsiteAgentRunning`），不在这里。
//
// 约束（写进系统提示词，并由解析器兜底）：
// - 不得捏造组织名、评价、数字、联系方式、价格；没有来源依据的链接一律留空；
// - 图片只能引用来源里已有的图片 / 图标 id，不能编造；没有来源时图片元素留空待补；
// - 语言跟随简述 / 来源（默认简体中文）；
// - 解析失败或字段越界时整次失败并给出中文原因，不做部分采用。

public enum WebsiteAgentLimits {
    public static let brief = 2_000          // 简述字数上限
    public static let instructions = 2_000   // 补充要求字数上限
    public static let model = 180            // 模型名长度上限；只允许 [A-Za-z0-9_.:/-]
    /// 用户消息（JSON）最大字符数；超出时由提示词构造器裁剪来源文案（先裁正文，后裁导航），并在 notes 里说明。
    public static let promptCharacters = 60_000
}

/// AI 要做的事。
public enum WebsiteAgentTask: Equatable, Sendable {
    /// 生成整页白模与内容，结果替换当前全部区块。
    case generate(brief: String)
    /// 保留结构，填写文字字段。`blocks` 为空表示全部区块；否则只改这些区块，其余原样保留。
    case fill(blocks: [String])

    public var title: String {
        switch self {
        case .generate: "生成白模与内容"
        case .fill: "填写内容"
        }
    }
}

public struct WebsiteAgentRequest: Equatable, Sendable {
    public var task: WebsiteAgentTask
    public var projectName: String
    /// 补充要求（语气、受众、重点等），可空。
    public var instructions: String
    public var style: SiteStyle?
    /// 当前草稿：generate 时用来参考已有区块（可为空），fill 时就是要填的结构。
    public var draft: WebsiteDraft
    /// 可选的参考来源：AI 从它的文案里提取内容，图片只能引用它的 id。
    public var source: WebsiteAgentSource?

    public init(task: WebsiteAgentTask, projectName: String, instructions: String = "", style: SiteStyle? = nil,
                draft: WebsiteDraft, source: WebsiteAgentSource? = nil) {
        self.task = task; self.projectName = projectName; self.instructions = instructions
        self.style = style; self.draft = draft; self.source = source
    }
}

public struct WebsiteAgentSource: Equatable, Sendable {
    public var id: String          // WebsiteSourceRecord.id
    public var title: String
    public var url: String
    public var kit: WebsiteSourceKit
    public init(id: String, title: String, url: String, kit: WebsiteSourceKit) {
        self.id = id; self.title = title; self.url = url; self.kit = kit
    }
}

/// 交给 pi 的两段文字：系统提示词与用户消息（用户消息是一个 JSON 文本）。
public struct WebsiteAgentPrompt: Equatable, Sendable {
    public var system: String
    public var user: String
    /// 构造时的说明（如「来源文案过多，已只保留前 180 条」），解析结果会带上。
    public var notes: [String]
    public init(system: String, user: String, notes: [String] = []) {
        self.system = system; self.user = user; self.notes = notes
    }
}

/// AI 返回的一处文字改动，用于采用前的预览。
public struct WebsiteAgentChange: Equatable, Hashable, Sendable {
    public var block: String
    public var element: String?
    public var item: String?
    public var field: String       // "text" / "href" / "title" / "meta" / "alt" / "name"
    public var before: String
    public var after: String
    public init(block: String, element: String? = nil, item: String? = nil, field: String, before: String, after: String) {
        self.block = block; self.element = element; self.item = item; self.field = field
        self.before = before; self.after = after
    }
}

public struct WebsiteAgentResult: Equatable, Sendable {
    public var task: WebsiteAgentTask
    /// 采用后的完整区块列表：generate 为新生成的区块；fill 为原结构填好文字后的区块（未涉及的区块原样）。
    public var blocks: [WebsiteBlock]
    /// 同 `WebsiteInference.pendingImages`：`<区块id>/<元素id>[/<条目id>]` → 来源图片 / 图标 id。
    public var pendingImages: [String: String]
    /// fill 的逐项改动（generate 可为空，预览直接展示新区块列表）。
    public var changes: [WebsiteAgentChange]
    /// 给用户看的说明（裁剪、跳过的字段、模型说明等）。
    public var notes: [String]
    /// pi 报告的模型名；未知时为 "Pi"。
    public var model: String

    public init(task: WebsiteAgentTask, blocks: [WebsiteBlock], pendingImages: [String: String] = [:],
                changes: [WebsiteAgentChange] = [], notes: [String] = [], model: String = "Pi") {
        self.task = task; self.blocks = blocks; self.pendingImages = pendingImages
        self.changes = changes; self.notes = notes; self.model = model
    }
}

public struct WebsiteAgentError: Error, LocalizedError, Equatable, Sendable {
    public enum Code: String, Sendable {
        case invalidRequest    // 简述为空 / 超长、没有区块可填、模型名非法
        case notInstalled      // 找不到本机 pi
        case notSignedIn       // pi 没有可用模型或登录失效
        case timedOut
        case cancelled
        case failed            // 进程退出非 0、网络等
        case invalidResponse   // 回答不是约定的 JSON，或字段越界、引用了不存在的 id
        case empty             // 回答里没有任何可用内容
    }
    public var code: Code
    public var message: String     // 中文，可直接显示
    public var errorDescription: String? { message }
    public init(_ code: Code, _ message: String) { self.code = code; self.message = message }
}

/// 提示词构造与回答解析（WC19 实现：`WebsiteAgentPlanner`）。纯函数，可在任意线程调用。
public protocol WebsiteAgentPlanning: Sendable {
    /// 校验请求并构造提示词；请求不合法时抛 `.invalidRequest`。
    func prompt(for request: WebsiteAgentRequest) throws -> WebsiteAgentPrompt
    /// 解析 pi 最终回答的文字（可能包在 ``` 代码块里），校验后生成结果。新区块 / 元素 / 条目 id 由 `ids` 生成。
    func parse(_ text: String, model: String, prompt: WebsiteAgentPrompt, request: WebsiteAgentRequest,
               ids: inout WebsiteIDGenerator) throws -> WebsiteAgentResult
}
