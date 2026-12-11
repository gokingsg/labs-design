import Foundation
import WebKit

/// 调用方负责加载、稳定、冻结页面并回到顶部。序列化不改变画板的视口。
@MainActor
public final class WKPageSerializer: PageSerializer {
    typealias RegionCapture = @MainActor (WKWebView, CaptureSnapshotRegion) async throws -> Data
    private static var activeViews: Set<ObjectIdentifier> = []
    private let archiver: CaptureDOMArchive
    private let captureRegion: RegionCapture

    public convenience init() {
        self.init(network: .live, pageFetch: CapturePageImageFetch.load, captureRegion: CaptureRegionSnapshot.take)
    }

    init(network: CaptureAssetNetwork, pageFetch: @escaping CaptureDOMArchive.PageFetch,
         captureRegion: @escaping RegionCapture = CaptureRegionSnapshot.take) {
        self.archiver = CaptureDOMArchive(network: network, pageFetch: pageFetch)
        self.captureRegion = captureRegion
    }

    public func serialize(_ webView: WKWebView, viewport: CaptureViewport) async throws -> SerializedView {
        try Task.checkCancellation()
        let identity = ObjectIdentifier(webView)
        guard Self.activeViews.insert(identity).inserted else {
            throw CaptureError.loadFailed("此网页正在抓取，请等待完成。")
        }
        defer { Self.activeViews.remove(identity) }
        do {
            _ = try await CaptureScript.run(webView, Self.prepareMarkers, world: CaptureScript.isolated)
            let result = try await serializePage(webView)
            _ = try await CaptureScript.run(webView, Self.restoreMarkers, world: CaptureScript.isolated)
            return result
        } catch {
            _ = try? await CaptureScript.run(webView, Self.restoreMarkers, world: CaptureScript.isolated)
            try Task.checkCancellation()
            if error is CaptureError || error is CancellationError { throw error }
            throw CaptureError.loadFailed("浏览器无法序列化当前页面。")
        }
    }

    private func serializePage(_ webView: WKWebView) async throws -> SerializedView {
        try Task.checkCancellation()
        let script = try CaptureScript.serializerSource() + "\n" + Self.collect
        let world: WKContentWorld = webView.configuration.defaultWebpagePreferences.allowsContentJavaScript ? .page : CaptureScript.isolated
        let json = try await CaptureScript.run(webView, script, world: world)
        try Task.checkCancellation()
        guard let json,
              let payload = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              var dom = payload["dom"] as? [String: Any], dom["root"] is [String: Any],
              let page = dom["page"] as? [String: Any], let width = page["width"] as? Double,
              let height = page["height"] as? Double, width.isFinite, height.isFinite, width > 0, height > 0 else {
            throw CaptureError.loadFailed("浏览器没有捕获到可用页面内容。")
        }
        var files = CaptureArchivedFiles()
        var warnings = dom["warnings"] as? [String] ?? []
        let missed = try await archiver.archiveImages(in: &dom, webView: webView, files: &files)
        if missed > 0 { warnings.append("\(missed) 个图片或背景无法归档，保留其他可编辑图层。") }
        var regions = dom["regions"] as? [[String: Any]] ?? []
        try await archiveRegions(&regions, webView: webView, files: &files, warnings: &warnings)
        dom["regions"] = regions
        if let root = dom["root"] as? [String: Any] {
            var backgrounds = CaptureBackgroundArchive()
            dom["root"] = try await backgrounds.archive(root, in: webView, files: &files)
            if backgrounds.missed > 0 { warnings.append("\(backgrounds.missed) 个复杂背景无法保留纹理，使用简化样式。") }
        }
        dom["warnings"] = warnings
        let bytes = try JSONSerialization.data(withJSONObject: dom, options: [.sortedKeys, .withoutEscapingSlashes])
        return SerializedView(dom: bytes, assets: files.assets,
                              title: payload["title"] as? String ?? "", headings: payload["headings"] as? [String] ?? [],
                              pageSize: CGSize(width: width, height: height), stats: dom["stats"] as? [String: Int] ?? [:],
                              fonts: dom["fonts"] as? [String] ?? [], warnings: warnings)
    }

    private func archiveRegions(_ regions: inout [[String: Any]], webView: WKWebView,
                                files: inout CaptureArchivedFiles, warnings: inout [String]) async throws {
        var missed = false
        for index in regions.indices.prefix(24) {
            try Task.checkCancellation()
            guard let region = CaptureSnapshotRegion(regions[index]) else { missed = true; break }
            if region.rect.width * region.rect.height > 4_500_000 { missed = true; continue }
            let png: Data
            do {
                png = try await captureRegion(webView, region)
            } catch {
                try Task.checkCancellation()
                if error is CancellationError { throw error }
                missed = true
                break
            }
            try Task.checkCancellation()
            guard !png.isEmpty, png.count <= CaptureArchiveImage.byteLimit else { missed = true; break }
            regions[index]["file"] = try files.add(CaptureArchiveImage(data: png, mime: "image/png", ext: "png"))
        }
        if missed { warnings.append("部分视频、画布或嵌入区域无法保留截图。") }
        if regions.count > 24 { warnings.append("动效区域已达到截图上限，文字和其他图层仍可编辑。") }
    }

    // 上游脚本以临时 DOM 属性定位截图区域。保存页面已有的同名属性，避免连续抓取误命中旧标记。
    private static let prepareMarkers = """
        const names = ['data-dw-region', 'data-dw-rotation'];
        const previous = [];
        globalThis.__labsCaptureMarkers = previous;
        for (const name of names) {
          for (const element of document.querySelectorAll(`[${name}]`)) {
            previous.push([element, name, element.getAttribute(name)]);
            element.removeAttribute(name);
          }
        }
        """

    private static let restoreMarkers = """
        const previous = globalThis.__labsCaptureMarkers;
        if (!previous) return;
        delete globalThis.__labsCaptureMarkers;
        for (const name of ['data-dw-region', 'data-dw-rotation']) {
          for (const element of document.querySelectorAll(`[${name}]`)) element.removeAttribute(name);
        }
        for (const [element, name, value] of previous) element.setAttribute(name, value);
        """

    private static let collect = """
        const title = document.title.trim();
        const headings = Array.from(document.querySelectorAll('h1,h2,h3'), e => e.textContent.trim())
          .filter(Boolean).slice(0, 32);
        const dom = document.body ? await serializeDOM({externalAssets: true, mode: 'absolute'}) : null;
        return JSON.stringify({ title, headings, dom });
        """
}
