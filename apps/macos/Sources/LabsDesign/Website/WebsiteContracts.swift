import Foundation
import LabsWebsiteCore
import LabsWebsiteRender

// WC00 · 网站画布应用层契约（docs/22 §3.5–§3.7，存储格式见 docs/04 §15）。
// 本文件由集成负责人维护。WC03–WC07 不得修改本文件；需要改契约时停下并在验收记录里说明。

/// 网站画布当前打开的项目。
struct WebsiteProject: Equatable, Sendable {
    var id: String
    var name: String
    var root: URL
    /// 项目风格（`ProjectManifest.style`），草稿风格为空时跟随它。
    var style: String?
    var writable: Bool
}

/// 用户可见的错误，文案为中文。
struct WebsiteError: Error, LocalizedError, Equatable, Sendable {
    var message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

// MARK: - 存储（WC04）

/// 一次渲染预留的版本号与临时目录。
struct WebsiteRenderSlot: Equatable, Sendable {
    var version: Int
    var runID: String              // 8 位小写十六进制
    var temporaryURL: URL          // <项目>/产出/网站/.render-<runID>/
    var finalURL: URL              // <项目>/产出/网站/v<N>-<runID>/
    var folder: String { "产出/网站/" + finalURL.lastPathComponent }
}

/// 项目列表与项目详情用的摘要。
struct WebsiteSummary: Equatable, Sendable {
    var blockCount: Int
    var latestVersion: Int?
}

protocol WebsiteStoring: Sendable {
    /// 还没有草稿时返回 nil；主文件损坏时从 `.bak` 恢复，都损坏时抛错。
    func loadDraft(_ project: WebsiteProject) throws -> WebsiteDraft?
    /// 原子写入，写前把旧文件留作 `.bak`；项目只读时抛错。
    func saveDraft(_ draft: WebsiteDraft, _ project: WebsiteProject) throws
    /// 新的在前。
    func versions(_ project: WebsiteProject) throws -> [WebsiteVersionRecord]
    /// 分配下一个版本号并建临时目录。
    func reserveRender(_ project: WebsiteProject) throws -> WebsiteRenderSlot
    /// 写 manifest.json（不含快照）、临时目录整体改名为最终目录、追加版本记录。
    func commitRender(_ slot: WebsiteRenderSlot, record: WebsiteVersionRecord, _ project: WebsiteProject) throws -> WebsiteVersionRecord
    /// 删除临时目录，不抛错。
    func discardRender(_ slot: WebsiteRenderSlot)
    /// 把版本快照写回草稿并返回。
    func restore(versionID: String, _ project: WebsiteProject) throws -> WebsiteDraft
    func exports(_ project: WebsiteProject) throws -> [WebsiteExportRecord]
    func appendExport(_ record: WebsiteExportRecord, _ project: WebsiteProject) throws
    /// 批量把 `网站分组:<from>` 改为 `网站分组:<to>`，只动这个前缀的标签。
    func renameAssetGroup(from: String, to: String, _ project: WebsiteProject) throws
    /// 去掉 `网站分组:<name>` 标签，不删素材。
    func removeAssetGroup(_ name: String, _ project: WebsiteProject) throws
    func summary(_ project: WebsiteProject) -> WebsiteSummary?
}

// MARK: - 渲染检查（WC03）

struct WebsiteRenderOutput: Equatable, Sendable {
    /// 每个宽度的 5 项页面检查（sections、runtime、overflow、resources、placeholder）；content 由流水线补上。
    var checks: [WebsiteCheck]
    /// 宽度 → 写入站点目录的截图文件名（`WebsiteVersionRecord.screenshotName`）。
    var screenshots: [Int: String]
    var pageHeights: [Int: Int]
    var warnings: [String]
}

@MainActor protocol WebsiteRendering {
    /// 在离屏 WKWebView 中依次以各宽度打开 `siteFolder/index.html`，只允许读取该目录内的文件；
    /// 截图写入 `siteFolder`。某个宽度失败时该宽度的检查判为不通过，不中断其他宽度。
    func render(siteFolder: URL, widths: [Int]) async throws -> WebsiteRenderOutput
}

enum WebsiteRenderProgress: Equatable, Sendable {
    case validating, building, writing, rendering(width: Int), committing
    var title: String {
        switch self {
        case .validating: "检查内容"
        case .building: "生成页面"
        case .writing: "写入文件"
        case .rendering(let width): "渲染 \(width) 宽度"
        case .committing: "保存版本"
        }
    }
}

@MainActor protocol WebsitePipelining {
    /// 校验 → SiteBuilder → 写临时目录 → 双宽渲染检查 → 提交版本。有 error 级问题时直接抛错、不渲染。
    /// 同一项目同时只允许一次，重复调用抛错。
    func generate(_ draft: WebsiteDraft, project: WebsiteProject,
                  progress: @escaping @MainActor (WebsiteRenderProgress) -> Void) async throws -> WebsiteVersionRecord
    func generate(_ draft: WebsiteDraft, project: WebsiteProject, allowIncomplete: Bool,
                  progress: @escaping @MainActor (WebsiteRenderProgress) -> Void) async throws -> WebsiteVersionRecord
}

extension WebsitePipelining {
    func generate(_ draft: WebsiteDraft, project: WebsiteProject, allowIncomplete: Bool,
                  progress: @escaping @MainActor (WebsiteRenderProgress) -> Void) async throws -> WebsiteVersionRecord {
        try await generate(draft, project: project, progress: progress)
    }
}

// MARK: - 导出（WC03）

protocol WebsiteExporting: Sendable {
    /// 门禁不过时写一条 blocked 记录并抛错（文案说明缺什么）；通过时写 ZIP 到 `导出/` 并追加 ok 记录。
    func export(_ version: WebsiteVersionRecord, _ project: WebsiteProject) throws -> WebsiteExportRecord
}

// MARK: - 网站来源（WC11 契约，WC12 实现；docs/22 §7，存储见 docs/04 §16）

/// 一个来源的全部内容：记录 + 素材 + 来源目录。
struct WebsiteSource: Equatable, Sendable {
    var record: WebsiteSourceRecord
    var kit: WebsiteSourceKit
    /// <项目>/.labs/website-sources/<来源id>/
    var folder: URL
    func fileURL(_ relative: String) -> URL { folder.appendingPathComponent(relative) }
    /// 整页截图（1440 宽度），可能不存在。
    var screenshot: URL { folder.appendingPathComponent("screenshot.png") }
    var thumbnail: URL { folder.appendingPathComponent("thumbnail.png") }
}

protocol WebsiteSourceStoring: Sendable {
    /// 新的在前；读不了的来源目录跳过（不抛错）。
    func list(_ project: WebsiteProject) throws -> [WebsiteSource]
    /// 先写临时目录再整体改名，失败不留半成品；项目只读时抛错。
    func save(_ extraction: WebsiteSourceExtraction, record: WebsiteSourceRecord, screenshot: Data?, thumbnail: Data?,
              _ project: WebsiteProject) throws -> WebsiteSource
    /// 移到系统废纸篓；项目只读时抛错。
    func delete(_ sourceID: String, _ project: WebsiteProject) throws
}

enum WebsiteSourceProgress: Equatable, Sendable {
    case loading, capturing, extracting, saving
    var title: String {
        switch self {
        case .loading: "打开网页"
        case .capturing: "抓取页面"
        case .extracting: "提取素材"
        case .saving: "保存来源"
        }
    }
}

@MainActor protocol WebsiteSourceCapturing {
    /// 只抓 1440 宽度：抓取引擎（WKWebCaptureEngine，网址规则同网页抓取）→ 提取（WebsiteSourceExtracting）→ 保存。
    /// 不写 `抓取/`、不进网页抓取列表。可被取消（Task 取消即停）。
    func capture(_ url: URL, project: WebsiteProject,
                 progress: @escaping @MainActor (WebsiteSourceProgress) -> Void) async throws -> WebsiteSource
}

// MARK: - AI 助手（WC18 契约；pi 进程由 WC20 实现，提示词与解析由 WC19 实现；docs/22 §8）

/// pi 的一次回答：最终的助手文字与它报告的模型名。
struct WebsiteAgentReply: Equatable, Sendable {
    var text: String
    var model: String
}

/// 运行本机 pi（`--print --mode json --no-session --no-tools …`），把系统提示词与用户消息交给它，返回最终回答。
/// 找不到 pi、没登录、超时、取消、退出非 0 时抛 `WebsiteAgentError`（中文原因）。可被取消（Task 取消即结束进程）。
protocol WebsiteAgentRunning: Sendable {
    /// `model` 为空时用 pi 的默认模型；`timeout` 由调用方按任务给（生成 180 秒，填写 120 秒）。
    func run(_ prompt: WebsiteAgentPrompt, model: String?, timeout: Duration) async throws -> WebsiteAgentReply
}

/// 列出本机 pi 可用的模型（`provider/model`），读不到时为空（WC22）。
protocol WebsiteAgentModelListing: Sendable {
    func listModels() async -> [String]
}
