import AppKit
import Foundation
import WebKit

public enum PresentationRenderError: Error, LocalizedError {
  case invalidSize, rules, timeout, load, snapshot
  public var errorDescription: String? {
    switch self {
    case .invalidSize: return "预览尺寸无效。"
    case .rules: return "无法启用演示预览安全规则。"
    case .timeout: return "演示预览渲染超时。"
    case .load: return "演示预览加载失败。"
    case .snapshot: return "演示预览截图失败。"
    }
  }
}

/// 不可信 HTML 的离屏渲染器。只使用 loadHTMLString，禁用脚本并禁止外部子资源与导航。
@MainActor public final class PresentationWebRenderer: NSObject, WKNavigationDelegate {
  public static let ruleSource = """
  [{"trigger":{"url-filter":".*"},"action":{"type":"block"}},{"trigger":{"url-filter":"^file:"},"action":{"type":"ignore-previous-rules"}},{"trigger":{"url-filter":"^data:"},"action":{"type":"ignore-previous-rules"}},{"trigger":{"url-filter":"^about:"},"action":{"type":"ignore-previous-rules"}}]
  """
  private let store: WKContentRuleListStore?
  private let probe: WKURLSchemeHandler?
  private var view: WKWebView?
  private var window: NSWindow?
  private var pending: CheckedContinuation<Void, Error>?
  private var timer: Task<Void, Never>?
  public private(set) var blockedNavigations = 0

  public init(ruleStoreDirectory: URL? = nil) {
    if let ruleStoreDirectory { store = WKContentRuleListStore(url: ruleStoreDirectory) }
    else { store = WKContentRuleListStore.default() }
    probe = nil
    super.init()
  }
  // 仅测试用的自定义协议探针；内容规则仍始终启用。
  init(ruleStoreDirectory: URL, probe: WKURLSchemeHandler) {
    store = WKContentRuleListStore(url: ruleStoreDirectory)
    self.probe = probe
    super.init()
  }

  public func snapshot(html: String, width: Int, height: Int, timeout: TimeInterval = 15) async throws -> Data {
    guard width > 0, height > 0, width <= 8192, height <= 8192, timeout.isFinite, timeout > 0, timeout <= 3600 else { throw PresentationRenderError.invalidSize }
    guard pending == nil, view == nil else { throw PresentationRenderError.load }
    let rules = try await compileRules(timeout: timeout)
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.defaultWebpagePreferences.allowsContentJavaScript = false
    config.userContentController.add(rules)
    if let probe { config.setURLSchemeHandler(probe, forURLScheme: "pc05probe") }
    let web = WKWebView(frame: NSRect(x: 0, y: 0, width: width, height: height), configuration: config)
    let host = NSWindow(contentRect: web.frame, styleMask: .borderless, backing: .buffered, defer: false)
    host.contentView = web
    self.window = host; self.view = web; web.navigationDelegate = self
    defer { timer?.cancel(); timer = nil; web.stopLoading(); web.navigationDelegate = nil; self.view = nil; self.window = nil }
    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
      pending = continuation
      timer = Task { @MainActor [weak self] in
        try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
        guard !Task.isCancelled else { return }
        self?.complete(.failure(PresentationRenderError.timeout))
      }
      web.loadHTMLString(html, baseURL: nil)
    }
    let image: NSImage = try await withCheckedThrowingContinuation { continuation in
      let box = SnapshotContinuation(continuation)
      let timer = Task { @MainActor in
        try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
        if !Task.isCancelled { box.finish(.failure(PresentationRenderError.timeout)) }
      }
      let options = WKSnapshotConfiguration()
      options.rect = NSRect(x: 0, y: 0, width: width, height: height)
      options.snapshotWidth = NSNumber(value: width)
      web.takeSnapshot(with: options) { image, error in
        Task { @MainActor in
          timer.cancel()
          if let image, error == nil { box.finish(.success(image)) }
          else { box.finish(.failure(PresentationRenderError.snapshot)) }
        }
      }
    }
    var rect = NSRect(x: 0, y: 0, width: width, height: height)
    guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil),
      let color = CGColorSpace(name: CGColorSpace.sRGB),
      let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: color, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let encoded = { () -> Data? in
        bitmap.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let result = bitmap.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:])
      }() else { throw PresentationRenderError.snapshot }
    return encoded
  }

  private func compileRules(timeout: TimeInterval) async throws -> WKContentRuleList {
    guard let store else { throw PresentationRenderError.rules }
    return try await withCheckedThrowingContinuation { continuation in
      let box = RuleContinuation(continuation)
      let task = Task { @MainActor in
        try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
        if !Task.isCancelled { box.finish(.failure(PresentationRenderError.timeout)) }
      }
      store.compileContentRuleList(forIdentifier: "labs-presentation-block-external", encodedContentRuleList: Self.ruleSource) { list, error in
        Task { @MainActor in
          task.cancel()
          if let list, error == nil { box.finish(.success(list)) }
          else { box.finish(.failure(PresentationRenderError.rules)) }
        }
      }
    }
  }
  private func complete(_ result: Result<Void, Error>) {
    guard let pending else { return }
    self.pending = nil; timer?.cancel(); pending.resume(with: result)
  }
  public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { complete(.success(())) }
  public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { complete(.failure(PresentationRenderError.load)) }
  public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { complete(.failure(PresentationRenderError.load)) }
  public func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { complete(.failure(PresentationRenderError.load)) }
  public func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    let scheme = action.request.url?.scheme?.lowercased() ?? ""
    if ["file", "data", "about"].contains(scheme), action.targetFrame != nil { decisionHandler(.allow) }
    else { blockedNavigations += 1; decisionHandler(.cancel) }
  }
}

@MainActor private final class SnapshotContinuation {
  private var continuation: CheckedContinuation<NSImage, Error>?
  init(_ continuation: CheckedContinuation<NSImage, Error>) { self.continuation = continuation }
  func finish(_ result: Result<NSImage, Error>) {
    guard let continuation else { return }
    self.continuation = nil; continuation.resume(with: result)
  }
}

@MainActor private final class RuleContinuation {
  private var continuation: CheckedContinuation<WKContentRuleList, Error>?
  init(_ continuation: CheckedContinuation<WKContentRuleList, Error>) { self.continuation = continuation }
  func finish(_ result: Result<WKContentRuleList, Error>) {
    guard let continuation else { return }
    self.continuation = nil; continuation.resume(with: result)
  }
}
