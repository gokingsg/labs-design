import Darwin
import Foundation
import WebKit

// getaddrinfo 是阻塞系统调用。有限并发，不阻塞主线程或 Swift 协作线程池。
enum CaptureDNS {
    typealias Resolver = @Sendable (String) async throws -> [String]
    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "网页抓取 DNS"
        queue.maxConcurrentOperationCount = 4
        return queue
    }()

    static func resolve(_ host: String) async throws -> [String] {
        try await withCheckedThrowingContinuation { continuation in
            queue.addOperation {
                var hints = addrinfo()
                hints.ai_family = AF_INET
                hints.ai_socktype = SOCK_STREAM
                var result: UnsafeMutablePointer<addrinfo>?
                guard getaddrinfo(host, nil, &hints, &result) == 0, let result else {
                    continuation.resume(throwing: URLError(.cannotFindHost)); return
                }
                defer { freeaddrinfo(result) }
                var addresses: [String] = []
                var entry: UnsafeMutablePointer<addrinfo>? = result
                while let current = entry {
                    let info = current.pointee
                    var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                    if getnameinfo(info.ai_addr, info.ai_addrlen, &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                        addresses.append(String(cString: buffer))
                    }
                    entry = info.ai_next
                }
                continuation.resume(returning: addresses)
            }
        }
    }

    static func check(_ host: String, using resolver: Resolver) async throws {
        let addresses = try await resolver(host)
        try Task.checkCancellation()
        guard !addresses.isEmpty else { throw URLError(.cannotFindHost) }
        guard !addresses.contains(where: CaptureURLPolicy.isReservedIPv4) else {
            throw CaptureError.blocked("网页解析到非公开网络。")
        }
    }
}

@MainActor final class CaptureNavigation: NSObject, WKNavigationDelegate, WKUIDelegate {
    private let resolver: CaptureDNS.Resolver
    private let fixture: URL?
    private var pending: CheckedContinuation<URL, Error>?
    private var navigation: WKNavigation?
    private var checkedHosts: Set<String> = []
    private var checks: [UUID: Task<Void, Never>] = [:]
    private var closed = false

    init(resolver: @escaping CaptureDNS.Resolver, fixture: URL?) {
        self.resolver = resolver
        self.fixture = fixture
    }

    /// 入口的 DNS 预检已通过。重定向到新主机时仍由导航委托检查。
    func loadValidated(_ target: URL, host: String, in web: WKWebView) async throws -> URL {
        try Task.checkCancellation()
        guard !closed, pending == nil else { throw CaptureError.cancelled }
        checkedHosts = [host]
        return try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            if let fixture {
                navigation = web.loadFileURL(fixture, allowingReadAccessTo: fixture.deletingLastPathComponent())
            } else {
                navigation = web.load(URLRequest(url: target, cachePolicy: .reloadIgnoringLocalCacheData))
            }
            if navigation == nil { finish(.failure(CaptureError.loadFailed("无法开始加载网页。"))) }
        }
    }

    func stop(_ web: WKWebView, closing: Bool = false) {
        closed = closed || closing
        for check in checks.values { check.cancel() }
        checks.removeAll()
        finish(.failure(CaptureError.cancelled))
        web.stopLoading()
    }

    private func finish(_ result: Result<URL, Error>) {
        let continuation = pending
        pending = nil; navigation = nil
        continuation?.resume(with: result)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard !closed, let frame = action.targetFrame, let url = action.request.url else { decisionHandler(.cancel); return }
        if frame.isMainFrame && pending == nil { decisionHandler(.cancel); return }
        if action.shouldPerformDownload {
            if frame.isMainFrame { finish(.failure(CaptureError.blocked("网址没有返回 HTML 页面。"))) }
            decisionHandler(.cancel); return
        }
        if Self.isInlineFrame(url, isMainFrame: frame.isMainFrame) {
            decisionHandler(.allow)
            return
        }
        if let fixture {
            decisionHandler(url == fixture ? .allow : .cancel)
            return
        }
        guard let checked = try? CaptureURLPolicy.normalize(url.absoluteString), let host = checked.host else {
            if frame.isMainFrame { finish(.failure(CaptureError.blocked("已拦截非公开网页导航。"))) }
            decisionHandler(.cancel); return
        }
        if checkedHosts.contains(host) { decisionHandler(.allow); return }
        // 对跨主机导航也执行预检。WKWebView 不暴露实际连接地址，此处不能固定 DNS 结果。
        guard checks.count < 32, checkedHosts.count < 64 else {
            if frame.isMainFrame { finish(.failure(CaptureError.blocked("页面来源过多。"))) }
            decisionHandler(.cancel); return
        }
        let id = UUID()
        checks[id] = Task {
            defer { checks[id] = nil }
            do {
                try await CaptureDNS.check(host, using: resolver)
                guard !closed, !frame.isMainFrame || pending != nil else { decisionHandler(.cancel); return }
                checkedHosts.insert(host)
                decisionHandler(.allow)
            } catch {
                if !Task.isCancelled, frame.isMainFrame { finish(.failure(error)) }
                decisionHandler(.cancel)
            }
        }
    }

    /// WebKit 的空白和 srcdoc 子框架没有外部请求；主框架仍走公开网址规则。
    nonisolated static func isInlineFrame(_ url: URL, isMainFrame: Bool) -> Bool {
        !isMainFrame && ["about:blank", "about:srcdoc"].contains(url.absoluteString)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
        let attachment = Self.isAttachment(response.response)
        if response.isForMainFrame {
            guard pending != nil else { decisionHandler(.cancel); return }
            if let error = Self.mainResponseError(response.response, canShow: response.canShowMIMEType) {
                finish(.failure(error))
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        } else {
            decisionHandler(response.canShowMIMEType && !attachment ? .allow : .cancel)
        }
    }

    nonisolated static func mainResponseError(_ response: URLResponse, canShow: Bool) -> CaptureError? {
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode), http.statusCode != 304 {
            return .loadFailed("网页无法读取（HTTP \(http.statusCode)）。")
        }
        guard let mime = response.mimeType?.lowercased(), ["text/html", "application/xhtml+xml"].contains(mime),
              canShow, !isAttachment(response) else { return .blocked("网址没有返回 HTML 页面。") }
        return nil
    }

    nonisolated private static func isAttachment(_ response: URLResponse) -> Bool {
        (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?
            .split(separator: ";").first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "attachment"
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let navigation, navigation === self.navigation else { return }
        if let url = webView.url { finish(.success(url)) }
        else { finish(.failure(CaptureError.loadFailed("网页没有返回有效地址。"))) }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if let navigation, navigation === self.navigation { finish(.failure(error)) }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if let navigation, navigation === self.navigation { finish(.failure(error)) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        finish(.failure(CaptureError.loadFailed("网页渲染进程已退出。")))
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        decisionHandler(.deny)
    }

    nonisolated static func retryable(_ error: Error) -> Bool {
        let error = error as NSError
        // WebKit 将连接重置、HTTP/2、QUIC 等多数传输错误归并为 connectionLost。
        let codes: [URLError.Code] = [.timedOut, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .networkConnectionLost,
                                      .notConnectedToInternet, .resourceUnavailable, .badServerResponse]
        return error.domain == NSURLErrorDomain && codes.contains(.init(rawValue: error.code))
    }
}
