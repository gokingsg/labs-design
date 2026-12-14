import AppKit
import SwiftUI
import WebKit

/// 本地文件经独立的 scheme 提供；真正的 file: URL 从不交给 WebKit。
enum WebsitePreviewNavigation: Equatable {
    case local(String), confirmExternal(URL), reject

    static let scheme = "labs-site-preview"
    static let entry = URL(string: "labs-site-preview://site/index.html")!

    static func decision(for url: URL?, userLink: Bool) -> Self {
        guard let url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.user == nil, parts.password == nil else { return .reject }
        switch parts.scheme?.lowercased() {
        case scheme:
            guard parts.host == "site", parts.port == nil, parts.query == nil,
                  parts.percentEncodedPath.hasPrefix("/"),
                  let path = parts.percentEncodedPath.dropFirst().removingPercentEncoding,
                  WebsiteLocalFiles.components(path) != nil, mime(path) != nil else { return .reject }
            return .local(path)
        case "http", "https":
            return userLink && !(parts.host ?? "").isEmpty ? .confirmExternal(url) : .reject
        case "mailto", "tel":
            return userLink && parts.host == nil && !parts.path.isEmpty ? .confirmExternal(url) : .reject
        default: return .reject
        }
    }

    static func mime(_ path: String) -> String? {
        if path == "index.html" { return "text/html; charset=utf-8" }
        if path == "css/site.css" { return "text/css; charset=utf-8" }
        guard path.hasPrefix("assets/") else { return nil }
        switch (path as NSString).pathExtension.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "gif": return "image/gif"
        default: return nil
        }
    }
}

struct WebsiteInteractivePreview: View {
    let folder: URL
    let width: Int
    @Environment(\.dismiss) private var dismiss
    @State private var external: URL?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabsSectionHeader("互动预览", subtitle: "只读 · 仅加载版本目录中的文件") {
                LabsButton(title: "关闭") { dismiss() }
            }
            if let problem { LabsHint(text: problem) }
            ScrollView(.horizontal) {
                WebsitePreviewWebView(folder: folder, external: { external = $0 }, failure: { problem = $0 })
                    .frame(width: CGFloat(width), height: Labs.settingsHeight)
            }.frame(maxWidth: .infinity)
        }
        .padding(Labs.pagePadding).frame(width: Labs.sheetWidth).background(Labs.paper)
        .alert("打开外部链接", isPresented: Binding(get: { external != nil }, set: { if !$0 { external = nil } }), presenting: external) { url in
            Button("打开") {
                if !NSWorkspace.shared.open(url) { problem = "无法打开外部链接。" }
            }
            Button("取消", role: .cancel) { }
        } message: { url in
            Text("将在默认浏览器打开 \(url.absoluteString)")
        }
    }
}

struct WebsitePreviewWebView: NSViewRepresentable {
    let folder: URL
    let external: (URL) -> Void
    let failure: (String) -> Void

    var zoom: CGFloat = 1
    var focus: String?
    var select: ((String) -> Void)?

    func makeCoordinator() -> Session { Session(folder: folder, external: external, failure: failure) }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.setURLSchemeHandler(context.coordinator, forURLScheme: WebsitePreviewNavigation.scheme)
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = context.coordinator
        web.pageZoom = zoom
        context.coordinator.focus = focus
        context.coordinator.select = select
        if select != nil {
            let click = NSClickGestureRecognizer(target: context.coordinator, action: #selector(Session.clicked(_:)))
            click.delaysPrimaryMouseButtonEvents = false
            web.addGestureRecognizer(click)
        }
        context.coordinator.start(web)
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        if web.pageZoom != zoom { web.pageZoom = zoom }
        context.coordinator.select = select
        if context.coordinator.focus != focus {
            context.coordinator.focus = focus
            context.coordinator.scroll(web)
        }
    }

    static func dismantleNSView(_ web: WKWebView, coordinator: Session) {
        coordinator.setup?.cancel()
        coordinator.reader.cancelAll()
        web.stopLoading()
        web.navigationDelegate = nil
    }

