import AppKit
import ImageIO
import LabsWebsiteCore
import UniformTypeIdentifiers
import WebKit

@MainActor final class WKWebsiteRenderer: WebsiteRendering {
    private let timeout: Duration
    private let fixtureScripts: Bool
    private let observeView: (WKWebView) -> Void
    private let ruleStoreURL: URL?
    private var rules: WKContentRuleList?

    init(timeout: Duration = .seconds(15), fixtureScripts: Bool = false, ruleStoreURL: URL? = nil,
         observeView: @escaping (WKWebView) -> Void = { _ in }) {
        self.timeout = timeout
        self.fixtureScripts = fixtureScripts
        self.ruleStoreURL = ruleStoreURL
        self.observeView = observeView
    }

    func render(siteFolder: URL, widths: [Int]) async throws -> WebsiteRenderOutput {
        var output = WebsiteRenderOutput(checks: [], screenshots: [:], pageHeights: [:], warnings: [])
        let folder = siteFolder.resolvingSymlinksInPath().standardizedFileURL
        for width in widths {
            try Task.checkCancellation()
            let surface = WebsiteRenderSurface(session: WebsiteRenderSession(folder: folder, fixtureScripts: fixtureScripts))
            defer { surface.close() }
            do {
                guard WebsiteWidths.all.contains(width) else { throw WebsiteError("不支持此视口宽度。") }
                let result = try await WebsiteRenderDeadline<WebsiteRenderSurface.Result>().run(for: timeout, abort: {
                    surface.close()
                }) {
                    if self.rules == nil {
                        let store = self.ruleStoreURL.map { WKContentRuleListStore(url: $0) } ?? WKContentRuleListStore.default()
                        self.rules = try await store?.compileContentRuleList(forIdentifier: "LabsDesign.Website.Offline.v1",
                                                                            encodedContentRuleList: WebsiteRenderSession.ruleJSON)
                    }
                    try Task.checkCancellation()
                    guard let rules = self.rules else { throw WebsiteError("无法启用站点离线限制。") }
                    surface.open(width: width, rules: rules, observe: self.observeView)
                    return try await surface.collect(width: width)
                }
                try Task.checkCancellation()
                let name = WebsiteVersionRecord.screenshotName(width: width)
                try await Task.detached(priority: .userInitiated) {
                    try result.png.write(to: folder.appendingPathComponent(name), options: .atomic)
                }.value
                output.screenshots[width] = name
                output.pageHeights[width] = result.height
                output.checks += result.checks
                if result.height > WebsiteRenderSurface.heightLimit {
                    output.warnings.append("\(width) 宽度：页面高 \(result.height) 像素，截图已截断至 16384 像素。")
                }
            } catch {
                try Task.checkCancellation()
                let reason = (error as? WebsiteError)?.message ?? "无法完成站点渲染或写入截图。"
                output.warnings.append("\(width) 宽度：\(reason)")
                output.checks += WebsiteCheck.Kind.allCases.filter { $0 != .content }.map {
                    WebsiteCheck(kind: $0, width: width, passed: false, detail: reason)
                }
            }
        }
        return output
    }
}

// 离屏窗口和滚动分段拼接参考 LabsWebCapture/Engine/CaptureSurface.swift。
@MainActor private final class WebsiteRenderSurface {
    struct Result {
        let png: Data
        let height: Int
        let checks: [WebsiteCheck]
    }

    static let heightLimit = 16_384
    private static let tileHeight = 768
    private static let imageError = WebsiteError("无法生成站点截图。")
    private let session: WebsiteRenderSession
    private var web: WKWebView?
    private var window: NSWindow?

    init(session: WebsiteRenderSession) { self.session = session }

