import AppKit
import LabsGraphCore

struct CanvasBadges {
    let statuses: [RunStatus: CanvasText]
    let bypass: CanvasText
    let required: CanvasText
    let icons: [String: CGImage]

    init(theme: GraphCanvasTheme) {
        func text(_ label: String) -> CanvasText { CanvasText(label, size: theme.labelSize) }
        statuses = [.queued: text("排队中"), .running: text("运行中"), .done: text("已完成"),
                    .error: text("失败"), .skipped: text("已跳过")]
        bypass = text("已跳过")
        required = CanvasText("＊", size: theme.portRequiredSize, weight: .semibold)
        let names = ["text.alignleft", "photo", "arrow.up.right.square", "paintpalette", "square.stack", "sparkles", "ellipsis"]
        icons = Dictionary(uniqueKeysWithValues: names.compactMap { name in
            let size = CGSize(width: theme.titleIconSize, height: theme.titleIconSize)
            guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: theme.titleSize, weight: .medium)) else { return nil }
            let image = NSImage(size: size, flipped: false) { rect in
                symbol.draw(in: CGRect(x: rect.midX - symbol.size.width / 2, y: rect.midY - symbol.size.height / 2,
                                       width: symbol.size.width, height: symbol.size.height))
                theme.ink.setFill()
                rect.fill(using: .sourceAtop)
                return true
            }
            return image.cgImage(forProposedRect: nil, context: nil, hints: nil).map { (name, $0) }
        })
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
            let selected = selectedEdgeID == edge.id
            let highlighted = selected || hoveredItem == .edge(edge.id)
            let color = edge.typeError != nil ? theme.errorInk : highlighted ? theme.accent : theme.edge
            ctx.setLineWidth(selected ? theme.highlightedEdgeLineWidth : theme.edgeLineWidth)
            ctx.setStrokeColor(color.withAlphaComponent(selected ? 1 : theme.edgeOpacity).cgColor)
            ctx.addPath(edge.path)
            ctx.strokePath()
        }
        for node in scene.paintOrder where node.paintBounds.intersects(canvasDirty) {
            drawNode(node, in: ctx)
        }
        ctx.restoreGState()
        if chromeOverlay == nil { drawInteraction(in: ctx) }
    }

    private func drawNode(_ node: CanvasNodeLayout, in ctx: CGContext) {
        let t = theme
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
        let left = node.bodyFrame.minX
        let titleY = node.menuFrame.midY
        drawSymbol(node.icon, x: left, centerY: titleY, in: ctx)
        drawSymbol("ellipsis", x: node.menuFrame.minX, centerY: titleY, in: ctx)
        let titleX = left + t.titleIconSize + t.headerGap
        let end = node.menuFrame.minX - t.headerGap
        let labelY = titleY + t.headerCaptionOffset
        node.title.draw(in: ctx, x: titleX, centerY: titleY - t.headerCaptionOffset, color: t.ink)
        let executorWidth = node.executorLabel.width + 2 * t.badgePadding
        if titleX + executorWidth <= end {
            drawBadge(node.executorLabel, x: titleX, y: labelY, fill: unavailable ? t.unavailableBadgeFill : t.badgeFill,
                      ink: unavailable ? t.unavailableBadgeInk : t.mutedInk, in: ctx)
            let stateX = titleX + executorWidth + t.headerGap
            if let state = badge(status: status, bypass: bypass), stateX + state.text.width + 2 * t.badgePadding <= end {
                drawBadge(state.text, x: stateX, y: labelY, fill: state.fill, ink: state.ink, in: ctx)
            }
        }

        if bodies[node.id] == nil {
            let opacity: CGFloat = unavailable ? t.unavailableOpacity : bypass ? t.bypassOpacity : 1
            if let image = bodySnapshots[node.id] {
                // 画布坐标 y 向下，CGImage 按 y 向上绘制，先翻转。
                ctx.saveGState()
                ctx.setAlpha(opacity)
                ctx.interpolationQuality = .high
                // 按快照自身比例贴顶绘制并裁到节点体内：尺寸已变、新快照未到时不拉伸变形。
                let height = image.width > 0 ? node.bodyFrame.width * CGFloat(image.height) / CGFloat(image.width) : node.bodyFrame.height
                ctx.clip(to: node.bodyFrame)
                ctx.translateBy(x: node.bodyFrame.minX, y: node.bodyFrame.minY + height)
                ctx.scaleBy(x: 1, y: -1)
                ctx.draw(image, in: CGRect(origin: .zero, size: CGSize(width: node.bodyFrame.width, height: height)))
                ctx.restoreGState()
            } else if requestedBodies.contains(node.id) || delegate == nil, node.bodyFrame.height >= t.summarySize {
                // 已请求但宿主没给节点体（如未接入）、或没有宿主时才显示定义说明；不再加「占位」字样。
                node.summary.draw(in: ctx, x: left, centerY: node.bodyFrame.midY, color: t.mutedInk.withAlphaComponent(opacity))
            }
        }
        ctx.restoreGState()

        let labelOrder = CanvasPortLabelReveal.order(of: node)
        let labelNow = CACurrentMediaTime(), still = reduceMotion
        for port in node.ports {
            let point = port.center, radius = t.portRadius
            let hover = hoveredItem == .port(port.id)
            var connectable = false, snapped = false
            if case .wire(let wire) = editGesture {
                connectable = wire.highlights(port.id)
                snapped = wire.snappedPort == port.id
            }
            let typeColor = t.portColors[port.id.type] ?? t.unavailablePort
            let error = port.state.typeError != nil
            let color = error ? t.errorInk : unavailable ? t.unavailablePort : typeColor
            // 有连线时只把节点内侧的轮廓挖空，让外侧走线直接进入可见圆环。
            let plate = port.hitFrame(radius: t.portHitRadius)
            ctx.saveGState()
            if port.state.count > 0 {
                let x = port.id.direction == .input ? point.x : plate.minX
                ctx.clip(to: CGRect(x: x, y: plate.minY, width: t.portHitRadius, height: plate.height))
            }
            ctx.setFillColor(t.background.cgColor)
            ctx.fillEllipse(in: plate)
            ctx.restoreGState()
            if error || connectable || hover || snapped {
                let halo = snapped ? t.accent : error ? t.errorInk.withAlphaComponent(t.portErrorOpacity) : (hover ? t.accent : t.connectionColor)
                ctx.setFillColor(halo.cgColor)
                ctx.fillEllipse(in: circle(point, radius: radius + (error ? t.portErrorHalo : t.connectionHalo)))
            }
            ctx.setFillColor(color.cgColor)
            ctx.fillEllipse(in: circle(point, radius: radius))
            if port.isRequired {
                badges.required.drawCentered(in: ctx, at: point, color: t.nodeFill)
            } else if !port.isFilled {
                ctx.setFillColor(t.background.cgColor)
                ctx.fillEllipse(in: circle(point, radius: max(0, radius - t.portBorderWidth)))
            }
            let look = portLabels.appearance(node: node.id, rank: labelOrder[CanvasPortLabelReveal.key(port.id)] ?? 0, now: labelNow, theme: t, reduceMotion: still)
            if look.alpha > 0 {
                port.label.draw(in: ctx, x: port.labelFrame.minX, centerY: port.labelFrame.midY - (1 - look.progress) * t.portLabelDrop,
                                color: typeColor.withAlphaComponent(typeColor.alphaComponent * look.alpha))
            }
        }
    }

    private func drawSymbol(_ name: String, x: CGFloat, centerY: CGFloat, in ctx: CGContext) {
        guard let image = badges.icons[name] else { return }
        let size = theme.titleIconSize
        ctx.saveGState()
        ctx.translateBy(x: x, y: centerY + size / 2)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        ctx.restoreGState()
    }

    private func drawBadge(_ text: CanvasText, x: CGFloat, y: CGFloat, fill: NSColor, ink: NSColor, in ctx: CGContext) {
        let t = theme
        let height = t.labelSize + t.badgePadding
        let rect = CGRect(x: x, y: y - height / 2, width: text.width + 2 * t.badgePadding, height: height)
        ctx.setFillColor(fill.cgColor)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: t.badgeRadius, cornerHeight: t.badgeRadius, transform: nil))
        ctx.fillPath()
        text.draw(in: ctx, x: x + t.badgePadding, centerY: y, color: ink)
    }

    private func badge(status: RunStatus, bypass: Bool) -> (text: CanvasText, fill: NSColor, ink: NSColor)? {
        let t = theme
        if status == .idle && bypass { return (badges.bypass, t.badgeFill, t.ink) }
        guard let text = badges.statuses[status] else { return nil }
        switch status {
        case .running: return (text, t.runningFill, t.accent)
        case .done: return (text, t.doneFill, t.doneInk)
        case .error: return (text, t.errorFill, t.errorInk)
        default: return (text, t.badgeFill, t.mutedInk)
        }
    }
}

private func circle(_ center: CGPoint, radius: CGFloat) -> CGRect {
    CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
}
