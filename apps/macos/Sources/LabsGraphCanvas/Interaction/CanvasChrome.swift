import AppKit
import LabsGraphCore

struct CanvasMiniMap {
    let rect: CGRect
    let scale: CGFloat
    let origin: CGPoint

    init(rect: CGRect, domain: CGRect, padding: CGFloat) {
        self.rect = rect
        let area = rect.insetBy(dx: padding, dy: padding)
        scale = min(area.width / max(1, domain.width), area.height / max(1, domain.height))
        origin = CGPoint(x: area.midX - domain.midX * scale, y: area.midY - domain.midY * scale)
    }

    func project(_ rect: CGRect) -> CGRect {
        CGRect(x: origin.x + rect.minX * scale, y: origin.y + rect.minY * scale,
               width: rect.width * scale, height: rect.height * scale)
    }

    func canvasPoint(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - origin.x) / scale, y: (p.y - origin.y) / scale)
    }
}

enum CanvasZoomControl: Int, CaseIterable {
    case zoomIn, zoomOut, fit
}

struct CanvasChromeText {
    let emptyTitle: CanvasText
    let emptyDetail: CanvasText
    let controls: [CanvasText]

    init(theme: GraphCanvasTheme) {
        emptyTitle = CanvasText("画布还没有节点", size: theme.emptyTitleSize, weight: .semibold)
        emptyDetail = CanvasText("从左侧节点库添加节点，或选择一个模板开始", size: theme.emptyDetailSize)
        controls = [CanvasText("+", size: theme.zoomSymbolSize), CanvasText("−", size: theme.zoomSymbolSize),
                    CanvasText("适应", size: theme.labelSize)]
    }
}

extension GraphCanvasView {
    var visibleCanvasRect: CGRect {
        let visible = viewportVisibleRect
        return CGRect(origin: canvasPoint(fromView: visible.origin),
                      size: CGSize(width: visible.width / viewport.zoom, height: visible.height / viewport.zoom))
    }

    var minimap: CanvasMiniMap? {
        let t = theme, visible = viewportVisibleRect
        guard !scene.nodes.isEmpty, visible.height >= t.minimapMinimumViewHeight,
              visible.width >= t.minimapSize.width + 3 * t.widgetInset + CGFloat(CanvasZoomControl.allCases.count) * t.zoomButtonSize,
              min(t.minimapSize.width, t.minimapSize.height) > 2 * t.minimapPadding, t.minimapPadding >= 0 else { return nil }
        let rect = CGRect(x: visible.maxX - t.widgetInset - t.minimapSize.width,
                          y: visible.maxY - t.widgetInset - t.minimapSize.height,
                          width: t.minimapSize.width, height: t.minimapSize.height)
        return CanvasMiniMap(rect: rect, domain: scene.nodeBounds.union(visibleCanvasRect), padding: t.minimapPadding)
    }

    func controlRect(_ control: CanvasZoomControl) -> CGRect {
        let t = theme, visible = viewportVisibleRect, size = t.zoomButtonSize
        let groupWidth = CGFloat(CanvasZoomControl.allCases.count) * size
        guard visible.width >= groupWidth + 2 * t.widgetInset, visible.height >= size + 2 * t.widgetInset else { return .null }
        return CGRect(x: visible.minX + t.widgetInset + CGFloat(control.rawValue) * size,
                      y: visible.maxY - t.widgetInset - size, width: size, height: size)
    }

    func zoomControl(at point: CGPoint) -> CanvasZoomControl? {
        CanvasZoomControl.allCases.first { controlRect($0).contains(point) }
    }

    func performZoomControl(_ control: CanvasZoomControl) {
        switch control {
        case .zoomIn: setZoom(viewport.zoom * theme.zoomStep, anchor: nil)
        case .zoomOut: setZoom(viewport.zoom / theme.zoomStep, anchor: nil)
        case .fit: zoomToFit()
        }
    }

    func centerViewport(on point: CGPoint) {
        let visible = viewportVisibleRect
        setViewport(Viewport(x: visible.midX - point.x * viewport.zoom, y: visible.midY - point.y * viewport.zoom, zoom: viewport.zoom))
    }