    func open(width: Int, rules: WKContentRuleList, observe: (WKWebView) -> Void) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.setURLSchemeHandler(session, forURLScheme: WebsiteRenderSession.scheme)
        let controller = config.userContentController
        controller.add(rules)
        controller.add(session, name: WebsiteRenderSession.messageName)
        controller.addUserScript(WKUserScript(source: WebsiteRenderSession.hooks, injectionTime: .atDocumentStart,
                                              forMainFrameOnly: true))
        let frame = CGRect(x: 0, y: 0, width: width, height: Self.tileHeight)
        let view = WKWebView(frame: frame, configuration: config)
        web = view
        view.appearance = NSAppearance(named: .aqua)
        view.navigationDelegate = session
        view.uiDelegate = session
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        self.window = window
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.isExcludedFromWindowsMenu = true
        window.contentView = view
        let left = NSScreen.screens.map(\.frame.minX).min() ?? 0
        let bottom = NSScreen.screens.map(\.frame.minY).min() ?? 0
        window.setFrameOrigin(NSPoint(x: left - CGFloat(width) - 32, y: bottom - CGFloat(Self.tileHeight) - 32))
        window.orderFrontRegardless()
        observe(view)
    }

    func close() {
        guard let web else { return }
        self.web = nil
        session.reader.cancelAll()
        session.finish(CancellationError())
        web.navigationDelegate = nil
        web.uiDelegate = nil
        web.configuration.userContentController.removeScriptMessageHandler(forName: WebsiteRenderSession.messageName)
        web.stopLoading()
        window?.orderOut(nil)
        window?.contentView = nil
        window?.close()
        window = nil
    }

    func collect(width: Int) async throws -> Result {
        if let web { try await session.load(web) } else { throw CancellationError() }
        let measurement = try await js("""
            if (document.readyState !== 'complete') await new Promise(resolve => addEventListener('load', resolve, {once: true}));
            const images = [...document.images];
            images.forEach(image => { image.loading = 'eager'; });
            await Promise.allSettled(images.map(image => image.decode()));
            return Math.max(document.documentElement.scrollHeight, document.body?.scrollHeight ?? 0);
            """)
        guard let height = (measurement as? NSNumber)?.intValue, height > 0 else {
            throw WebsiteError("无法读取页面高度。")
        }
        let image = try await screenshot(width: width, height: min(height, Self.heightLimit))
        let raw = try await js("""
            const blocks = [...document.querySelectorAll('[data-block]')];
            return {
              zero: blocks.flatMap((block, i) => block.getBoundingClientRect().height > 0 ? [] : [i + 1]),
              broken: [...document.querySelectorAll('a[href^="#"]')].filter(a =>
                blocks.filter(b => b.id === a.getAttribute('href').slice(1)).length !== 1).length,
              blocks: blocks.length,
              overflow: document.documentElement.scrollWidth - innerWidth,
              images: [...document.images].filter(image => !image.naturalWidth)
                .map(image => image.currentSrc || image.getAttribute('src') || '未设置图片路径'),
              placeholders: document.querySelectorAll('[data-placeholder]').length
            };
            """)
        guard let info = raw as? [String: Any], let broken = info["broken"] as? Int, let zero = info["zero"] as? [Int], let blocks = info["blocks"] as? Int,
              let overflow = info["overflow"] as? Int, let images = info["images"] as? [String],
              let placeholders = info["placeholders"] as? Int else { throw WebsiteError("无法读取页面检查结果。") }
        func check(_ kind: WebsiteCheck.Kind, _ passed: Bool, _ detail: String) -> WebsiteCheck {
            WebsiteCheck(kind: kind, width: width, passed: passed, detail: detail)
        }
        let rejected = session.rejected.sorted()
        let runtime = session.runtimeErrors
        let imageFailures = images.isEmpty ? [] : ["\(images.count) 张图片无法加载：\(images.prefix(5).map(WebsiteRenderSession.label).joined(separator: "、"))"]
        let resourceFailures = rejected.isEmpty ? [] : ["\(rejected.count) 个资源请求失败：\(rejected.prefix(5).joined(separator: "、"))"]
        let checks = [
            check(.sections, zero.isEmpty && broken == 0, broken > 0 ? "有 \(broken) 个页内链接目标无效。" : zero.isEmpty ? "已渲染 \(blocks) 个区块。" : "第 \(zero.map(String.init).joined(separator: "、")) 个区块高度为 0。"),
            check(.runtime, runtime.isEmpty, runtime.isEmpty ? "未发现运行错误。" : "发现运行错误：\(runtime.prefix(5).joined(separator: "；"))"),
            check(.overflow, overflow <= 1, overflow <= 1 ? "页面未横向溢出。" : "页面横向溢出 \(overflow) 像素。"),
            check(.resources, images.isEmpty && rejected.isEmpty, images.isEmpty && rejected.isEmpty ? "图片与资源均可加载。" : (imageFailures + resourceFailures).joined(separator: "；")),
            check(.placeholder, placeholders == 0, placeholders == 0 ? "没有残留占位。" : "发现 \(placeholders) 处残留占位。")
        ]
        let png = try await Task.detached(priority: .userInitiated) { try Self.encode(image) }.value
        return Result(png: png, height: height, checks: checks)
    }

    private func js(_ source: String, arguments: [String: Any] = [:]) async throws -> Any? {
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { continuation in
            guard let web else { return continuation.resume(throwing: CancellationError()) }
            web.callAsyncJavaScript(source, arguments: arguments, in: nil, in: .defaultClient) {
                continuation.resume(with: $0.map(Optional.some))
            }
        }
    }

    private func screenshot(width: Int, height: Int) async throws -> CGImage {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Self.imageError }
        let tileHeight = Self.tileHeight
        for row in stride(from: 0, to: height, by: tileHeight) {
            let end = min(height, row + tileHeight)
            let top = try await js("""
                window.scrollTo({left: 0, top: row, behavior: 'instant'});
                if (row) await Promise.race([
                  new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))),
                  new Promise(resolve => setTimeout(resolve, 120))
                ]);
                return window.scrollY;
                """, arguments: ["row": row])
            guard let offset = (top as? NSNumber)?.doubleValue, offset >= 0, offset <= Double(row) + 0.5,
                  offset + Double(tileHeight) >= Double(end) - 0.5 else { throw Self.imageError }
            let tile = try await snapshot(width: width, height: tileHeight)
            context.saveGState()
            context.clip(to: CGRect(x: 0, y: height - end, width: width, height: end - row))
            context.draw(tile, in: CGRect(x: 0, y: Double(height - tileHeight) - offset,
                                          width: Double(width), height: Double(tileHeight)))
            context.restoreGState()
        }
        _ = try await js("window.scrollTo({left: 0, top: 0, behavior: 'instant'});")
        guard let image = context.makeImage() else { throw Self.imageError }
        return image
    }

    private func snapshot(width: Int, height: Int) async throws -> CGImage {
        try Task.checkCancellation()
        let config = WKSnapshotConfiguration()
        config.rect = CGRect(x: 0, y: 0, width: width, height: height)
        config.snapshotWidth = NSNumber(value: width)
        config.afterScreenUpdates = true
        return try await withCheckedThrowingContinuation { continuation in
            guard let web else { return continuation.resume(throwing: CancellationError()) }
            web.takeSnapshot(with: config) { image, error in
                var rect = config.rect
                guard let tile = image?.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
                    return continuation.resume(throwing: Self.imageError)
                }
                continuation.resume(returning: tile)
            }
        }
    }

    nonisolated private static func encode(_ image: CGImage) throws -> Data {
        let bytes = NSMutableData()
        guard let encoder = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil) else {
            throw WebsiteError("无法编码站点截图。")
        }
        CGImageDestinationAddImage(encoder, image, nil)
        guard CGImageDestinationFinalize(encoder) else { throw WebsiteError("无法编码站点截图。") }
        return bytes as Data
    }
}
