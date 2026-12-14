import Foundation
import WebKit

@MainActor final class WebsiteRenderSession: NSObject, WKURLSchemeHandler, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    static let scheme = "labs-site"
    static let entry = URL(string: "labs-site://preview/index.html")!
    static let messageName = "websiteInspection"
    static let ruleJSON = """
        [{"trigger":{"url-filter":".*"},"action":{"type":"block"}},
         {"trigger":{"url-filter":"^labs-site://preview/"},"action":{"type":"ignore-previous-rules"}}]
        """

    let reader = WebsiteResourceReader()
    private let files: WebsiteLocalFiles
    private let fixtureScripts: Bool
    private var initial = true
    private var loading: CheckedContinuation<Void, Error>?
    private var navigation: WKNavigation?
    private(set) var rejected: Set<String> = []
    private(set) var runtimeErrors: [String] = []

    init(folder: URL, fixtureScripts: Bool) {
        files = WebsiteLocalFiles(root: folder)
        self.fixtureScripts = fixtureScripts
    }

    func load(_ web: WKWebView) async throws {
        try await withCheckedThrowingContinuation { continuation in
            loading = continuation
            navigation = web.load(URLRequest(url: Self.entry, cachePolicy: .reloadIgnoringLocalCacheData))
            if navigation == nil { finish(WebsiteError("无法开始加载站点。")) }
        }
    }

    func finish(_ error: Error? = nil) {
        let pending = loading
        loading = nil
        navigation = nil
        if let error { pending?.resume(throwing: error) } else { pending?.resume() }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        if initial, loading != nil, action.targetFrame?.isMainFrame == true, action.request.url == Self.entry {
            initial = false
            decisionHandler(.allow)
        } else {
            if let url = action.request.url { rejected.insert(Self.label(url.absoluteString)) }
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let navigation, navigation === self.navigation { finish() }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if let navigation, navigation === self.navigation { finish(WebsiteError("无法加载站点首页。")) }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        self.webView(webView, didFail: navigation, withError: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        finish(WebsiteError("站点渲染进程已退出。"))
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url else { return task.didFailWithError(URLError(.badURL)) }
        guard task.request.httpMethod == "GET", let path = Self.localPath(url), let mime = Self.mime(path) else {
            rejected.insert(Self.label(url.absoluteString))
            return task.didFailWithError(URLError(.resourceUnavailable))
        }
        reader.read(files, path: path, for: task) { [weak self] data in
            guard let self else { return }
            guard let data else {
                self.rejected.insert(Self.label(url.absoluteString))
                return task.didFailWithError(URLError(.resourceUnavailable))
            }
            // 响应头在 HTML 解析前生效；明确列出自定义源，不依赖 sandbox 中的 'self'。
            let scripts = self.fixtureScripts ? "'unsafe-inline'" : "'none'"
            let policy = "sandbox allow-scripts; default-src 'none'; img-src labs-site://preview; " +
                "style-src labs-site://preview 'unsafe-inline'; script-src \(scripts); base-uri 'none'; form-action 'none'"
            guard let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
                "Content-Type": mime, "Content-Length": String(data.count), "Content-Security-Policy": policy,
                "X-Content-Type-Options": "nosniff", "Referrer-Policy": "no-referrer", "X-DNS-Prefetch-Control": "off"
            ]) else { return task.didFailWithError(URLError(.badServerResponse)) }
            task.didReceive(response)
            task.didReceive(data)
            task.didFinish()
        }
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) { reader.stop(task) }

    static func localPath(_ url: URL) -> String? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == scheme, parts.host == "preview", parts.port == nil,
              parts.user == nil, parts.password == nil, parts.query == nil,
              parts.percentEncodedPath.hasPrefix("/"),
              let path = parts.percentEncodedPath.dropFirst().removingPercentEncoding,
              WebsiteLocalFiles.components(path) != nil else { return nil }
        return path
    }

    private static func mime(_ path: String) -> String? {
        if path == "index.html" { return "text/html; charset=utf-8" }
        if path == "css/site.css" { return "text/css; charset=utf-8" }
        guard path.hasPrefix("assets/") else { return nil }
        switch (path as NSString).pathExtension.lowercased() {
        case "png": return "image/png"
        case "jpg": return "image/jpeg"
        case "webp": return "image/webp"
        case "gif": return "image/gif"
        default: return nil
        }
    }

    static func label(_ value: String) -> String {
        if value.hasPrefix("labs-site://preview/") { return String(value.dropFirst("labs-site://preview/".count).prefix(180)) }
        return String(value.prefix(180))
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let payload = message.body as? [String: String],
              let kind = payload["kind"], let text = payload["text"] else { return }
        if kind == "resource" { rejected.insert(Self.label(text)) }
        if kind == "runtime", runtimeErrors.count < 20 { runtimeErrors.append(String(text.prefix(240))) }
    }

    static let hooks = """
        (() => {
          const send = (kind, text) => window.webkit.messageHandlers.websiteInspection.postMessage({kind, text: String(text)});
          window.onerror = (message, source, line, column, error) => {
            send('runtime', error?.message || (message === 'Script error.' ? '脚本报错（WebKit 未返回详情）' : message));
          };
          window.addEventListener('unhandledrejection', event => send('runtime', event.reason));
          const original = console.error;
          console.error = (...args) => { send('runtime', args.join(' ')); original.apply(console, args); };
          window.addEventListener('securitypolicyviolation', event => send('resource', event.blockedURI || event.violatedDirective));
          window.addEventListener('error', event => {
            const target = event.target;
            const url = target?.currentSrc || target?.src || target?.href;
            if (target !== window && url) send('resource', url);
          }, true);
        })();
        """
}
