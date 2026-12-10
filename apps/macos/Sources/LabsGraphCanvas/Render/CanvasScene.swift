import AppKit
import CoreText
import LabsGraphCore

struct CanvasText {
    private let line: CTLine
    let value: String
    let width: CGFloat
    private let ascent: CGFloat
    private let descent: CGFloat

    init(_ value: String, size: CGFloat, weight: NSFont.Weight = .regular, limit: CGFloat? = nil) {
        self.value = value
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

    /// 字形实际轮廓（不含字体行高留白）的中心落在 `center`。符号类字形（如必填星号）在字框里偏上，
    /// 按行高居中会对不准圆点中心（用户反馈 2026-12-09）。
    var glyphBounds: CGRect { CTLineGetBoundsWithOptions(line, .useGlyphPathBounds) }

    func drawCentered(in context: CGContext, at center: CGPoint, color: NSColor) {
        let glyph = glyphBounds
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        // 画布坐标 y 向下，基线向下为正；字形边界以基线为原点、y 向上。
        context.textPosition = CGPoint(x: center.x - glyph.midX, y: center.y + glyph.midY)
        context.setFillColor(color.cgColor)
        CTLineDraw(line, context)
    }
}

struct CanvasPortState: Equatable {
    var count = 0
    var typeError: String?
}

struct CanvasPortLayout {
    let id: GraphCanvasPort
    let center: CGPoint
    let label: CanvasText
    let labelFrame: CGRect
    let isRequired: Bool
    let state: CanvasPortState
    var isFilled: Bool { isRequired || state.count > 0 }

    func offsetBy(dx: CGFloat, dy: CGFloat) -> Self {
        Self(id: id, center: CGPoint(x: center.x + dx, y: center.y + dy), label: label,
             labelFrame: labelFrame.offsetBy(dx: dx, dy: dy), isRequired: isRequired, state: state)
    }
}

struct CanvasNodeLayout {
    let node: GraphNode
    let frame: CGRect
    let outline: CGPath
    let paintBounds: CGRect
    let portStates: [GraphCanvasPortDirection: [String: CanvasPortState]]
    let executor: Executor
    let icon: String
    let title: CanvasText
    let executorLabel: CanvasText
    let summary: CanvasText
    let bodyFrame: CGRect
    let menuFrame: CGRect
    let ports: [CanvasPortLayout]
    var id: String { node.id }

    init(node: GraphNode, frame: CGRect, definition: NodeDefinition?, theme: GraphCanvasTheme,
         portStates: [GraphCanvasPortDirection: [String: CanvasPortState]] = [:]) {
        self.node = node
        self.frame = frame
        self.portStates = portStates
        let radius = max(0, min(max(theme.nodeAnatomyRadius, theme.nodeCornerRadius), frame.width / 2, frame.height / 2))
        outline = CGPath(roundedRect: frame, cornerWidth: radius, cornerHeight: radius, transform: nil)
        let executor = definition?.executor ?? .unavailable
        self.executor = executor
        switch node.data.defId {
        case "io.brief", "io.config": icon = "text.alignleft"
        case "io.image": icon = "photo"
        case "io.output": icon = "arrow.up.right.square"
        case "design.palette": icon = "paintpalette"
        default: icon = executor == .local ? "square.stack" : "sparkles"
        }
        let contentWidth = max(0, frame.width - 2 * theme.contentInset)
        let left = frame.minX + theme.contentInset
        menuFrame = CGRect(x: left + max(0, contentWidth - theme.menuSize), y: frame.minY + theme.headerTop,
                           width: min(contentWidth, theme.menuSize), height: theme.menuSize)
        let label: String
        switch executor {
        case .alpha: label = "Alpha"
        case .local: label = "本地"
        case .unavailable: label = "未接入"
        }
        executorLabel = CanvasText(label, size: theme.labelSize, limit: contentWidth)
        let titleWidth = contentWidth - theme.titleIconSize - theme.menuSize - 2 * theme.headerGap
        title = CanvasText(definition?.title ?? "未知节点 · \(node.data.defId)", size: theme.titleSize, weight: .semibold, limit: titleWidth)
        let summaryText = definition?.summary ?? ""
        summary = CanvasText(summaryText, size: theme.summarySize, limit: contentWidth)

        let bodyY = min(frame.maxY, frame.minY + theme.headerHeight)
        bodyFrame = CGRect(x: left, y: bodyY, width: contentWidth, height: max(0, frame.maxY - theme.footerInset - bodyY))
        let inputs = definition?.inputs ?? [], outputs = definition?.outputs ?? []
        let rows = CGFloat(max(0, max(inputs.count, outputs.count) - 1))
        let bottom = max(0, frame.height - theme.portRadius)
        let minPitch = 2 * theme.portRadius
        // 草稿中的显式旧高度不改盘；高度不足时从标题下缘起紧凑排，仍贴住节点边线。
        let top = min(theme.headerHeight, max(0, bottom - rows * minPitch))
        let pitch = min(Self.portStep(definition, theme: theme), (bottom - top) / max(1, rows))
        let first = min(theme.portFirstY, bottom - rows * pitch)
        func layout(_ specs: [PortSpec], direction: GraphCanvasPortDirection, x: CGFloat) -> [CanvasPortLayout] {
            specs.enumerated().map { row, spec in
                let state = portStates[direction]?[spec.name] ?? CanvasPortState()
                let center = CGPoint(x: x, y: frame.minY + first + CGFloat(row) * pitch)
                let isRequired = direction == .input && !spec.optional
                let name = (Self.portLabels[spec.name] ?? ExtraPorts.index(spec.name).map { "附加 \($0)" } ?? spec.name) + (isRequired ? "*" : "") + (spec.multi ? " · \(state.count)" : "")
                let label = CanvasText(name, size: theme.portLabelSize, limit: theme.portLabelLimit)
                let offset = theme.portHitRadius + theme.portLabelGap
                let labelFrame = CGRect(x: direction == .input ? x - offset - label.width : x + offset,
                                        y: center.y - theme.portLabelLift - theme.portLabelHeight / 2,
                                        width: label.width, height: theme.portLabelHeight)
                return CanvasPortLayout(id: GraphCanvasPort(nodeID: node.id, direction: direction, name: spec.name, type: spec.type,
                                                           isConnectable: executor != .unavailable),
                                        center: center, label: label, labelFrame: labelFrame, isRequired: isRequired, state: state)
            }
        }
        let ports = layout(inputs, direction: .input, x: frame.minX) + layout(outputs, direction: .output, x: frame.maxX)
        self.ports = ports
        paintBounds = ports.reduce(frame.insetBy(dx: -theme.nodeLineWidth, dy: -theme.nodeLineWidth)) { rect, port in
            rect.union(port.labelFrame).union(port.hitFrame(radius: theme.nodeBleed))
        }
    }

