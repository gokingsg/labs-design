import Foundation
import CoreGraphics
import WebKit

// CP0 · 网页抓取原生契约（docs/23 §3）。
//
// 抓取产物与网页版 `packages/capture/capture.mjs` 同构：`figma-import.json` 的格式为
// `labs-figma-capture/1`，Labs 的 Figma 导入插件可直接读取；截图与清单另存。
// 引擎只用系统 WebKit（WKWebView），不带 Chromium、不运行 Node（AGENTS.md SwiftUI 附加规则 3）。
//
// 本文件由集成负责人维护。CP1–CP6 只能新增文件，不得修改本文件；
// 需要改契约时停下并在验收记录里说明。

// MARK: - 尺寸与请求

public enum CaptureViewport: String, Codable, CaseIterable, Hashable, Sendable {
    case pc, mobile

    /// 与网页版 `sizes` 一致：桌面 1440×900，移动 375×812（AGENTS.md 双宽门禁同为 1440/375）。
    public var size: CGSize { self == .pc ? CGSize(width: 1440, height: 900) : CGSize(width: 375, height: 812) }
    public var title: String { self == .pc ? "桌面" : "移动端" }
    /// 截图文件名（抓取目录内）。
    public var screenshotName: String { rawValue + ".png" }
    public var thumbnailName: String { rawValue + "-thumb.png" }
}

public enum CaptureSizes: String, Codable, CaseIterable, Sendable {
    case pc, mobile, all
    public var viewports: [CaptureViewport] { self == .all ? [.pc, .mobile] : [self == .pc ? .pc : .mobile] }
    public var title: String {
        switch self {
        case .pc: return "仅桌面"
        case .mobile: return "仅移动端"
        case .all: return "桌面和移动端"
        }
    }
}

/// `quick`：输入网址后在离屏视图里匿名抓取。`interactive`：用户在内置浏览器里浏览，
/// 对当前页面发起抓取，复用浏览器的网站数据（登录态），页面内的点击状态不保留。
public enum CaptureMode: String, Codable, Sendable { case quick, interactive }

public struct CaptureRequest: Sendable {
    public var url: URL
    public var sizes: CaptureSizes
    /// 是否执行网页脚本（网页版「执行网页脚本，捕获动态内容」）。关闭时为静态抓取。
    public var scripts: Bool
    public var mode: CaptureMode

    public init(url: URL, sizes: CaptureSizes = .all, scripts: Bool = true, mode: CaptureMode = .quick) {
        self.url = url; self.sizes = sizes; self.scripts = scripts; self.mode = mode
    }
}

// MARK: - 网址规则

public enum CaptureError: Error, Equatable, LocalizedError, Sendable {
    case invalidURL(String)        // 文案直接给用户看
    case blocked(String)           // 非公开网络、非 HTML 等
    case loadFailed(String)
    case cancelled
    case io(String)

    public var errorDescription: String? {
        switch self {
        case let .invalidURL(message), let .blocked(message), let .loadFailed(message), let .io(message): return message
        case .cancelled: return "已取消抓取。"
        }
    }
}

public enum CaptureURLPolicy {
    private static let reservedSuffixes = [".localhost", ".local", ".internal", ".test", ".invalid"]

    /// 规范化用户输入：缺协议时补 `https://`；只允许不含账号密码、不带端口的公开 http/https 网址。
    /// 合并了 web-to-figma `normalizeWebUrl` 与网页版 `captureUrl` 的规则（主机名须含点，拒绝保留后缀与内网 IP 字面量）。
    /// 域名解析到内网的检查在下载时进行（CP2 / CP1）。
    public static func normalize(_ input: String) throws -> URL {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CaptureError.invalidURL("请输入网页地址。") }
        let hasScheme = trimmed.range(of: "^[a-zA-Z][a-zA-Z0-9+.-]*:", options: .regularExpression) != nil
        let text = hasScheme ? trimmed : "https://" + trimmed
        guard let components = URLComponents(string: text), let url = components.url,
              let scheme = components.scheme?.lowercased(), let rawHost = components.host, !rawHost.isEmpty
        else { throw CaptureError.invalidURL("请输入有效的网页地址。") }
        let host = rawHost.lowercased().hasSuffix(".") ? String(rawHost.lowercased().dropLast()) : rawHost.lowercased()
        guard ["http", "https"].contains(scheme), components.user == nil, components.password == nil, components.port == nil,
              host.contains("."), !reservedSuffixes.contains(where: { host.hasSuffix($0) }), !isReservedIPv4(host), !host.contains(":")
        else { throw CaptureError.invalidURL("请输入可公开访问的 HTTP 或 HTTPS 网页。") }
        return url
    }

    /// 与网页版 `public-network.mjs` 的保留网段一致（IPv4）。DNS 结果也用它检查。
    public static func isReservedIPv4(_ text: String) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        let octets = parts.compactMap { UInt32($0) }
        guard octets.count == 4, octets.allSatisfy({ $0 <= 255 }) else { return false }
        let value = octets.reduce(UInt32(0)) { $0 << 8 | $1 }
        let blocks: [(UInt32, UInt32)] = [
            (0x0000_0000, 8), (0x0A00_0000, 8), (0x6440_0000, 10), (0x7F00_0000, 8), (0xA9FE_0000, 16),
            (0xAC10_0000, 12), (0xC000_0000, 24), (0xC000_0200, 24), (0xC01F_C400, 24), (0xC034_C100, 24),
            (0xC058_6300, 24), (0xC0A8_0000, 16), (0xC0AF_3000, 24), (0xC612_0000, 15), (0xC633_6400, 24),
            (0xCB00_7100, 24), (0xE000_0000, 4), (0xF000_0000, 4),
        ]
        return blocks.contains { base, bits in (value & (UInt32.max << (32 - bits))) == base }
    }
}

