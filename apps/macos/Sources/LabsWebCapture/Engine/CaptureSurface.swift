import AppKit
import ImageIO
import UniformTypeIdentifiers
import WebKit

@MainActor final class CaptureSurface {
    let web: WKWebView
    let navigation: CaptureNavigation
    private var window: NSWindow?
    private(set) var isClosed = false
    private let viewport: CaptureViewport

    init(viewport: CaptureViewport, scripts: Bool, source: String, dataStore: WKWebsiteDataStore?,
         resolver: @escaping CaptureDNS.Resolver, fixture: URL?) {
        self.viewport = viewport
        navigation = CaptureNavigation(resolver: resolver, fixture: fixture)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore ?? .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = scripts
        if scripts {
            config.userContentController.addUserScript(WKUserScript(source: "(() => {\n" + source + "\ninstallCaptureClock();\n})();",
                injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page))
        }
        web = WKWebView(frame: CGRect(origin: .zero, size: viewport.size), configuration: config)
        // 固定浅色外观：否则系统深色模式会经 prefers-color-scheme 透给网页，同一网址在不同机器上抓出不同结果；
        // 与网页版（Chromium 无头默认浅色）一致。
        web.appearance = NSAppearance(named: .aqua)
        if viewport == .mobile {
            web.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        }
        web.navigationDelegate = navigation
        web.uiDelegate = navigation
        let window = NSWindow(contentRect: web.frame, styleMask: .borderless, backing: .buffered, defer: false)
        self.window = window
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.isExcludedFromWindowsMenu = true
        window.identifier = NSUserInterfaceItemIdentifier("LabsWebCapture.CP1")
        window.contentView = web
        let screens = NSScreen.screens
        let left = screens.map(\.frame.minX).min() ?? 0
        let bottom = screens.map(\.frame.minY).min() ?? 0
        window.setFrameOrigin(NSPoint(x: left - viewport.size.width - 32, y: bottom - viewport.size.height - 32))
        window.orderFrontRegardless()
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        navigation.stop(web, closing: true)
        web.navigationDelegate = nil
        web.uiDelegate = nil
        window?.orderOut(nil)
        window?.contentView = nil
        window?.close()
        window = nil
    }

    func js(_ body: String, arguments: [String: Any] = [:], world: WKContentWorld? = nil) async throws -> Any? {
        try Task.checkCancellation()
        return try await web.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: world ?? .defaultClient)
    }

    func stabilize(source: String, scripts: Bool) async throws {
        _ = try await js(source + "\ninstallCaptureState(); await __labsCapture.stabilize();")
        if scripts {
            _ = try await js("""
                const freeze = frame => {
                  try {
                    frame.__dwCaptureClock?.freeze();
                    for (let i = 0; i < frame.frames.length; i++) freeze(frame.frames[i]);
                  } catch { /* 跨来源 iframe 无法读取其时钟。 */ }
                };
                freeze(window);
                """, world: .page)
        }
    }

    func screenshots() async throws -> (full: Data, thumb: Data, clipped: Bool) {
        guard let measured = try await js("return __labsCapture.height();") as? NSNumber,
              measured.doubleValue.isFinite, measured.doubleValue > 0 else { throw Self.imageError }
        let cap = 16_384
        let height = Int(min(measured.doubleValue.rounded(.up), Double(cap)))
        let width = Int(viewport.size.width), tileHeight = Int(viewport.size.height)
        let thumbWidth = viewport == .pc ? 400 : 195
        let firstHeight = min(height, tileHeight)
        let thumbHeight = max(1, Int((Double(firstHeight * thumbWidth) / Double(width)).rounded()))
        let bitmap = try Self.bitmap(width, height)
        let thumb = try Self.bitmap(thumbWidth, thumbHeight)
        let first = try await snapshot(height: firstHeight)
        bitmap.draw(first, in: CGRect(x: 0, y: height - firstHeight, width: width, height: firstHeight))
        thumb.interpolationQuality = .high
        thumb.draw(first, in: CGRect(x: 0, y: 0, width: thumbWidth, height: thumbHeight))
        if height > firstHeight {
            _ = try await js("__labsCapture.prepareTiles();")
            for row in stride(from: firstHeight, to: height, by: tileHeight) {
                let value = try await js("return await __labsCapture.scrollTo(top);", arguments: ["top": row]) as? NSNumber
                let end = min(height, row + tileHeight)
                guard let top = value?.doubleValue, top >= 0, top <= Double(row) + 0.5,
                      top + Double(tileHeight) >= Double(end) - 0.5 else { throw Self.imageError }
                let tile = try await snapshot(height: tileHeight)
                bitmap.saveGState()
                bitmap.clip(to: CGRect(x: 0, y: height - end, width: width, height: end - row))
                bitmap.draw(tile, in: CGRect(x: 0, y: Double(height - tileHeight) - top,
                                             width: Double(width), height: Double(tileHeight)))
                bitmap.restoreGState()
            }
        }
        _ = try await js("await __labsCapture.restore();")
        guard let fullImage = bitmap.makeImage(), let thumbImage = thumb.makeImage() else { throw Self.imageError }
        let clipped = measured.doubleValue > Double(cap)
        return try await Task.detached(priority: .userInitiated) {
            (try CapturePNG.encode(fullImage), try CapturePNG.encode(thumbImage), clipped)
        }.value
    }

    private func snapshot(height: Int) async throws -> CGImage {
        try Task.checkCancellation()
        let options = WKSnapshotConfiguration()
        options.rect = CGRect(x: 0, y: 0, width: viewport.size.width, height: CGFloat(height))
        options.snapshotWidth = NSNumber(value: Double(viewport.size.width))
        options.afterScreenUpdates = true
        let image = try await web.takeSnapshot(configuration: options)
        var rect = options.rect
        guard let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { throw Self.imageError }
        return cg
    }

    private static let imageError = CaptureError.io("无法生成网页截图。")

    private static func bitmap(_ width: Int, _ height: Int) throws -> CGContext {
        guard let color = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: color, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw imageError }
        return context
    }
}

private enum CapturePNG {
    static func encode(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw CaptureError.io("无法生成网页截图。")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CaptureError.io("无法生成网页截图。") }
        return data as Data
    }
}
