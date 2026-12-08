import AppKit
import LabsGraphCore

struct CanvasBadges {
    let statuses: [RunStatus: CanvasText]
    let bypass: CanvasText
    let unavailable: CanvasText

    init(theme: GraphCanvasTheme) {
        func text(_ label: String) -> CanvasText { CanvasText(label, size: theme.labelSize) }
        statuses = [.queued: text("排队中"), .running: text("运行中"), .done: text("已完成"),
                    .review: text("待确认"), .error: text("失败"), .skipped: text("已跳过")]
        bypass = text("已旁路")
        unavailable = text("未接入")
    }
}

struct CanvasGridTile {
    private let image: CGImage?
    private let rect: CGRect

    init(theme: GraphCanvasTheme) {
        let gap = theme.gridGap, radius = theme.gridDotRadius
        rect = CGRect(x: -gap / 2, y: -gap / 2, width: gap, height: gap)
        // 一格透明位图按最高常用背板密度 × 最大缩放准备；手势中只平铺，不重新栅格化上万颗点。
        guard gap.isFinite, gap > 0, radius.isFinite, radius > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { image = nil; return }
        let pixels = Int(min(ceil(gap * 4), 1024))
        guard let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            image = nil; return
        }
        let scale = CGFloat(pixels) / gap
        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(theme.gridColor.cgColor)
        ctx.fillEllipse(in: circle(CGPoint(x: gap / 2, y: gap / 2), radius: radius))
        image = ctx.makeImage()
    }

    func draw(in ctx: CGContext) {
        guard let image else { return }
        ctx.saveGState()
        ctx.interpolationQuality = .low
        // 永远以画布原点为网格相位，局部裁剪时不会重新对齐。
        ctx.draw(image, in: rect, byTiling: true)
        ctx.restoreGState()
    }
}

extension GraphCanvasView {
    /// `dirty` 使用视图坐标；裁剪必须涵盖背景和所有图层，否则局部刷新会留下旧描边。
    func render(_ dirty: CGRect, in ctx: CGContext) {
        let dirty = dirty.intersection(bounds)
        guard !dirty.isEmpty else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: dirty)
        ctx.setFillColor(theme.background.cgColor)
        ctx.fill(dirty)
        ctx.saveGState()
        let v = viewport
        ctx.translateBy(x: v.x, y: v.y)
        ctx.scaleBy(x: v.zoom, y: v.zoom)
        let canvasDirty = CGRect(origin: canvasPoint(fromView: dirty.origin),
                                 size: CGSize(width: dirty.width / v.zoom, height: dirty.height / v.zoom))
        gridTile.draw(in: ctx)

