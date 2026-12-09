import AppKit

/// 只截本窗口、命中已挂载节点体的事件；普通 AppKit 派发不变。
final class CanvasNodeGestureMonitor {
    private let token: Any?

    @MainActor init(canvas: GraphCanvasView) {
        token = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify]) { [weak canvas] event in
            guard let canvas, let window = canvas.window, event.window === window,
                  canvas.routeNodeGesture(event) else { return event }
            return nil
        }
    }

    deinit { if let token { NSEvent.removeMonitor(token) } }
}

extension GraphCanvasView {
    enum NodeGestureRoute: Equatable { case outsideBody, nativeScroll, canvas }

    func nodeGestureRoute(at point: CGPoint, type: NSEvent.EventType) -> NodeGestureRoute {
        guard !bodies.isEmpty, viewportVisibleRect.contains(point) else { return .outsideBody }
        let root = window?.contentView ?? self
        var view = root.hitTest(convert(point, to: root.superview))
        var overflow = false
        while let current = view, current !== self {
            if let host = current as? CanvasBodyHost, host.superview === self {
                return overflow ? .nativeScroll : .canvas
            }
            if type == .scrollWheel, let scroll = current as? NSScrollView, scroll.documentView != nil {
                let doc = scroll.contentView.documentRect, visible = scroll.documentVisibleRect
                let tolerance = GraphCanvasTheme.scrollOverflowTolerance
                // 可滚动性与当前位置无关：滚到头仍由节点内滚动区持有。
                overflow = overflow || doc.width - visible.width > tolerance || doc.height - visible.height > tolerance
            }
            view = current.superview
        }
        return .outsideBody
    }

    /// 须在正常派发之前决定归属；空 NSTextView 的 NSScrollView 也可能吞掉滚轮。
    func routeNodeGesture(_ event: NSEvent) -> Bool {
        guard nodeGestureRoute(at: point(for: event), type: event.type) == .canvas else { return false }
        if editGesture == nil {
            if event.type == .magnify { magnify(with: event) }
            else { scrollCanvas(with: event) }
        }
        return true
    }
}
