import AppKit
import LabsGraphCore

// docs/19 §3.5 画布契约（PC00）。PC02 负责绘制、视口与命中，PC03 负责编辑交互。
// 本文件只给出可运行的最小实现：画背景与节点外框，支持缩放与适应视窗。

public protocol GraphCanvasDelegate: AnyObject {
    /// 所有修改都经命令，便于撤销（GraphEditor，PC01）。
    func canvas(_ view: GraphCanvasView, apply command: GraphCommand)
    func canvas(_ view: GraphCanvasView, selectionChanged ids: Set<String>)
    /// 节点体由 PC07 提供；返回 nil 时画布显示占位摘要。
    func canvas(_ view: GraphCanvasView, bodyViewFor node: GraphNode) -> NSView?
    /// 视口变化不进撤销栈，但要写回草稿（与网页版一致）。
    func canvas(_ view: GraphCanvasView, viewportChanged viewport: Viewport)
}

extension GraphCanvasDelegate {
    public func canvas(_ view: GraphCanvasView, selectionChanged ids: Set<String>) {}
    public func canvas(_ view: GraphCanvasView, bodyViewFor node: GraphNode) -> NSView? { nil }
    public func canvas(_ view: GraphCanvasView, viewportChanged viewport: Viewport) {}
}

/// 画布配色与尺寸。画布 target 不能引用应用壳里的 LabsTokens，
/// 由 LabsDesign 在创建画布时按令牌注入（PC06）；默认值只用系统语义色。
public struct GraphCanvasTheme {
    public var background: NSColor
    public var nodeFill: NSColor
    public var nodeStroke: NSColor
    public var nodeCornerRadius: CGFloat
    public var placeholderHeight: CGFloat

    public init(background: NSColor = .windowBackgroundColor, nodeFill: NSColor = .controlBackgroundColor,
                nodeStroke: NSColor = .separatorColor, nodeCornerRadius: CGFloat = 8, placeholderHeight: CGFloat = 120) {
        self.background = background; self.nodeFill = nodeFill; self.nodeStroke = nodeStroke
        self.nodeCornerRadius = nodeCornerRadius; self.placeholderHeight = placeholderHeight
    }
}

public final class GraphCanvasView: NSView {
    /// 与网页版 ReactFlow 的 minZoom / maxZoom 一致。
    public static let zoomRange: ClosedRange<CGFloat> = 0.25...2
    public static let fitPadding: CGFloat = 0.1

    public var document: GraphDocument { didSet { needsDisplay = true } }
    public weak var delegate: GraphCanvasDelegate?
    public var registry: NodeRegistry { didSet { needsDisplay = true } }
    public var runState: [String: RunStatus] = [:] { didSet { needsDisplay = true } }
    public var theme: GraphCanvasTheme { didSet { needsDisplay = true } }

    public init(document: GraphDocument = GraphDocument(), registry: NodeRegistry, theme: GraphCanvasTheme = GraphCanvasTheme()) {
        self.document = document
        self.registry = registry
        self.theme = theme
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    public override var isFlipped: Bool { true }   // 与网页坐标一致：y 向下

    public var viewport: Viewport { document.viewport ?? Viewport() }

    private func setViewport(_ value: Viewport) {
        document.viewport = value
        delegate?.canvas(self, viewportChanged: value)
    }

    /// 节点在画布坐标中的外框：宽取 width → style.width → 定义默认宽；高取 height → style.height → 占位高。
    public func frame(of node: GraphNode) -> CGRect {
        let width = node.width ?? node.style?.width ?? registry.definition(node.data.defId)?.defaultWidth ?? 208
        let height = node.height ?? node.style?.height ?? Double(theme.placeholderHeight)
        return CGRect(x: node.position.x, y: node.position.y, width: width, height: height)
    }

    public func viewPoint(fromCanvas point: CGPoint) -> CGPoint {
        let v = viewport
        return CGPoint(x: point.x * v.zoom + v.x, y: point.y * v.zoom + v.y)
    }

    public func canvasPoint(fromView point: CGPoint) -> CGPoint {
        let v = viewport
        return CGPoint(x: (point.x - v.x) / v.zoom, y: (point.y - v.y) / v.zoom)
    }

    /// 设定缩放；anchor（视图坐标）在缩放前后保持不动，缺省为视图中心。
    public func setZoom(_ value: CGFloat, anchor: CGPoint?) {
        let zoom = min(max(value, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        let anchor = anchor ?? CGPoint(x: bounds.midX, y: bounds.midY)
        let fixed = canvasPoint(fromView: anchor)
        setViewport(Viewport(x: anchor.x - fixed.x * zoom, y: anchor.y - fixed.y * zoom, zoom: zoom))
        needsDisplay = true
    }

    /// 把所有节点放进视图，四周留 10% 边距；没有节点时回到原点、100%。
    public func zoomToFit() {
        let frames = document.nodes.map(frame(of:))
        guard let first = frames.first, bounds.width > 0, bounds.height > 0 else {
            setViewport(Viewport()); needsDisplay = true; return
        }
        let box = frames.dropFirst().reduce(first) { $0.union($1) }
        let usable = CGSize(width: bounds.width * (1 - 2 * Self.fitPadding), height: bounds.height * (1 - 2 * Self.fitPadding))
        let raw = min(usable.width / max(box.width, 1), usable.height / max(box.height, 1))
        let zoom = min(max(raw, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        setViewport(Viewport(x: bounds.midX - box.midX * zoom, y: bounds.midY - box.midY * zoom, zoom: zoom))
        needsDisplay = true
    }

    public override func draw(_ dirtyRect: NSRect) {
        theme.background.setFill()
        dirtyRect.fill()
        let zoom = viewport.zoom
        for node in document.nodes {
            let rect = frame(of: node)
            let origin = viewPoint(fromCanvas: rect.origin)
            let shape = NSRect(x: origin.x, y: origin.y, width: rect.width * zoom, height: rect.height * zoom)
            guard shape.intersects(dirtyRect) else { continue }
            let path = NSBezierPath(roundedRect: shape, xRadius: theme.nodeCornerRadius * zoom, yRadius: theme.nodeCornerRadius * zoom)
            theme.nodeFill.setFill(); path.fill()
            theme.nodeStroke.setStroke(); path.lineWidth = 1; path.stroke()
        }
    }
}