        ctx.setLineCap(.round)
        let edgeBleed = theme.edgeBleed
        for edge in scene.edges where edge.bounds.insetBy(dx: -edgeBleed, dy: -edgeBleed).intersects(canvasDirty) {
            let highlighted = selectedEdgeID == edge.id || hoveredItem == .edge(edge.id)
            ctx.setLineWidth(highlighted ? theme.highlightedEdgeLineWidth : theme.edgeLineWidth)
            ctx.setStrokeColor((highlighted ? theme.accent : theme.edge).cgColor)
            ctx.addPath(edge.path)
            ctx.strokePath()
        }
        for node in scene.nodes where node.paintBounds.intersects(canvasDirty) {
            drawNode(node, in: ctx)
        }
        ctx.restoreGState()
        if chromeOverlay == nil { drawInteraction(in: ctx) }
    }

    private func drawNode(_ node: CanvasNodeLayout, in ctx: CGContext) {
        let t = theme, rect = node.frame
        let unavailable = node.executor == .unavailable, bypass = node.node.data.bypass && !unavailable
        let selected = selectedNodeIDs.contains(node.id)
        let hovered: Bool
        switch hoveredItem {
        case .node(node.id): hovered = true
        case .port(let port): hovered = port.nodeID == node.id
        default: hovered = false
        }
        let status = runState[node.id] ?? .idle
        let fill = unavailable ? t.unavailableFill : bypass ? t.bypassFill : t.nodeFill
        let stroke = selected ? t.ink : hovered ? t.hoverStroke : bypass ? t.bypassStroke : t.nodeStroke
        ctx.setFillColor(fill.cgColor)
        ctx.addPath(node.outline)
        ctx.fillPath()
        ctx.setStrokeColor(stroke.cgColor)
        ctx.setLineWidth(selected ? t.selectedNodeLineWidth : t.nodeLineWidth)
        if bypass { ctx.setLineDash(phase: 0, lengths: t.bypassDash) }
        ctx.addPath(node.outline)
        ctx.strokePath()
        if bypass { ctx.setLineDash(phase: 0, lengths: []) }

        ctx.saveGState()
        ctx.addPath(node.outline)
        ctx.clip()
        let left = rect.minX + t.contentInset
        let titleY = rect.minY + t.headerTop + t.titleSize / 2
        let captionY = titleY + (t.titleSize + t.labelSize) / 2 + t.titleCaptionGap
        node.title.draw(in: ctx, x: left, centerY: titleY, color: t.ink)
        var drawsExecutor = true
        // 「未接入」本身就是执行方标签；优先用角标展示，窄节点才回退为普通标签。
        if let badge = badge(status: status, unavailable: unavailable, bypass: bypass) {
            let width = badge.text.width + 2 * t.badgePadding
            let x = rect.maxX - t.contentInset - width
            let height = t.labelSize + 2 * t.dividerWidth
            if unavailable ? x >= left : x >= left + node.executorLabel.width + t.badgePadding {
                let badgeRect = CGRect(x: x, y: captionY - height / 2, width: width, height: height)
                ctx.setFillColor(badge.fill.cgColor)
                ctx.addPath(CGPath(roundedRect: badgeRect, cornerWidth: t.badgeRadius, cornerHeight: t.badgeRadius, transform: nil))
                ctx.fillPath()
                badge.text.draw(in: ctx, x: x + t.badgePadding, centerY: captionY, color: badge.ink)
                drawsExecutor = !unavailable
            }
        }
        if drawsExecutor { node.executorLabel.draw(in: ctx, x: left, centerY: captionY, color: t.mutedInk) }

        if node.bodyFrame.height >= t.summarySize, bodies[node.id] == nil {
            let y = node.bodyFrame.minY - t.contentTop
            ctx.setFillColor(t.nodeStroke.cgColor)
            ctx.fill(CGRect(x: left, y: y, width: node.bodyFrame.width, height: t.dividerWidth))
            let opacity: CGFloat = unavailable ? t.unavailableOpacity : bypass ? t.bypassOpacity : 1
            node.summary.draw(in: ctx, x: left, centerY: node.bodyFrame.midY, color: t.mutedInk.withAlphaComponent(opacity))
        }
        for port in node.ports {
            let x = port.id.direction == .input ? left : rect.maxX - t.contentInset - port.label.width
            port.label.draw(in: ctx, x: x, centerY: port.center.y, color: t.mutedInk)
        }
        ctx.restoreGState()

        for port in node.ports {
            let hover = hoveredItem == .port(port.id)
            let radius = t.portRadius * (hover ? t.portHoverScale : 1)
            let connectable: Bool
            if case .wire(let wire) = editGesture { connectable = wire.highlights(port.id) }
            else { connectable = false }
            let point = port.center
            if connectable {
                ctx.setFillColor(t.connectionColor.cgColor)
                ctx.fillEllipse(in: circle(point, radius: t.portRadius + t.connectionHalo))
            }
            ctx.setFillColor((hover ? t.accent : t.portOutline).cgColor)
            ctx.fillEllipse(in: circle(point, radius: radius + t.nodeLineWidth / 2))
            ctx.setFillColor(fill.cgColor)
            ctx.fillEllipse(in: circle(point, radius: radius))
            let color = unavailable ? t.unavailablePort : (t.portColors[port.id.type] ?? t.unavailablePort)
            ctx.setFillColor(color.cgColor)
            ctx.fillEllipse(in: circle(point, radius: max(0, radius - t.portBorderWidth)))
        }
    }

    private func badge(status: RunStatus, unavailable: Bool, bypass: Bool) -> (text: CanvasText, fill: NSColor, ink: NSColor)? {
        let t = theme
        if unavailable { return (badges.unavailable, t.unavailableBadgeFill, t.unavailableBadgeInk) }
        if bypass { return (badges.bypass, t.badgeFill, t.ink) }
        guard let text = badges.statuses[status] else { return nil }
        switch status {
        case .running: return (text, t.runningFill, t.accent)
        case .done: return (text, t.doneFill, t.doneInk)
        case .review: return (text, t.reviewFill, t.reviewInk)
        case .error: return (text, t.errorFill, t.errorInk)
        default: return (text, t.badgeFill, t.mutedInk)
        }
    }
}

private func circle(_ center: CGPoint, radius: CGFloat) -> CGRect {
    CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
}
