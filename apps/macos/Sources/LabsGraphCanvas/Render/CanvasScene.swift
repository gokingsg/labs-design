import AppKit
import CoreText
import LabsGraphCore

struct CanvasText {
    private let line: CTLine
    let width: CGFloat
    private let ascent: CGFloat
    private let descent: CGFloat

    init(_ value: String, size: CGFloat, weight: NSFont.Weight = .regular, limit: CGFloat? = nil) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: weight),
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
        ]
        func makeLine(_ string: String) -> CTLine {
            CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
        }
        let raw = makeLine(value)
        if let limit, CTLineGetTypographicBounds(raw, nil, nil, nil) > limit {
            line = CTLineCreateTruncatedLine(raw, Double(max(0, limit)), .end, makeLine("…")) ?? makeLine("")
        } else {
            line = raw
        }
        var a: CGFloat = 0, d: CGFloat = 0
        width = CTLineGetTypographicBounds(line, &a, &d, nil)
        ascent = a
        descent = d
    }

    func draw(in context: CGContext, x: CGFloat, centerY: CGFloat, color: NSColor) {
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: x, y: centerY + (ascent - descent) / 2)
        context.setFillColor(color.cgColor)
        CTLineDraw(line, context)
    }
}

struct CanvasPortLayout {
    let id: GraphCanvasPort
    let center: CGPoint
    let label: CanvasText
}

struct CanvasNodeLayout {
    let node: GraphNode
    let frame: CGRect
    let outline: CGPath
    let paintBounds: CGRect
    let executor: Executor
    let title: CanvasText
    let executorLabel: CanvasText
    let summary: CanvasText
    let bodyFrame: CGRect
    let ports: [CanvasPortLayout]
    var id: String { node.id }

    init(node: GraphNode, frame: CGRect, definition: NodeDefinition?, theme: GraphCanvasTheme) {
        self.node = node
        self.frame = frame
        let radius = max(0, min(theme.nodeCornerRadius, frame.width / 2, frame.height / 2))
        outline = CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
        paintBounds = frame.insetBy(dx: -theme.nodeBleed, dy: -theme.nodeBleed)
        let executor = definition?.executor ?? .unavailable
        self.executor = executor
        let contentWidth = max(0, frame.width - 2 * theme.contentInset)
        let summaryText = definition?.summary ?? ""
        title = CanvasText(definition?.title ?? "未知节点 · \(node.data.defId)", size: theme.titleSize, weight: .semibold, limit: contentWidth)
        let label: String
        switch executor {
        case .alpha: label = "Alpha"
        case .local: label = "本地"
        case .unavailable: label = "未接入"
        }
        executorLabel = CanvasText(label, size: theme.labelSize, limit: contentWidth)
        summary = CanvasText(summaryText.isEmpty ? "节点体占位" : "占位 · \(summaryText)", size: theme.summarySize, limit: contentWidth)

        let inputs = definition?.inputs ?? [], outputs = definition?.outputs ?? []
        let rows = max(inputs.count, outputs.count)
        let headerBottom = frame.minY + min(frame.height, theme.headerHeight)
        let footerBottom = max(headerBottom, frame.maxY - theme.footerInset)
        // 极矮节点优先留出端口空间，摘要可省略；避免缩到源最小值时端口挤在同一点。
        let minPortSpace = CGFloat(rows) * min(theme.portRowHeight, 2 * theme.portRadius)
        let contentStart = min(footerBottom, headerBottom + theme.contentTop)
        let available = footerBottom - contentStart
        let summarySpace = available >= minPortSpace + theme.summarySize ? theme.summarySize : 0
        let portStart = available >= minPortSpace ? contentStart : headerBottom
        let step = min(theme.portRowHeight, (footerBottom - portStart - summarySpace) / CGFloat(max(rows, 1)))
        let footerTop = footerBottom - CGFloat(rows) * step
        let bodyY = min(contentStart, footerTop)
        bodyFrame = CGRect(x: frame.minX + theme.contentInset, y: bodyY, width: contentWidth, height: footerTop - bodyY)
        let labelWidth = contentWidth / (inputs.isEmpty || outputs.isEmpty ? 1 : 2)
        func layout(_ specs: [PortSpec], direction: GraphCanvasPortDirection, x: CGFloat) -> [CanvasPortLayout] {
            specs.enumerated().map { row, spec in
                CanvasPortLayout(id: GraphCanvasPort(nodeID: node.id, direction: direction, name: spec.name, type: spec.type,
                                                     isConnectable: executor != .unavailable),
                                 center: CGPoint(x: x, y: footerTop + (CGFloat(row) + 0.5) * step),
                                 label: CanvasText(spec.name, size: theme.portLabelSize, limit: labelWidth))
            }
        }
        ports = layout(inputs, direction: .input, x: frame.minX) + layout(outputs, direction: .output, x: frame.maxX)
    }