    @MainActor final class Session: NSObject, WKNavigationDelegate, WKURLSchemeHandler {
        let reader = WebsiteResourceReader()
        private let files: WebsiteLocalFiles
        private let external: (URL) -> Void
        private let failure: (String) -> Void
        var setup: Task<Void, Never>?
        var focus: String?
        var select: ((String) -> Void)?

        // 只在隔离世界读取区块坐标。站点脚本保持关闭。
        @objc func clicked(_ gesture: NSClickGestureRecognizer) {
            guard let web = gesture.view as? WKWebView else { return }
            let point = gesture.location(in: web)
            let y = web.isFlipped ? point.y : web.bounds.height - point.y
            web.callAsyncJavaScript("""
                const target = document.elementFromPoint(x, y);
                if (!target || target.closest('a,summary')) return null;
                return target.closest('[data-block]')?.id;
                """, arguments: ["x": point.x / web.pageZoom, "y": y / web.pageZoom],
                in: nil, in: .defaultClient) { [weak self] result in
                if case .success(let value) = result, let id = value as? String {
                    self?.focus = id
                    self?.select?(id)
                }
            }
        }

        func scroll(_ web: WKWebView) {
            guard let focus else { return }
            web.callAsyncJavaScript("document.getElementById(id)?.scrollIntoView({block:'nearest'})",
                                    arguments: ["id": focus], in: nil, in: .defaultClient, completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { scroll(webView) }


        init(folder: URL, external: @escaping (URL) -> Void, failure: @escaping (String) -> Void) {
            files = WebsiteLocalFiles(root: folder)
            self.external = external
            self.failure = failure
        }

        func start(_ web: WKWebView) {
            // CSP 与内容规则双重限制：即使版本文件被改动，也不发起外部子资源请求。
            let rules = """
                [{"trigger":{"url-filter":".*"},"action":{"type":"block"}},
                 {"trigger":{"url-filter":"^labs-site-preview://site/"},"action":{"type":"ignore-previous-rules"}}]
                """
            setup = Task { [weak web, weak self] in
                do {
                    guard let web else { return }
                    guard let list = try await WKContentRuleListStore.default().compileContentRuleList(
                        forIdentifier: "labs-website-interactive-v1", encodedContentRuleList: rules
                    ) else { throw WebsiteError("无法编译预览加载规则。") }
                    guard !Task.isCancelled else { return }
                    web.configuration.userContentController.add(list)
                    web.load(URLRequest(url: WebsitePreviewNavigation.entry))
                } catch {
                    if !Task.isCancelled { self?.failure("无法启用互动预览的加载限制。") }
                }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            let clicked = action.navigationType == .linkActivated && action.sourceFrame.isMainFrame
            switch WebsitePreviewNavigation.decision(for: action.request.url, userLink: clicked) {
            case .local("index.html") where action.targetFrame?.isMainFrame == true && action.request.httpMethod == "GET":
                decisionHandler(.allow)
            case .confirmExternal(let url):
                decisionHandler(.cancel)
                external(url)
            default: decisionHandler(.cancel)
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as? URLError)?.code != .cancelled { failure("无法加载版本目录中的首页。") }
        }

        func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
            guard let url = task.request.url, task.request.httpMethod == "GET",
                  case .local(let path) = WebsitePreviewNavigation.decision(for: url, userLink: false),
                  let mime = WebsitePreviewNavigation.mime(path),
                  let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
                      "Content-Type": mime,
                      "Content-Security-Policy": "sandbox; default-src 'none'; img-src labs-site-preview://site; style-src labs-site-preview://site 'unsafe-inline'; base-uri 'none'; form-action 'none'",
                      "X-Content-Type-Options": "nosniff", "Referrer-Policy": "no-referrer", "X-DNS-Prefetch-Control": "off"
                  ]) else { return task.didFailWithError(URLError(.resourceUnavailable)) }
            reader.read(files, path: path, for: task) { data in
                guard let data else { return task.didFailWithError(URLError(.resourceUnavailable)) }
                task.didReceive(response)
                task.didReceive(data)
                task.didFinish()
            }
        }

        func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) { reader.stop(task) }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            reader.cancelAll()
            failure("预览进程已退出，请重新加载预览。")
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if (error as? URLError)?.code != .cancelled { failure("预览加载中断，请重试。") }
        }
    }
}
