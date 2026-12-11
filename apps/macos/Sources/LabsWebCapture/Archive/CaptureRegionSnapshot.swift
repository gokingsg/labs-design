import AppKit
import Foundation
import WebKit

struct CaptureSnapshotRegion {
    let index: Int
    let rect: CGRect
    let rotationAncestors: [Int]

    init?(_ data: [String: Any]) {
        guard let index = data["index"] as? Int, index >= 0,
              let rect = data["rect"] as? [String: Double], let x = rect["x"], let y = rect["y"],
              let w = rect["w"], let h = rect["h"], [x, y, w, h].allSatisfy(\.isFinite), w > 0, h > 0 else { return nil }
        self.index = index
        self.rect = CGRect(x: x, y: y, width: w, height: h)
        self.rotationAncestors = data["rotationAncestors"] as? [Int] ?? []
    }
}

@MainActor
enum CaptureRegionSnapshot {
    private struct Viewport: Decodable {
        var x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, pageWidth: CGFloat, pageHeight: CGFloat
    }

    static func take(_ webView: WKWebView, _ region: CaptureSnapshotRegion) async throws -> Data {
        let originalBackground = webView.underPageBackgroundColor
        // 部分 WebKit 版本提供背景绘制开关；没有该开关时仍使用公开的底色 API。
        let canSetBackground = webView.responds(to: NSSelectorFromString("_drawsBackground")) &&
            webView.responds(to: NSSelectorFromString("_setDrawsBackground:"))
        let drawsBackground = canSetBackground ? webView.value(forKey: "drawsBackground") as? Bool : nil
        if drawsBackground != nil { webView.setValue(false, forKey: "drawsBackground") }
        else { webView.underPageBackgroundColor = .clear }
        defer {
            if let drawsBackground { webView.setValue(drawsBackground, forKey: "drawsBackground") }
            else { webView.underPageBackgroundColor = originalBackground }
        }
        let world = CaptureScript.isolated
        do {
            let state = try await CaptureScript.run(webView, isolate, arguments: [
                "index": region.index, "rotationAncestors": region.rotationAncestors,
            ], world: world)
            let png = try await snapshot(webView, rect: region.rect, viewport: try viewport(state))
            _ = try await CaptureScript.run(webView, restore, world: world)
            return png
        } catch {
            _ = try? await CaptureScript.run(webView, restore, world: world)
            throw error
        }
    }

    private static func viewport(_ json: String?) throws -> Viewport {
        guard let json else { throw CaptureImageError.unavailable }
        return try JSONDecoder().decode(Viewport.self, from: Data(json.utf8))
    }