    init(translating cached: CanvasNodeLayout, to node: GraphNode) {
        self.node = node
        let dx = node.position.x - cached.node.position.x, dy = node.position.y - cached.node.position.y
        var translation = CGAffineTransform(translationX: dx, y: dy)
        frame = cached.frame.offsetBy(dx: dx, dy: dy)
        outline = cached.outline.copy(using: &translation) ?? cached.outline
        paintBounds = cached.paintBounds.offsetBy(dx: dx, dy: dy)
        executor = cached.executor
        title = cached.title; executorLabel = cached.executorLabel; summary = cached.summary
        bodyFrame = cached.bodyFrame.offsetBy(dx: dx, dy: dy)
        ports = cached.ports.map { CanvasPortLayout(id: $0.id, center: $0.center.applying(translation), label: $0.label) }
    }

    func port(_ direction: GraphCanvasPortDirection, _ name: String?) -> CanvasPortLayout? {
        ports.first { $0.id.direction == direction && (name == nil || $0.id.name == name) }
    }
}

struct CanvasEdgeLayout {
    let id: String
    let start: CGPoint
    let end: CGPoint
    let path: CGPath
    let bounds: CGRect

    init(id: String, start: CGPoint, end: CGPoint) {
        self.id = id
        self.start = start
        self.end = end
        // React Flow getBezierPath：右出、左入。反向连接按默认 curvature 0.25 伸出控制点。
        let dx = end.x - start.x
        let offset = dx >= 0 ? dx / 2 : 0.25 * 25 * sqrt(-dx)
        let curve = CGMutablePath()
        curve.move(to: start)
        curve.addCurve(to: end, control1: CGPoint(x: start.x + offset, y: start.y),
                       control2: CGPoint(x: end.x - offset, y: end.y))
        path = curve
        bounds = curve.boundingBoxOfPath
    }
}

struct CanvasScene {
    let nodes: [CanvasNodeLayout]
    let edges: [CanvasEdgeLayout]
    let nodeByID: [String: CanvasNodeLayout]
    let edgeByID: [String: CanvasEdgeLayout]
    let nodeBounds: CGRect

    init(document: GraphDocument = GraphDocument(), old: CanvasScene? = nil, registry: NodeRegistry, theme: GraphCanvasTheme,
         moving: [String: CGPoint] = [:], resizing: (id: String, size: CGSize)? = nil, contentHeights: [String: CGFloat] = [:]) {
        let nodes = document.nodes.map { original in
            var node = original
            if let position = moving[node.id] { node.position = position }
            if let resizing, resizing.id == node.id {
                node.width = resizing.size.width; node.height = resizing.size.height
            }
            let definition = registry.definition(node.data.defId)
            let frame = Self.frame(of: node, definition: definition, theme: theme, contentHeight: contentHeights[node.id])
            if let cached = old?.nodeByID[node.id], cached.frame.size == frame.size {
                if cached.node == node { return cached }
                var originalAtNewPosition = cached.node
                originalAtNewPosition.position = node.position
                if originalAtNewPosition == node { return CanvasNodeLayout(translating: cached, to: node) }
            }
            return CanvasNodeLayout(node: node, frame: frame, definition: definition, theme: theme)
        }
        let index = Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let edges: [CanvasEdgeLayout] = document.edges.compactMap { edge in
            guard let source = index[edge.source], let target = index[edge.target],
                  let output = source.port(.output, edge.sourceHandle), let input = target.port(.input, edge.targetHandle) else { return nil }
            // React Flow Position.Right / Left 从端口外侧取锚；圆点随后盖住接缝。
            let start = CGPoint(x: output.center.x + theme.portRadius, y: output.center.y)
            let end = CGPoint(x: input.center.x - theme.portRadius, y: input.center.y)
            if let cached = old?.edgeByID[edge.id], cached.start == start, cached.end == end { return cached }
            return CanvasEdgeLayout(id: edge.id, start: start, end: end)
        }
        self.nodes = nodes
        nodeBounds = nodes.reduce(CGRect.null) { $0.union($1.frame) }
        self.edges = edges
        nodeByID = index
        edgeByID = Dictionary(edges.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
    }

    /// 网页版节点高度由内容决定（React Flow 不写高度）；原生在节点没有显式高度时，用宿主报告的节点体内容高度
    /// 推出整个节点的自然高度，不写文档、不进撤销。上限 1000 与 useResultAutoSize.js 一致。
    static let maxContentHeight: CGFloat = 1000

    static func naturalHeight(content: CGFloat, definition: NodeDefinition?, theme: GraphCanvasTheme) -> CGFloat {
        let rows = CGFloat(max(definition?.inputs.count ?? 0, definition?.outputs.count ?? 0))
        let height = theme.headerHeight + theme.contentTop + max(0, content) + rows * theme.portRowHeight + theme.footerInset
        return min(maxContentHeight, max(theme.placeholderHeight, height.rounded(.up)))
    }

    static func frame(of node: GraphNode, definition: NodeDefinition?, theme: GraphCanvasTheme, contentHeight: CGFloat? = nil) -> CGRect {
        let width = node.width ?? node.style?.width ?? definition?.defaultWidth ?? theme.fallbackWidth
        let natural = contentHeight.flatMap { $0.isFinite ? naturalHeight(content: $0, definition: definition, theme: theme) : nil }
        let height = node.height ?? node.style?.height ?? natural ?? theme.placeholderHeight
        return CGRect(origin: node.position, size: CGSize(width: width.isFinite ? max(0, width) : theme.fallbackWidth,
                                                           height: height.isFinite ? max(0, height) : theme.placeholderHeight))
    }
}