    func drawInteraction(in ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: viewportVisibleRect)
        let t = theme
        ctx.setLineDash(phase: 0, lengths: [])
        switch editGesture {
        case .wire(let drag):
            ctx.saveGState()
            ctx.translateBy(x: viewport.x, y: viewport.y)
            ctx.scaleBy(x: viewport.zoom, y: viewport.zoom)
            ctx.setStrokeColor(t.connectionColor.cgColor)
            ctx.setLineWidth(t.connectionLineWidth / viewport.zoom)
            ctx.setLineDash(phase: 0, lengths: t.connectionDash.map { $0 / viewport.zoom })
            ctx.addPath(drag.path)
            ctx.strokePath()
            ctx.restoreGState()
        case .marquee(_, _, _, let rect):
            if let rect {
                let rect = viewRect(fromCanvas: rect)
                ctx.setFillColor(t.marqueeFill.cgColor)
                ctx.fill(rect)
                ctx.setStrokeColor(t.accent.cgColor)
                ctx.setLineWidth(t.marqueeLineWidth)
                ctx.stroke(rect)
            }
        case .move(_, _, let guides):
            ctx.setStrokeColor(t.guideColor.cgColor)
            ctx.setLineWidth(t.guideWidth)
            for guide in guides {
                var from = viewPoint(fromCanvas: guide.start), to = viewPoint(fromCanvas: guide.end)
                if from.x == to.x { from.y -= t.guideExtension; to.y += t.guideExtension }
                else { from.x -= t.guideExtension; to.x += t.guideExtension }
                ctx.move(to: from)
                ctx.addLine(to: to)
            }
            ctx.strokePath()
        default: break
        }
        for node in scene.nodes where selectedNodeIDs.contains(node.id) {
            let rect = resizeHandle(for: node)
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: t.resizeHandleRadius, cornerHeight: t.resizeHandleRadius, transform: nil))
            ctx.setFillColor(t.accent.cgColor)
            ctx.fillPath()
        }
        if scene.nodes.isEmpty {
            let visible = viewportVisibleRect, x = visible.midX, y = visible.midY
            chromeText.emptyTitle.draw(in: ctx, x: x - chromeText.emptyTitle.width / 2, centerY: y - t.emptyLineGap / 2, color: t.ink)
            chromeText.emptyDetail.draw(in: ctx, x: x - chromeText.emptyDetail.width / 2, centerY: y + t.emptyLineGap / 2, color: t.mutedInk)
        }
        if let map = activeMinimap ?? minimap {
            drawWidget(map.rect, in: ctx) {
                ctx.setFillColor(t.minimapNodeFill.cgColor)
                for node in scene.nodes { ctx.fill(map.project(node.frame)) }
                let viewport = map.project(visibleCanvasRect)
                ctx.setFillColor(t.minimapViewportFill.cgColor)
                ctx.fill(viewport)
                ctx.setLineWidth(t.widgetLineWidth)
                ctx.setStrokeColor(t.accent.cgColor)
                ctx.stroke(viewport)
            }
        }
        let controls = CanvasZoomControl.allCases
        let group = controls.reduce(CGRect.null) { $0.union(controlRect($1)) }
        if !group.isNull {
            drawWidget(group, in: ctx) {
                for control in controls {
                    let rect = controlRect(control), text = chromeText.controls[control.rawValue]
                    if control != .zoomIn {
                        ctx.setFillColor(t.nodeStroke.cgColor)
                        ctx.fill(CGRect(x: rect.minX, y: rect.minY, width: t.widgetLineWidth, height: rect.height))
                    }
                    let enabled = control == .fit || (control == .zoomIn ? viewport.zoom < Self.zoomRange.upperBound : viewport.zoom > Self.zoomRange.lowerBound)
                    // 「+」「−」按字形实际轮廓居中（行高居中会偏，用户反馈 2026-12-10）；「适应」是文字，照常按行居中。
                    if control == .fit {
                        text.draw(in: ctx, x: rect.midX - text.width / 2, centerY: rect.midY, color: enabled ? t.ink : t.mutedInk)
                    } else {
                        text.drawCentered(in: ctx, at: CGPoint(x: rect.midX, y: rect.midY), color: enabled ? t.ink : t.mutedInk)
                    }
                }
            }
        }
    }

    private func drawWidget(_ rect: CGRect, in ctx: CGContext, content: () -> Void) {
        let path = CGPath(roundedRect: rect, cornerWidth: theme.widgetRadius, cornerHeight: theme.widgetRadius, transform: nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.setFillColor(theme.nodeFill.cgColor)
        ctx.fill(rect)
        content()
        ctx.restoreGState()
        ctx.addPath(path)
        ctx.setStrokeColor(theme.nodeStroke.cgColor)
        ctx.setLineWidth(theme.widgetLineWidth)
        ctx.strokePath()
    }
}

/// 节点表单位于画布之上时，交互装饰仍须再叠一层；它本身不接收点击。
final class CanvasChromeOverlay: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func draw(_ dirtyRect: NSRect) {
        guard let canvas = superview as? GraphCanvasView, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.translateBy(x: -frame.minX, y: -frame.minY)
        canvas.drawInteraction(in: ctx)
        ctx.restoreGState()
    }
}
