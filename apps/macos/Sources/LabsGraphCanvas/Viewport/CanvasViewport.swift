import AppKit
import LabsGraphCore

extension GraphCanvasView {
    static func normalizedViewport(_ value: Viewport) -> Viewport {
        Viewport(x: value.x.isFinite ? value.x : 0, y: value.y.isFinite ? value.y : 0,
                 zoom: value.zoom.isFinite ? min(max(value.zoom, zoomRange.lowerBound), zoomRange.upperBound) : 1)
    }

    static func normalizedDocument(_ document: GraphDocument) -> GraphDocument {
        guard let viewport = document.viewport else { return document }
        var result = document
        result.viewport = normalizedViewport(viewport)
        return result
    }

    public func viewPoint(fromCanvas point: CGPoint) -> CGPoint {
        let v = viewport
        return CGPoint(x: point.x * v.zoom + v.x, y: point.y * v.zoom + v.y)
    }

    public func canvasPoint(fromView point: CGPoint) -> CGPoint {
        let v = viewport
        return CGPoint(x: (point.x - v.x) / v.zoom, y: (point.y - v.y) / v.zoom)
    }

    func viewRect(fromCanvas rect: CGRect) -> CGRect {
        CGRect(origin: viewPoint(fromCanvas: rect.origin), size: CGSize(width: rect.width * viewport.zoom, height: rect.height * viewport.zoom))
    }

    /// 按视图坐标中的位移平移；正值把内容向右、向下移动。
    public func pan(by delta: CGPoint) {
        guard delta.x.isFinite, delta.y.isFinite else { return }
        let v = viewport
        setViewport(Viewport(x: v.x + delta.x, y: v.y + delta.y, zoom: v.zoom))
    }

    /// 设定缩放；anchor（视图坐标）在缩放前后保持不动，缺省为视图中心。
    public func setZoom(_ value: CGFloat, anchor: CGPoint?) {
        guard !value.isNaN else { return }
        let zoom = min(max(value, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        guard zoom != viewport.zoom else { return }
        let anchor = anchor ?? CGPoint(x: bounds.midX, y: bounds.midY)
        guard anchor.x.isFinite, anchor.y.isFinite else { return }
        let fixed = canvasPoint(fromView: anchor)
        setViewport(Viewport(x: anchor.x - fixed.x * zoom, y: anchor.y - fixed.y * zoom, zoom: zoom))
    }

    /// 把所有节点放进视图，四周留 10% 边距；没有节点时回到原点、100%。
    public func zoomToFit() {
        let box = scene.nodeBounds
        guard !box.isNull, bounds.width > 0, bounds.height > 0 else {
            setViewport(Viewport()); return
        }
        let usable = CGSize(width: bounds.width * (1 - 2 * Self.fitPadding), height: bounds.height * (1 - 2 * Self.fitPadding))
        let raw = min(usable.width / max(box.width, 1), usable.height / max(box.height, 1))
        let zoom = min(max(raw, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        setViewport(Viewport(x: bounds.midX - box.midX * zoom, y: bounds.midY - box.midY * zoom, zoom: zoom))
    }

    func point(for event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    func zoom(byMagnification delta: CGFloat, anchor: CGPoint) {
        setZoom(viewport.zoom * (1 + delta), anchor: anchor)
    }

    func scrollCanvas(with event: NSEvent) {
        let point = point(for: event)
        hoverPoint = point
        let gesture = event.hasPreciseScrollingDeltas && (!event.phase.isEmpty || !event.momentumPhase.isEmpty)
        if gesture && event.modifierFlags.intersection([.command, .control]).isEmpty {
            pan(by: CGPoint(x: event.scrollingDeltaX, y: event.scrollingDeltaY))
        } else {
            zoomForScrollWheel(event, anchor: point)
        }
        refreshHover()
    }

    func zoomForScrollWheel(_ event: NSEvent, anchor: CGPoint) {
        guard event.scrollingDeltaY != 0 else { return }
        // 连续滚动与离散滚轮分别使用点量与刻度量，保持指数缩放。
        let sensitivity: CGFloat = event.hasPreciseScrollingDeltas ? 0.002 : 0.12
        setZoom(viewport.zoom * exp(event.scrollingDeltaY * sensitivity), anchor: anchor)
    }
}
