import SwiftUI
import WebKit
import LabsWebCapture

@MainActor
final class CaptureBrowser: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    // 固定 UUID 只供网页抓取使用，不触及其它预览和应用会话。
    private static let storeID = UUID(uuid: (0x1f, 0x4b, 0xc9, 0x7a, 0x4b, 0xee, 0x4a, 0x64, 0xbf, 0x5e, 0x87, 0xb0, 0xa5, 0x07, 0x9f, 0x91))
    static func persistentStore() -> WKWebsiteDataStore { WKWebsiteDataStore(forIdentifier: storeID) }

    @Published var address = ""
    @Published private(set) var currentURL: URL?
    @Published private(set) var loading = false
    @Published private(set) var progress = 0.0
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var message: String?

    let dataStore: WKWebsiteDataStore
    let webView: WKWebView
    private var observations: [NSKeyValueObservation] = []
    private var navigation: WKNavigation?

    init(dataStore: WKWebsiteDataStore, scripts: Bool) {
        self.dataStore = dataStore
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.defaultWebpagePreferences.allowsContentJavaScript = scripts
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        observations = [webView.observe(\.estimatedProgress, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.updateChrome() }
        }, webView.observe(\.isLoading, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.updateChrome() }
        }, webView.observe(\.url, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.updateChrome() }
        }]
    }

    func go() {
        do { open(try CaptureURLPolicy.normalize(address)) }
        catch { message = error.localizedDescription }
    }

    func open(_ url: URL) {
        do {
            let safe = try Self.allowedURL(url)
            address = safe.absoluteString
            message = nil
            navigation = webView.load(URLRequest(url: safe))
            updateChrome()
        } catch { message = error.localizedDescription }
    }

    func back() { message = nil; navigation = webView.goBack(); updateChrome() }
    func forward() { message = nil; navigation = webView.goForward(); updateChrome() }
    func refresh() { message = nil; navigation = webView.reload(); updateChrome() }
    func stop() { webView.stopLoading() }

    static func allowedURL(_ url: URL) throws -> URL {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw CaptureError.blocked("内置浏览器只允许公开的 HTTP 或 HTTPS 网页。")
        }
        return try CaptureURLPolicy.normalize(url.absoluteString)
    }

    private func updateChrome() {
        progress = webView.estimatedProgress
        loading = webView.isLoading
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        // 同文档跳转不触发 didFinish；同步当前网址，但不覆盖用户正在编辑的输入。
        if !loading, let previous = currentURL, let url = webView.url.flatMap({ try? Self.allowedURL($0) }), url != previous {
            if address == previous.absoluteString { address = url.absoluteString }
            currentURL = url
        }
    }

    static func actionBlockReason(url: URL?, hasTarget: Bool, isDownload: Bool) -> String? {
        if !hasTarget { return "已拦截新窗口。请在地址栏打开网页。" }
        if isDownload { return "内置浏览器不支持下载。" }
        guard let url, (try? allowedURL(url)) != nil else {
            return "已拦截导航：仅允许公开的 HTTP 或 HTTPS 网页。"
        }
        return nil
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        if let reason = Self.actionBlockReason(url: action.request.url, hasTarget: action.targetFrame != nil, isDownload: action.shouldPerformDownload) {
            message = reason
            return .cancel
        }
        if action.targetFrame?.isMainFrame == true { message = nil }
        return .allow
    }

    static func responseBlockReason(url: URL?, canShowMIMEType: Bool, disposition: String?) -> String? {
        guard let url, (try? allowedURL(url)) != nil else { return "已拦截跳转：目标不是允许的网页地址。" }
        let attachment = disposition?.split(separator: ";").first?.trimmingCharacters(in: .whitespaces).lowercased() == "attachment"
        return !canShowMIMEType || attachment ? "内置浏览器不支持下载。" : nil
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")
        if let reason = Self.responseBlockReason(url: response.response.url, canShowMIMEType: response.canShowMIMEType, disposition: disposition) {
            message = reason
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        message = "已拦截新窗口。请在地址栏打开网页。"
        return nil
    }

    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision { .deny }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        block(download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        block(download)
    }

    private func block(_ download: WKDownload) {
        message = "内置浏览器不支持下载。"
        download.cancel { _ in }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        self.navigation = navigation
        updateChrome()
    }

    func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        if let url = webView.url, (try? Self.allowedURL(url)) == nil {
            message = "已拦截跳转：目标不是允许的网页地址。"
            webView.stopLoading()
        }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard self.navigation == nil || navigation === self.navigation else { return }
        currentURL = webView.url.flatMap { try? Self.allowedURL($0) }
        if let currentURL { address = currentURL.absoluteString }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard self.navigation == nil || navigation === self.navigation else { return }
        currentURL = webView.url.flatMap { try? Self.allowedURL($0) }
        if let currentURL { address = currentURL.absoluteString }
        updateChrome()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(navigation, error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(navigation, error)
    }

    private func failed(_ navigation: WKNavigation?, _ error: Error) {
        guard self.navigation == nil || navigation === self.navigation else { return }
        let code = error as NSError
        if !(code.domain == NSURLErrorDomain && code.code == NSURLErrorCancelled), message == nil {
            message = "无法加载网页：\(error.localizedDescription)"
        }
        updateChrome()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        currentURL = nil
        message = "网页进程已退出，请刷新后重试。"
        updateChrome()
    }
}