// MARK: - 进度

public enum CaptureStage: Equatable, Sendable {
    case opening
    case retrying
    case loading(CaptureViewport)
    case stabilizing(CaptureViewport)
    case screenshot(CaptureViewport)
    case serializing(CaptureViewport)
    case archiving(CaptureViewport)
    case saving

    public var text: String {
        switch self {
        case .opening: return "正在打开网页"
        case .retrying: return "网页连接较慢，正在自动重试"
        case let .loading(v): return "正在加载\(v.title)页面"
        case let .stabilizing(v): return "正在等待\(v.title)页面稳定"
        case let .screenshot(v): return "正在截取\(v.title)整页"
        case let .serializing(v): return "正在提取\(v.title)图层"
        case let .archiving(v): return "正在归档\(v.title)素材"
        case .saving: return "正在保存抓取结果"
        }
    }
}

// MARK: - 序列化结果（CP2 产出，CP1 汇总）

/// 一个已归档的素材，键为 `<sha256>.<ext>`，与网页版 `archiveDom` 的 `assets` 值同构。
public struct CaptureAsset: Codable, Equatable, Sendable {
    public var sha256: String
    public var mime: String
    public var data: String      // base64
    public var bytes: Int
    public init(sha256: String, mime: String, data: String, bytes: Int) {
        self.sha256 = sha256; self.mime = mime; self.data = data; self.bytes = bytes
    }
}

/// 单个宽度的序列化结果。`dom` 是序列化脚本返回的 JSON 对象原样字节
/// （图片与背景已改写为 `/web-assets/<sha256>.<ext>`，`assets` 数组已清空），不在 Swift 里建模。
public struct SerializedView: Sendable {
    public var dom: Data
    public var assets: [String: CaptureAsset]
    public var title: String
    public var headings: [String]
    public var pageSize: CGSize
    public var stats: [String: Int]
    public var fonts: [String]
    public var warnings: [String]

    public init(dom: Data, assets: [String: CaptureAsset], title: String, headings: [String], pageSize: CGSize,
                stats: [String: Int], fonts: [String], warnings: [String]) {
        self.dom = dom; self.assets = assets; self.title = title; self.headings = headings
        self.pageSize = pageSize; self.stats = stats; self.fonts = fonts; self.warnings = warnings
    }
}

/// CP2 实现：在已加载、已稳定、已冻结的页面里注入序列化脚本并归档素材。
/// 调用方（CP1 引擎）保证页面已滚回顶部、视口宽度正确。
@MainActor public protocol PageSerializer {
    func serialize(_ webView: WKWebView, viewport: CaptureViewport) async throws -> SerializedView
}

// MARK: - 抓取输出（CP1 产出，CP3 落盘）

public enum CaptureStatus: String, Codable, Sendable {
    case ok        // 所有请求的宽度都完成（截图截断、素材缺失只写警告，不影响状态）
    case partial   // 至少一个请求的宽度失败，失败原因写在 failures
}

public struct CaptureViewSummary: Codable, Equatable, Sendable {
    public var width: Double
    public var height: Double
    public var screenshot: String
    public var thumbnail: String
    public var stats: [String: Int]
    public var fonts: [String]
    public var assetCount: Int
    public var warnings: [String]
    public init(width: Double, height: Double, screenshot: String, thumbnail: String, stats: [String: Int],
                fonts: [String], assetCount: Int, warnings: [String]) {
        self.width = width; self.height = height; self.screenshot = screenshot; self.thumbnail = thumbnail
        self.stats = stats; self.fonts = fonts; self.assetCount = assetCount; self.warnings = warnings
    }
}

/// 抓取目录内的 `capture.json`。
public struct CaptureManifest: Codable, Equatable, Sendable {
    public var schemaVersion: Int = 1
    public var id: String
    public var url: String              // 请求的网址
    public var finalURL: String         // 跳转后的网址
    public var title: String
    public var headings: [String]
    public var capturedAt: Date
    public var mode: CaptureMode
    public var scripts: Bool
    public var status: CaptureStatus
    public var views: [String: CaptureViewSummary]   // 键为 CaptureViewport.rawValue
    public var warnings: [String]
    public var failures: [String]       // 失败宽度的原因，如「移动端：网页连接超时」
    public var notes: String            // 给用户看的说明，如匿名快照、静态抓取
    public var engine: String           // 如 "WKWebView · macOS 15.2"

