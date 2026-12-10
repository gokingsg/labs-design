import AppKit
import LabsGraphCore

/// 默认使用网页版与原生令牌的数值，不依赖应用壳；PC06 可按需要注入。
public struct GraphCanvasTheme {
    public var background: NSColor
    public var nodeFill: NSColor
    public var nodeStroke: NSColor
    public var nodeCornerRadius: CGFloat
    public var placeholderHeight: CGFloat

    // labs-theme.css：画布、节点、选中、状态、旁路。
    public var ink = color(0x1f1e1c)
    public var mutedInk = color(0x716e68)
    public var hoverStroke = color(0xd6d1c8)
    public var edge = color(0x8e9aa8)
    public var accent = color(0x1861ff)
    public var bypassFill = color(0xf9f8f6)
    public var bypassStroke = color(0xc9c4bb)
    public var unavailableFill = color(0xf0efeb)
    public var badgeFill = color(0xf0efeb)
    public var runningFill = color(0xedf3ff)
    public var doneFill = color(0xe9f2ea)
    public var errorFill = color(0xf8eae7)
    public var doneInk = color(0x2e6a3b)
    public var errorInk = color(0x8e3733)
    public var portOutline = color(0xb8b2a8)
    // styles.css：未接入角标及内容弱化；未接入端口用灰色。
    public var unavailableBadgeInk = color(0x554f48)
    public var unavailableBadgeFill = color(0xe0dcd5)
    public var unavailablePort = color(0x999999)
    public var unavailableOpacity: CGFloat = 0.53
    public var bypassOpacity: CGFloat = 0.45
    // registry.js PORT_TYPES。
    public var portColors: [PortType: NSColor] = [
        .palette: color(0x927340), .presentation: color(0x537b79), .slideStyle: color(0x6d5a8c),
        .brief: color(0x7c6530), .text: color(0x8a7a55), .image: color(0xa44c3b), .layers: color(0xb06a4d),
        .mask: color(0xc08356), .regions: color(0x386a91), .report: color(0x386d58), .assets: color(0x5a6e46),
        .config: color(0x6b5e85), .file: color(0x555555), .any: color(0x999999), .extra: color(0x8a7a55)
    ]
    // App.jsx Background。
    public var gridColor = color(0xcfc8b8)
    public var gridGap: CGFloat = 28
    // 横向给两侧端口标签和连线留空间，纵向用两格分开节点卡片。
    var tidyColumnGap: CGFloat { 8 * gridGap }
    var tidyRowGap: CGFloat { 2 * gridGap }
    public var gridDotRadius: CGFloat = 1.2
    // labs-theme.css：.sea-node / .node-head / .node-kind / .node-status / .port-row / .port-dot / .react-flow__edge-path。
    public var nodeLineWidth: CGFloat = 1
    public var selectedNodeLineWidth: CGFloat = 2
    // PC13：节点解剖令牌；镜像 DesignSystem.swift 的 Labs.node* 与 Labs.caption。
    public var edgeLineWidth: CGFloat = 2
    public var highlightedEdgeLineWidth: CGFloat = 4
    public var edgeOpacity: CGFloat = 0.64
    public var titleSize: CGFloat = 14
    public var labelSize: CGFloat = 11
    public var portLabelSize: CGFloat = 12
    public var badgeRadius: CGFloat = 6
    public var badgePadding: CGFloat = 4
    public var headerTop: CGFloat = 16
    public var contentInset: CGFloat = 16
    public var nodeAnatomyRadius: CGFloat = 16
    public var titleIconSize: CGFloat = 24
    public var menuSize: CGFloat = 24
    public var headerGap: CGFloat = 6
    public var headerCaptionOffset: CGFloat = 9
    public var titleCaptionGap: CGFloat = 0 // PC03 兼容；执行方已移入同一行。
    public var portRadius: CGFloat = 8
    public var portBorderWidth: CGFloat = 3
    public var portFirstY: CGFloat = 91
    public var portLabelGap: CGFloat = 4
    public var portLabelLift: CGFloat = 16
    public var portLabelLimit: CGFloat = 96
    public var portLabelHeight: CGFloat = 19
    /// 端口说明默认隐藏，悬停端口或拖连线时从上到下依次出现（参考 Weavy，2026-12-09）。
    public var portLabelRevealDuration: Double = 0.18
    public var portLabelStagger: Double = 0.04
    public var portLabelHideDuration: Double = 0.12
    public var portLabelHoverGrace: Double = 0.25
    public var portLabelDrop: CGFloat = 6
    public var portRequiredSize: CGFloat = 13
    public var portErrorHalo: CGFloat = 5
    public var portErrorOpacity: CGFloat = 0.22
    // DesignSystem.swift：Labs.caption、Labs.hairlineWidth。
    public var summarySize: CGFloat = 12
    public var dividerWidth: CGFloat = 0.5
    // PC13 节点框与命中几何（参见本地参考组件）。
    public var fallbackWidth: CGFloat = 208
    public var headerHeight: CGFloat = 59
    // 保留 PC07 公开的高度计算项；边缘端口与标题后无额外行高。
    public var contentTop: CGFloat = 0
    public var portRowHeight: CGFloat = 0
    public var modelPortSpacing: CGFloat = 60
    public var compactPortSpacing: CGFloat = 40
    public var footerInset: CGFloat = 16
    public var bypassDash: [CGFloat] = [4, 4]
    public var portHitRadius: CGFloat = 16
    public var edgeHitRadius: CGFloat = 20