    // 与属性栏同名；只换显示标签，不改连线的 handle 或端口身份。
    private static let portLabels = [
        "brief": "需求", "refs": "参考图", "text": "文本", "prompt": "提示词", "candidates": "候选图", "style": "风格",
        "image": "图像", "instruction": "修改指令", "result": "结果", "description": "设计说明", "file": "文件", "config": "配置",
        "palette": "色板", "foreground": "前景图", "background": "背景图", "presentation": "演示文稿", "attachments": "附件",
        "logo": "品牌标识", "report": "报告", "materials": "物料", "query": "问题", "draft": "草案", "assets": "素材",
        "evidence": "证据", "asset": "素材", "variants": "变体", "target": "待检查内容", "answer": "答案"
    ]

    static func portStep(_ definition: NodeDefinition?, theme: GraphCanvasTheme) -> CGFloat {
        if case .alpha = definition?.executor { return theme.modelPortSpacing }
        return theme.compactPortSpacing
    }

    init(translating cached: CanvasNodeLayout, to node: GraphNode) {
        self.node = node
        let dx = node.position.x - cached.node.position.x, dy = node.position.y - cached.node.position.y
        var translation = CGAffineTransform(translationX: dx, y: dy)
        frame = cached.frame.offsetBy(dx: dx, dy: dy)
        outline = cached.outline.copy(using: &translation) ?? cached.outline
        paintBounds = cached.paintBounds.offsetBy(dx: dx, dy: dy)
        portStates = cached.portStates
        executor = cached.executor; icon = cached.icon
        title = cached.title
        executorLabel = cached.executorLabel; summary = cached.summary
        bodyFrame = cached.bodyFrame.offsetBy(dx: dx, dy: dy)
        menuFrame = cached.menuFrame.offsetBy(dx: dx, dy: dy)
        ports = cached.ports.map { $0.offsetBy(dx: dx, dy: dy) }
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
    let typeError: String?

    init(id: String, start: CGPoint, end: CGPoint, typeError: String? = nil) {
        self.id = id
        self.typeError = typeError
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
    private(set) var paintOrder: [CanvasNodeLayout]

    mutating func elevate(_ selected: Set<String>) {
        guard !selected.isEmpty else { paintOrder = nodes; return }
        // 稳定分区，节点、连线和索引均沿用原来的几何缓存。
        paintOrder = nodes.filter { !selected.contains($0.id) } + nodes.filter { selected.contains($0.id) }
    }

    init(document: GraphDocument = GraphDocument(), old: CanvasScene? = nil, registry: NodeRegistry, theme: GraphCanvasTheme,
         moving: [String: CGPoint] = [:], resizing: (id: String, size: CGSize)? = nil, contentHeights: [String: CGFloat] = [:],
         selected: Set<String> = []) {
        let definitions = Dictionary(document.nodes.compactMap { node in
            registry.definition(for: node, edges: document.edges).map { (node.id, $0) }
        }, uniquingKeysWith: { _, last in last })
        var states: [String: [GraphCanvasPortDirection: [String: CanvasPortState]]] = [:]
        var typeErrors: [String: String] = [:]
        for edge in document.edges {
            guard let output = definitions[edge.source]?.outputs.first(where: { edge.sourceHandle == nil || $0.name == edge.sourceHandle }),
                  let input = definitions[edge.target]?.inputs.first(where: { edge.targetHandle == nil || $0.name == edge.targetHandle }) else { continue }
            states[edge.source, default: [:]][.output, default: [:]][output.name, default: .init()].count += 1
            states[edge.target, default: [:]][.input, default: [:]][input.name, default: .init()].count += 1
            if !registry.compatible(output.type, input.type) {
                let error = "类型不匹配：\(output.type.rawValue) → \(input.type.rawValue)"
                typeErrors[edge.id] = error
                if states[edge.target]?[.input]?[input.name]?.typeError == nil {
                    states[edge.target, default: [:]][.input, default: [:]][input.name, default: .init()].typeError = error
                }
            }
        }
        let nodes = document.nodes.map { original in
            var node = original
            if let position = moving[node.id] { node.position = position }
            if let resizing, resizing.id == node.id {
                node.width = resizing.size.width; node.height = resizing.size.height
            }
            let definition = definitions[node.id]
            let frame = Self.frame(of: node, definition: definition, theme: theme, contentHeight: contentHeights[node.id])
            let portStates = states[node.id] ?? [:]
            if let cached = old?.nodeByID[node.id], cached.frame.size == frame.size, cached.portStates == portStates {
                if cached.node == node { return cached }
                var originalAtNewPosition = cached.node
                originalAtNewPosition.position = node.position
                if originalAtNewPosition == node { return CanvasNodeLayout(translating: cached, to: node) }
            }
            return CanvasNodeLayout(node: node, frame: frame, definition: definition, theme: theme, portStates: portStates)
        }
        let index = Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let edges: [CanvasEdgeLayout] = document.edges.compactMap { edge in
            guard let source = index[edge.source], let target = index[edge.target],
                  let output = source.port(.output, edge.sourceHandle), let input = target.port(.input, edge.targetHandle) else { return nil }
            // React Flow Position.Right / Left 从端口外侧取锚；圆点随后盖住接缝。
            let start = output.anchor(radius: theme.portRadius)
            let end = input.anchor(radius: theme.portRadius)
            let error = typeErrors[edge.id]
            if let cached = old?.edgeByID[edge.id], cached.start == start, cached.end == end, cached.typeError == error { return cached }
            return CanvasEdgeLayout(id: edge.id, start: start, end: end, typeError: error)
        }
        self.nodes = nodes
        paintOrder = nodes
        nodeBounds = nodes.reduce(CGRect.null) { $0.union($1.paintBounds) }
        self.edges = edges
        nodeByID = index
        edgeByID = Dictionary(edges.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        elevate(selected)
    }

    /// 网页版节点高度由内容决定（React Flow 不写高度）；原生在节点没有显式高度时，用宿主报告的节点体内容高度
    /// 推出整个节点的自然高度，不写文档、不进撤销。上限 1000 与 useResultAutoSize.js 一致。
    static let maxContentHeight: CGFloat = 1000

    static func naturalHeight(content: CGFloat, definition: NodeDefinition?, theme: GraphCanvasTheme) -> CGFloat {
        let rows = max(definition?.inputs.count ?? 0, definition?.outputs.count ?? 0)
        let portBottom = rows == 0 ? 0 : theme.portFirstY + CGFloat(rows - 1) * CanvasNodeLayout.portStep(definition, theme: theme) + theme.portHitRadius
        let height = max(theme.headerHeight + max(0, content) + theme.footerInset, portBottom)
        return min(maxContentHeight, max(theme.placeholderHeight, height.rounded(.up)))
    }

    static func frame(of node: GraphNode, definition: NodeDefinition?, theme: GraphCanvasTheme, contentHeight: CGFloat? = nil) -> CGRect {
        let width = node.width ?? node.style?.width ?? definition?.defaultWidth ?? theme.fallbackWidth
        let natural = naturalHeight(content: contentHeight.flatMap { $0.isFinite ? $0 : nil } ?? 0, definition: definition, theme: theme)
        let height = node.height ?? node.style?.height ?? natural
        return CGRect(origin: node.position, size: CGSize(width: width.isFinite ? max(0, width) : theme.fallbackWidth,
                                                           height: height.isFinite ? max(0, height) : theme.placeholderHeight))
    }
}