    private static func snapshot(_ webView: WKWebView, rect: CGRect, viewport initial: Viewport) async throws -> Data {
        // 不调整 WKWebView 尺寸，避免触发响应式重排；超出视口的区域滚动后分片拼接。
        let available = CGRect(x: 0, y: 0, width: initial.pageWidth, height: initial.pageHeight)
        let crop = CGRect(x: floor(max(0, rect.minX)), y: floor(max(0, rect.minY)),
                          width: ceil(rect.width), height: ceil(rect.height)).intersection(available)
        let stepX = floor(min(initial.width, webView.bounds.width))
        let stepY = floor(min(initial.height, webView.bounds.height))
        guard !crop.isNull, crop.width >= 1, crop.height >= 1, crop.width * crop.height <= 4_600_000,
              stepX >= 1, stepY >= 1,
              let context = CaptureArchiveImage.context(width: Int(crop.width), height: Int(crop.height)) else {
            throw CaptureImageError.unavailable
        }
        var current = initial
        for y in stride(from: crop.minY, to: crop.maxY, by: stepY) {
            for x in stride(from: crop.minX, to: crop.maxX, by: stepX) {
                try Task.checkCancellation()
                let tile = CGRect(x: x, y: y, width: min(stepX, crop.maxX - x), height: min(stepY, crop.maxY - y))
                func relativeTile() -> CGRect { tile.offsetBy(dx: -current.x, dy: -current.y) }
                if !webView.bounds.contains(relativeTile()) {
                    let json = try await CaptureScript.run(webView, scroll, arguments: ["x": x, "y": y], world: CaptureScript.isolated)
                    current = try viewport(json)
                }
                let local = relativeTile()
                guard webView.bounds.contains(local) else { throw CaptureImageError.unavailable }
                let options = WKSnapshotConfiguration()
                options.rect = local
                options.snapshotWidth = NSNumber(value: Double(local.width))
                options.afterScreenUpdates = true
                let image = try await takeTile(webView, options: options)
                guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                    throw CaptureImageError.unavailable
                }
                context.draw(cg, in: CGRect(x: x - crop.minX, y: crop.maxY - tile.maxY, width: tile.width, height: tile.height))
            }
        }
        guard let image = context.makeImage(), let png = CaptureArchiveImage.encodePNG(image) else {
            throw CaptureImageError.unavailable
        }
        return png
    }

    private static func takeTile(_ view: WKWebView, options: WKSnapshotConfiguration) async throws -> NSImage {
        let reply = TileReply()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                reply.continuation = continuation
                reply.timer = Task { @MainActor in
                    do { try await Task.sleep(for: .seconds(5)) } catch { return }
                    reply.finish(.failure(CaptureImageError.unavailable))
                }
                view.takeSnapshot(with: options) { image, error in
                    if let image { reply.finish(.success(image)) }
                    else { reply.finish(.failure(error ?? CaptureImageError.unavailable)) }
                }
            }
        } onCancel: {
            Task { @MainActor in reply.finish(.failure(CancellationError())) }
        }
    }

    @MainActor private final class TileReply {
        var continuation: CheckedContinuation<NSImage, Error>?
        var timer: Task<Void, Never>?

        func finish(_ result: Result<NSImage, Error>) {
            guard let continuation else { return }
            self.continuation = nil
            timer?.cancel()
            timer = nil
            continuation.resume(with: result)
        }
    }

    private static let viewportJS = """
        return JSON.stringify({ x: scrollX, y: scrollY, width: innerWidth, height: innerHeight,
          pageWidth: Math.max(innerWidth, document.documentElement.scrollWidth, document.body.scrollWidth),
          pageHeight: Math.max(innerHeight, document.documentElement.scrollHeight, document.body.scrollHeight) });
        """

    private static let isolate = """
        const target = document.querySelector(`[data-dw-region="${index}"]`);
        if (!target) return null;
        const saved = [];
        const state = { saved, style: null, x: scrollX, y: scrollY };
        globalThis.__labsCaptureIsolation = state;
        for (const element of document.querySelectorAll('*')) {
          if (!element.style) continue;
          saved.push([element, element.getAttribute('style')]);
          element.style.setProperty('transition', 'none', 'important');
          element.style.setProperty('visibility', element === target || target.contains(element) ? 'visible' : 'hidden', 'important');
        }
        for (const id of rotationAncestors) {
          const element = document.querySelector(`[data-dw-rotation="${id}"]`);
          if (!element) continue;
          element.style.setProperty('transform', 'matrix(1,0,0,1,0,0)', 'important');
          element.style.setProperty('rotate', 'none', 'important');
        }
        for (const element of [document.documentElement, document.body]) {
          element.style.setProperty('background', 'transparent', 'important');
          element.style.setProperty('scroll-snap-type', 'none', 'important');
          element.style.setProperty('scroll-behavior', 'auto', 'important');
        }
        const style = document.createElement('style');
        style.textContent = `html, body { background: transparent !important; }
          * { visibility: hidden !important; }
          [data-dw-region="${index}"], [data-dw-region="${index}"] * { visibility: visible !important; }`;
        state.style = style;
        document.head.appendChild(style);
        """ + "\n" + viewportJS

    private static let scroll = "window.scrollTo({left: x, top: y, behavior: 'instant'});\n" + viewportJS

    private static let restore = """
        const state = globalThis.__labsCaptureIsolation;
        if (!state) return;
        delete globalThis.__labsCaptureIsolation;
        state.style?.remove();
        for (const [element, original] of state.saved) {
          if (original === null) { element.getAttribute('style'); element.removeAttribute('style'); }
          else element.setAttribute('style', original);
        }
        window.scrollTo({ left: state.x, top: state.y, behavior: 'instant' });
        """
}