    // 交互令牌：缩放不改变视图空间中的拖动阈值、描边与控件尺寸。
    public var dragThreshold: CGFloat = 3
    public var snapStep: CGFloat = 8
    public var duplicateOffset: CGFloat = 32 // 现有 GraphEditor.paste 位移。
    public var alignmentTolerance: CGFloat = 2
    public var guideColor = color(0x1861ff).withAlphaComponent(0.72)
    public var guideWidth: CGFloat = 1
    public var guideExtension: CGFloat = 10
    public var marqueeFill = color(0x1861ff).withAlphaComponent(0.12)
    public var marqueeLineWidth: CGFloat = 1
    public var connectionColor = color(0x2e6a3b)
    public var connectionDash: [CGFloat] = [5, 4]
    public var connectionLineWidth: CGFloat = 1.6
    public var connectionHalo: CGFloat = 3
    public var connectionSnapRadius: CGFloat = 20 // 视图点，和缩放无关。
    public var autoPanEdge: CGFloat = 40 // 视图点。
    public var autoPanSpeed: CGFloat = 15 // 每个 60 Hz 步进的最大视图位移。
    static let autoPanInterval: TimeInterval = 1.0 / 60
    static let nudgeStep: CGFloat = 1
    static let nudgeShiftStep: CGFloat = 10
    static let nudgeIdle: Duration = .milliseconds(500)
    static let scrollOverflowTolerance: CGFloat = 0.5
    public var resizeHandleSize: CGFloat = 7
    public var resizeHitSize: CGFloat = 16
    public var resizeHandleRadius: CGFloat = 2
    // SeaNode、LabNode、RefineNode 的 NodeResizer 下限。
    public var compactMinimum = CGSize(width: 208, height: 84)
    public var uploadMinimum = CGSize(width: 208, height: 150)
    public var textMinimum = CGSize(width: 248, height: 160)
    public var multiMinimumWidth: CGFloat = 248
    public var refinementMinimum = CGSize(width: 300, height: 300)
    public var wideMinimum = CGSize(width: 360, height: 320)
    public var fusionMinimum = CGSize(width: 360, height: 720)
    public var labMinimum = CGSize(width: 320, height: 330)

    public var widgetInset: CGFloat = 12
    public var widgetRadius: CGFloat = 8
    public var widgetLineWidth: CGFloat = 1
    public var minimapSize = CGSize(width: 156, height: 100)
    public var minimapMinimumViewHeight: CGFloat = 240
    public var minimapPadding: CGFloat = 8
    public var minimapNodeFill = color(0xc9c4bb)
    public var minimapViewportFill = color(0x1861ff).withAlphaComponent(0.10)
    public var zoomButtonSize: CGFloat = 30
    public var zoomSymbolSize: CGFloat = 16
    public var zoomStep: CGFloat = 1.25
    public var emptyTitleSize: CGFloat = 16
    public var emptyDetailSize: CGFloat = 13
    public var emptyLineGap: CGFloat = 26

    public init(background: NSColor = GraphCanvasTheme.color(0xf9f8f6), nodeFill: NSColor = GraphCanvasTheme.color(0xffffff),
                nodeStroke: NSColor = GraphCanvasTheme.color(0xe7e4de), nodeCornerRadius: CGFloat = 12, placeholderHeight: CGFloat = 120) {
        self.background = background; self.nodeFill = nodeFill; self.nodeStroke = nodeStroke
        self.nodeCornerRadius = nodeCornerRadius; self.placeholderHeight = placeholderHeight
    }

    // 默认实参会出现在模块公开接口；不把转换工具作为公共 API 暴露。
    @usableFromInline
    static func color(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }

    var nodeBleed: CGFloat {
        max(selectedNodeLineWidth / 2, nodeLineWidth / 2, portHitRadius, portRadius + max(connectionHalo, portErrorHalo))
    }

    var edgeBleed: CGFloat { max(edgeLineWidth, highlightedEdgeLineWidth) / 2 }
}