private struct CaptureWebContent: NSViewRepresentable {
    let browser: CaptureBrowser
    func makeNSView(context: Context) -> WKWebView { browser.webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

struct CaptureBrowserPanel: View {
    @ObservedObject var browser: CaptureBrowser
    @ObservedObject var model: CaptureModel
    let openRecord: (CaptureRecord) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            HStack(spacing: Labs.radiusXS) {
                navigationButton("后退", "chevron.left", disabled: !browser.canGoBack, action: browser.back)
                navigationButton("前进", "chevron.right", disabled: !browser.canGoForward, action: browser.forward)
                navigationButton("刷新", "arrow.clockwise", disabled: browser.currentURL == nil && !browser.canGoBack && browser.address.isEmpty) {
                    if browser.currentURL == nil { browser.go() } else { browser.refresh() }
                }
                LabsTextField(placeholder: "输入公开网页地址", text: $browser.address, symbol: "globe").onSubmit(browser.go)
                LabsButton(title: "前往", action: browser.go)
                LabsButton(title: "抓取当前页", symbol: "viewfinder", kind: .primary) {
                    if let url = browser.currentURL { model.startInteractive(url, dataStore: browser.dataStore) }
                }
                .disabled(browser.currentURL == nil || browser.loading || model.running || model.scope?.writable != true)
            }
            HStack {
                Text("内置浏览器 · \(model.sizes.title)").font(Labs.caption).foregroundStyle(Labs.muted)
                Spacer()
                Text("抓取将重新载入网址并复用此浏览器登录态，不保留页面内点击状态。")
                    .font(Labs.micro).foregroundStyle(Labs.muted)
            }
            if browser.loading {
                ProgressView(value: browser.progress).tint(Labs.link).accessibilityLabel("网页加载进度")
            }
            if let message = browser.message { LabsHint(text: message, symbol: "exclamationmark.circle") }
            CaptureRunNotice(model: model)
            CaptureWebContent(browser: browser)
                .background(Labs.paper)
                .overlay {
                    if browser.currentURL == nil && !browser.loading {
                        LabsEmpty(symbol: "safari", title: "还没有打开网页", detail: "在地址栏输入公开网页地址。")
                            .allowsHitTesting(false)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Labs.radiusM))
                .overlay(RoundedRectangle(cornerRadius: Labs.radiusM).strokeBorder(Labs.hairline, lineWidth: Labs.hairlineWidth))
            HStack(alignment: .center, spacing: Labs.radiusM) {
                Text("本次浏览已抓取 · \(model.interactiveRecords.count)").font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                if !model.interactiveRecords.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: Labs.radiusXS) {
                            ForEach(model.interactiveRecords) { record in
                                LabsButton(title: record.title.isEmpty ? record.url : record.title, symbol: "doc", kind: .secondary) { openRecord(record) }
                                    .help(record.status == .partial ? "部分完成 · \(record.url)" : record.url)
                            }
                        }
                    }
                } else {
                    Text("抓取后可继续浏览下一页").font(Labs.caption).foregroundStyle(Labs.muted)
                }
            }
        }.padding(Labs.pagePadding)
    }

    private func navigationButton(_ title: String, _ icon: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        LabsButton(title: "", symbol: icon, kind: .icon, action: action)
            .accessibilityLabel(title).help(title).disabled(disabled)
    }
}
