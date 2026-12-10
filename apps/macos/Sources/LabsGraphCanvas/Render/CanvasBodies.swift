import AppKit
import QuartzCore

/// 独立容器把 AppKit 节点体保持在画布坐标尺寸中，避免缩放时重新排列表单控件。
final class CanvasBodyHost: NSView {
    let body: NSView
    var acceptsInput = true
    var stackIndex = -1 // 离屏快照放在可见宿主之下。
    private var occlusion: CGPath?
    override var isFlipped: Bool { true }

    init(body: NSView) {
        self.body = body
        super.init(frame: .zero)
        clipsToBounds = true
        // 尺寸先变、内容后到时（节点高度随运行结果改变），旧内容按原尺寸贴左上角，不被拉伸（用户实测 2026-12-09）。
        layerContentsPlacement = .topLeft
        body.layerContentsPlacement = .topLeft
        addSubview(body)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// 自行缩放的节点体（CanvasScaledBody）用视图坐标；其它节点体用画布坐标，由边界缩放。
    private var scale: CGFloat = 1

    func place(in rect: CGRect, canvasSize: CGSize) {
        if frame != rect { frame = rect }
        if let scaled = body as? CanvasScaledBody {
            let next = canvasSize.width > 0 ? rect.width / canvasSize.width : 1
            if bounds.size != rect.size { setBoundsSize(rect.size) }
            if body.frame != bounds { body.frame = bounds }
            scaled.canvasLayout(size: canvasSize, scale: next)
            if next != scale { scale = next; applyOcclusion() }
        } else if bounds.size != canvasSize {
            setBoundsSize(canvasSize)
        }
        if body.frame != bounds { body.frame = bounds }
        if let mask = layer?.mask, mask.frame != bounds {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            mask.frame = bounds
            CATransaction.commit()
        }
    }

    /// 遮挡区域按画布坐标给出（相对节点体左上角）。
    func setOcclusion(_ path: CGPath?) {
        occlusion = path
        applyOcclusion()
    }

    private var displayedOcclusion: CGPath? {
        guard let occlusion else { return nil }
        guard scale != 1 else { return occlusion }
        var transform = CGAffineTransform(scaleX: scale, y: scale)
        return occlusion.copy(using: &transform)
    }

    private func applyOcclusion() {
        guard let path = displayedOcclusion else { layer?.mask = nil; return }
        wantsLayer = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let mask = CAShapeLayer()
        mask.frame = bounds
        mask.path = path
        layer?.mask = mask
        CATransaction.commit()
    }

    /// 诊断：点击落在节点体范围却由画布接住时，记下宿主当时的状态（用户反馈 2026-12-10，点击偶发无反应）。
    func diagnose(_ point: NSPoint) -> String {
        let local = convert(point, from: superview)
        let occluded = displayedOcclusion.map { !$0.contains(local) } ?? false
        let inner = super.hitTest(point).map { "\(type(of: $0))" } ?? "nil"
        return "acceptsInput=\(acceptsInput) occluded=\(occluded) inner=\(inner) frame=\(frame) bounds=\(bounds.size) body=\(body.frame.size)"
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard acceptsInput, displayedOcclusion?.contains(convert(point, from: superview)) != false else { return nil }
        // 节点体的空白区域仍应选中节点，不吞掉画布的鼠标事件。
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
}

extension GraphCanvasView {
    /// 由节点体提供方在外部数据变化时调用；只请求当前可见的节点。
    public func reloadBodyViews() {
        for id in Array(requestedBodies) { removeBody(for: id) }
        updateBodyViews()
    }

    func removeBody(for id: String) {
        requestedBodies.remove(id)
        if let old = bodies.removeValue(forKey: id) {
            old.removeFromSuperview()
            invalidate(item: .node(id))
        }
    }

    func updateBodyViews(geometryChanged: Bool = false, stackingChanged: Bool = false) {
        defer { updateChromeOverlay() }
        let visible = viewportVisibleRect
        // 任何缩放下节点体都挂载、可操作（用户决定 2026-12-10）：原先 50% 以下换成静态截图，
        // 截图看起来和真节点一样却点不动，被当成点击无反应。
        guard delegate != nil, !visible.isEmpty else {
            for id in Array(requestedBodies) { removeBody(for: id) }
            return
        }
        let visibleOnCanvas = CGRect(origin: canvasPoint(fromView: visible.origin),
                                     size: CGSize(width: visible.width / viewport.zoom, height: visible.height / viewport.zoom))
        let eligible = scene.paintOrder.enumerated().filter {
            !$0.element.frame.intersection(visibleOnCanvas).isEmpty && !$0.element.bodyFrame.isEmpty
        }
        let ids = Set(eligible.map { $0.element.id })
        for id in requestedBodies.subtracting(ids) { removeBody(for: id) }
        var needsRestack = stackingChanged
        for (index, node) in eligible {
            var mounted = false
            if requestedBodies.insert(node.id).inserted, let body = delegate?.canvas(self, bodyViewFor: node.node) {
                let host = CanvasBodyHost(body: body)
                bodies[node.id] = host
                addSubview(host, positioned: chromeOverlay == nil ? .above : .below, relativeTo: chromeOverlay)
                invalidate(item: .node(node.id))
                mounted = true
                needsRestack = true
            }
            guard let host = bodies[node.id] else { continue }
            host.stackIndex = index
            host.place(in: viewRect(fromCanvas: node.bodyFrame), canvasSize: node.bodyFrame.size)
            let unavailable = node.executor == .unavailable, bypass = node.node.data.bypass
            host.acceptsInput = !unavailable && !bypass
            host.alphaValue = unavailable ? theme.unavailableOpacity : bypass ? theme.bypassOpacity : 1
            if mounted || geometryChanged { updateOcclusion(of: host, nodeIndex: index, body: node.bodyFrame) }
        }
        if needsRestack, bodies.count > 1 {
            // 原地移动现有宿主，不重新挂载，也不打断焦点和输入法。
            sortSubviews({ lhs, rhs, _ in
                func rank(_ view: NSView) -> Int {
                    if view is CanvasChromeOverlay { return .max }
                    return (view as? CanvasBodyHost)?.stackIndex ?? -1
                }
                let a = rank(lhs), b = rank(rhs)
                return a == b ? .orderedSame : a < b ? .orderedAscending : .orderedDescending
            }, context: nil)
        }
    }

    private func updateChromeOverlay() {
        if bodies.isEmpty {
            if let chromeOverlay {
                chromeOverlay.removeFromSuperview()
                self.chromeOverlay = nil
                needsDisplay = true
            }
        } else {
            let overlay = chromeOverlay ?? CanvasChromeOverlay(frame: bounds)
            if chromeOverlay == nil {
                chromeOverlay = overlay
                addSubview(overlay, positioned: .above, relativeTo: nil)
                needsDisplay = true
            }
            if overlay.frame != bounds { overlay.frame = bounds }
            overlay.needsDisplay = true
        }
    }

    private func updateOcclusion(of host: CanvasBodyHost, nodeIndex: Int, body: CGRect) {
        // 子视图总在自绘画布之后合成，只在几何改变时裁掉更上层节点覆盖的区域。
        var visible: CGPath?
        func cut(_ frame: CGRect) {
            let overlap = body.intersection(frame)
            guard !overlap.isEmpty else { return }
            let region = visible ?? CGPath(rect: CGRect(origin: .zero, size: body.size), transform: nil)
            visible = region.subtracting(CGPath(rect: overlap.offsetBy(dx: -body.minX, dy: -body.minY), transform: nil))
        }
        for node in scene.paintOrder.suffix(from: nodeIndex + 1) where body.intersects(node.paintBounds) {
            cut(node.frame)
            // paintBounds 只做粗筛；不因外侧标签而挖掉标签之间的大块可编辑区域。
            for port in node.ports {
                cut(port.hitFrame(radius: theme.portHitRadius))
                cut(port.labelFrame)
            }
        }
        host.setOcclusion(visible)
    }
}
