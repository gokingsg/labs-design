import Foundation

struct CapturedViewport: Sendable {
    let viewport: CaptureViewport
    let finalURL: URL
    let serialized: SerializedView
    let viewJSON: Data
    let screenshot: Data
    let thumbnail: Data
    let clipped: Bool
}

/// JSON 外层由 Foundation 编码；DOM 在验证后以原始 UTF-8 字节嵌入。
enum CaptureAssembly {
    static let clippingWarning = "截图已到尺寸上限，结构仍保留可读取的网页图层。"

    static func encodeView(_ serialized: SerializedView) throws -> Data {
        let dom = serialized.dom
        // Foundation 也接受 UTF-16/32；不能把这些字节或 BOM 拼入 UTF-8 外层。
        guard dom.first(where: { ![0x09, 0x0a, 0x0d, 0x20].contains($0) }) == 0x7b,
              !dom.contains(0), String(data: dom, encoding: .utf8) != nil,
              (try? JSONSerialization.jsonObject(with: dom)) is [String: Any] else {
            throw CaptureError.io("网页图层不是有效的 JSON 对象。")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var json = Data("{\"dom\":".utf8)
        json.append(dom)
        json.append(contentsOf: ",\"assets\":".utf8)
        json.append(try encoder.encode(serialized.assets))
        json.append(0x7d)
        return json
    }

    static func output(request: CaptureRequest, target: URL, capturedAt: Date, views: [CapturedViewport],
                       errors: [(CaptureViewport, CaptureError)]) throws -> CaptureOutput {
        guard let primary = views.first(where: { $0.viewport == .pc }) ?? views.first else {
            throw CaptureError.io("没有可保存的网页图层。")
        }
        let finalURL = primary.finalURL.absoluteString
        let title = primary.serialized.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle = title.isEmpty ? (primary.finalURL.host ?? finalURL) : title
        let headings = primary.serialized.headings
        var figma = try JSONSerialization.data(withJSONObject: ["format": "labs-figma-capture/1", "url": finalURL,
            "title": displayTitle, "headings": headings], options: [.sortedKeys, .withoutEscapingSlashes])
        figma.removeLast()
        figma.append(contentsOf: ",\"views\":{".utf8)
        var summaries: [String: CaptureViewSummary] = [:]
        var screenshots: [CaptureViewport: Data] = [:], thumbnails: [CaptureViewport: Data] = [:]
        var warnings: [String] = []
        var seenWarnings: Set<String> = []
        for view in views {
            let key = view.viewport.rawValue
            if !summaries.isEmpty { figma.append(0x2c) }
            figma.append(contentsOf: "\"\(key)\":".utf8)
            figma.append(view.viewJSON)
            let result = view.serialized
            var viewWarnings = result.warnings
            if view.clipped, !viewWarnings.contains(clippingWarning) { viewWarnings.append(clippingWarning) }
            for warning in viewWarnings where seenWarnings.insert(warning).inserted { warnings.append(warning) }
            summaries[key] = CaptureViewSummary(width: Double(result.pageSize.width), height: Double(result.pageSize.height),
                screenshot: view.viewport.screenshotName, thumbnail: view.viewport.thumbnailName, stats: result.stats,
                fonts: result.fonts, assetCount: result.assets.count, warnings: viewWarnings)
            screenshots[view.viewport] = view.screenshot
            thumbnails[view.viewport] = view.thumbnail
        }
        figma.append(contentsOf: "}}".utf8)
        let notes: String
        if request.mode == .interactive {
            notes = "使用内置浏览器的登录状态抓取，页面内的点击状态不保留。"
        } else if request.scripts {
            notes = "匿名浏览器快照，保留实际页面结构、字体与素材。需登录的内容需先公开访问。"
        } else {
            notes = "静态捕获，脚本在本次抓取中关闭。"
        }
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let version = "\(os.majorVersion).\(os.minorVersion)" + (os.patchVersion == 0 ? "" : ".\(os.patchVersion)")
        let manifest = CaptureManifest(id: UUID().uuidString.lowercased(), url: target.absoluteString, finalURL: finalURL,
            title: displayTitle, headings: headings, capturedAt: capturedAt, mode: request.mode, scripts: request.scripts,
            status: errors.isEmpty ? .ok : .partial, views: summaries, warnings: warnings,
            failures: errors.map { "\($0.0.title)：\($0.1.localizedDescription)" }, notes: notes, engine: "WKWebView · macOS \(version)")
        return CaptureOutput(manifest: manifest, figmaImport: figma, screenshots: screenshots, thumbnails: thumbnails)
    }
}
