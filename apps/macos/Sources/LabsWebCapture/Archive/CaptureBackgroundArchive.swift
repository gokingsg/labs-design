import Foundation
import WebKit

/// 只补 Figma 的单张图片填充 / 单层线性渐变无法表达的背景。保留上游的降级样式。
@MainActor
struct CaptureBackgroundArchive {
    private var remaining = 32
    private var pixels = 4_500_000.0
    private let deadline = ContinuousClock.now + .seconds(8)
    private(set) var missed = 0

    mutating func archive(_ node: [String: Any], in webView: WKWebView, files: inout CaptureArchivedFiles) async throws -> [String: Any] {
        try Task.checkCancellation()
        var node = node
        if node["type"] as? String == "element", var styles = node["styles"] as? [String: Any],
           let paint = styles["backgroundPaint"] as? [String: String], Self.needsSnapshot(paint),
           let rect = node["rect"] as? [String: Double], let width = rect["w"], let height = rect["h"],
           width.isFinite, height.isFinite, width > 0, height > 0 {
            let cost = ceil(width) * ceil(height)
            if remaining > 0, cost <= pixels, width <= 2048, height <= 2048, ContinuousClock.now < deadline {
                remaining -= 1
                pixels -= cost
                do {
                    let png = try await Self.snapshot(paint, width: width, height: height, in: webView)
                    let key = try files.add(CaptureArchiveImage(data: png, mime: "image/png", ext: "png"))
                    styles["bgSnapshot"] = [["x": 0, "y": 0, "w": width, "h": height, "file": "/web-assets/" + key]]
                    node["styles"] = styles
                } catch {
                    try Task.checkCancellation()
                    if error is CancellationError { throw error }
                    missed += 1
                }
            } else { missed += 1 }
        }
        if let children = node["children"] as? [[String: Any]] {
            var archived: [[String: Any]] = []
            archived.reserveCapacity(children.count)
            for child in children { archived.append(try await archive(child, in: webView, files: &files)) }
            node["children"] = archived
        }
        return node
    }

    private static func needsSnapshot(_ paint: [String: String]) -> Bool {
        guard let image = paint["background-image"], image != "none" else { return false }
        // 雪碧图仅可见某个偏移区域；多层或非线性渐变也不是普通的 Figma 填充。
        return paint["background-position", default: ""].range(of: #"(?:^|\s)-\d"#, options: .regularExpression) != nil
            || paint["background-size", default: ""].contains(",")
            || paint["background-position", default: ""].contains(",")
            || image.range(of: #"\),\s*(?:url|(?:repeating-)?(?:linear|radial|conic)-gradient|image-set)\("#, options: .regularExpression) != nil
            || image.hasPrefix("radial-gradient(") || image.hasPrefix("conic-gradient(") || image.hasPrefix("repeating-")
    }

    private static func snapshot(_ paint: [String: String], width: Double, height: Double, in webView: WKWebView) async throws -> Data {
        let index = Int(Int32.max)
        let world = CaptureScript.isolated
        guard let region = CaptureSnapshotRegion(["index": index, "rect": ["x": 0.0, "y": 0.0, "w": width, "h": height]]) else {
            throw CaptureImageError.unavailable
        }
        let remove = "globalThis.__labsBackgroundSample?.remove(); delete globalThis.__labsBackgroundSample;"
        do {
            _ = try await CaptureScript.run(webView, sample, arguments: ["index": index, "paint": paint, "width": width, "height": height], world: world)
            let png = try await CaptureRegionSnapshot.take(webView, region)
            _ = try await CaptureScript.run(webView, remove, world: world)
            return png
        } catch {
            _ = try? await CaptureScript.run(webView, remove, world: world)
            throw error
        }
    }

    // 沿用 web-to-figma background-capture.js 的空样本：只画 CSS 背景，不复制前景或后代。
    private static let sample = """
        const sample = document.createElement('dw-background');
        sample.setAttribute('data-dw-region', String(index));
        const base = { all: 'initial', display: 'block', position: 'absolute', left: '0', top: '0',
          width: `${width}px`, height: `${height}px`, 'box-sizing': 'border-box',
          'border-style': 'solid', 'border-color': 'transparent', overflow: 'hidden',
          'pointer-events': 'none', 'z-index': '2147483647' };
        for (const [property, value] of Object.entries(base)) sample.style.setProperty(property, value, 'important');
        for (const [property, value] of Object.entries(paint)) {
          if (value && /^(background-(image|color|size|position|repeat|origin|clip|blend-mode)|mask-(image|size|position|repeat|origin|clip|mode|composite)|border-.*-(radius|width)|padding-(top|right|bottom|left)|font-size|color)$/.test(property)) {
            sample.style.setProperty(property, value, 'important');
          }
        }
        globalThis.__labsBackgroundSample = sample;
        document.documentElement.appendChild(sample);
        """
}