    public init(id: String, url: String, finalURL: String, title: String, headings: [String], capturedAt: Date,
                mode: CaptureMode, scripts: Bool, status: CaptureStatus, views: [String: CaptureViewSummary],
                warnings: [String], failures: [String], notes: String, engine: String) {
        self.id = id; self.url = url; self.finalURL = finalURL; self.title = title; self.headings = headings
        self.capturedAt = capturedAt; self.mode = mode; self.scripts = scripts; self.status = status; self.views = views
        self.warnings = warnings; self.failures = failures; self.notes = notes; self.engine = engine
    }
}

/// 一次抓取的完整内存结果。`figmaImport` 是 `figma-import.json` 的字节：
/// `{"format":"labs-figma-capture/1","url","title","headings","views":{"pc":{"dom","assets"}}}`。
public struct CaptureOutput: Sendable {
    public var manifest: CaptureManifest
    public var figmaImport: Data
    public var screenshots: [CaptureViewport: Data]   // PNG，整页，高度上限 16384 px
    public var thumbnails: [CaptureViewport: Data]    // PNG，宽 400（移动端 195），首屏
    public init(manifest: CaptureManifest, figmaImport: Data, screenshots: [CaptureViewport: Data], thumbnails: [CaptureViewport: Data]) {
        self.manifest = manifest; self.figmaImport = figmaImport; self.screenshots = screenshots; self.thumbnails = thumbnails
    }
}

/// CP1 实现。`dataStore` 为空时用非持久数据（匿名）；内置浏览器模式传入浏览器的数据存储以复用登录态。
@MainActor public protocol WebCaptureEngine {
    func capture(_ request: CaptureRequest, dataStore: WKWebsiteDataStore?,
                 progress: @escaping @MainActor (CaptureStage) -> Void) async throws -> CaptureOutput
}

// MARK: - 存储（CP3）

public enum CaptureLayout {
    /// 项目文件夹内的抓取目录（docs/04 §14）。
    public static let projectFolder = "抓取"
    /// 不归属项目时，放在应用数据目录下。
    public static let unassignedFolder = "captures"
    public static let manifestFile = "capture.json"
    public static let figmaImportFile = "figma-import.json"
    /// 项目内索引；不归属项目时为 `captures/index.json`。
    public static let projectIndex = ".labs/captures.json"
    public static let unassignedIndex = "index.json"
}

public enum CaptureLocation: Equatable, Sendable {
    case project(root: URL)        // 项目文件夹根目录
    case unassigned(root: URL)     // 应用数据目录（生产为 ~/Library/Application Support/Labs Design）
}

public struct CaptureRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var folder: String          // 相对抓取根目录的文件夹名，如 20261211-153012-example.com
    public var url: String
    public var title: String
    public var capturedAt: Date
    public var status: CaptureStatus
    public var views: [CaptureViewport]
    public var mode: CaptureMode
    public init(id: String, folder: String, url: String, title: String, capturedAt: Date, status: CaptureStatus,
                views: [CaptureViewport], mode: CaptureMode) {
        self.id = id; self.folder = folder; self.url = url; self.title = title; self.capturedAt = capturedAt
        self.status = status; self.views = views; self.mode = mode
    }
}

public protocol CaptureStore: Sendable {
    func save(_ output: CaptureOutput, in location: CaptureLocation) throws -> CaptureRecord
    func list(_ location: CaptureLocation) throws -> [CaptureRecord]      // 新的在前
    func folderURL(for record: CaptureRecord, in location: CaptureLocation) throws -> URL
    func manifest(for record: CaptureRecord, in location: CaptureLocation) throws -> CaptureManifest
    /// 移到废纸篓（项目内为 `.labs/trash/`，不归属时为系统废纸篓），不直接删除。
    func trash(_ record: CaptureRecord, in location: CaptureLocation) throws
}

// MARK: - Figma 交付（CP4 / CP5）

/// CP4 实现：把一个抓取目录打成网页版同构的图层包 ZIP
/// （`figma-import.json`、各宽度 PNG、`figma-importer/` 插件、`导入说明.txt`）。
public protocol FigmaBundleWriting: Sendable {
    func writeBundle(captureFolder: URL, to destination: URL) throws
}

public enum FigmaBridgeState: Equatable, Sendable {
    case stopped
    case listening(port: UInt16)
    case connected(port: UInt16, pluginVersion: String?)
    case failed(String)
}

/// CP5 实现：本机 127.0.0.1 端口 9537–9546（docs/03 §3「捕获桥接」）上等插件来取图层。
@MainActor public protocol FigmaBridge: AnyObject {
    var state: FigmaBridgeState { get }
    func start() throws
    func stop()
    /// 把一个抓取目录排队，插件连上后自动取走；返回排队 id。
    func enqueue(captureFolder: URL, title: String) throws -> String
}
