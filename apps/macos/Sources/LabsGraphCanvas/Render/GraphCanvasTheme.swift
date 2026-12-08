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
    public var reviewFill = color(0xf7efe2)
    public var errorFill = color(0xf8eae7)
    public var doneInk = color(0x2e6a3b)
    public var reviewInk = color(0x8a5a12)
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
        .config: color(0x6b5e85), .file: color(0x555555), .any: color(0x999999)
    ]
    // App.jsx Background。
    public var gridColor = color(0xcfc8b8)
    public var gridGap: CGFloat = 28
    public var gridDotRadius: CGFloat = 1.2
    // labs-theme.css：.sea-node / .node-head / .node-kind / .node-status / .port-row / .port-dot / .react-flow__edge-path。
    public var nodeLineWidth: CGFloat = 1
    public var selectedNodeLineWidth: CGFloat = 2
    public var edgeLineWidth: CGFloat = 1.8
    public var highlightedEdgeLineWidth: CGFloat = 2.4
    public var titleSize: CGFloat = 14
    public var labelSize: CGFloat = 11
    public var portLabelSize: CGFloat = 11.5
    public var badgeRadius: CGFloat = 6
    public var badgePadding: CGFloat = 7
    public var headerTop: CGFloat = 10
    public var contentInset: CGFloat = 12
    public var portRadius: CGFloat = 5
    public var portBorderWidth: CGFloat = 2
    // DesignSystem.swift：Labs.caption、Labs.hairlineWidth。
    public var summarySize: CGFloat = 12
    public var dividerWidth: CGFloat = 0.5
    // 原生几何与交互：兼容 PC00 尺寸；命中宽度采用 RF 默认 20 pt 交互带（半宽 10）。
    public var fallbackWidth: CGFloat = 208
    public var headerHeight: CGFloat = 48
    public var portRowHeight: CGFloat = 18
    public var footerInset: CGFloat = 8
    public var contentTop: CGFloat = 8
    public var bypassDash: [CGFloat] = [4, 4]
    public var portHoverScale: CGFloat = 1.3  // styles.css .port-dot:hover
    public var portHitRadius: CGFloat = 8
    public var edgeHitRadius: CGFloat = 10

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
        max(selectedNodeLineWidth / 2, nodeLineWidth / 2, portRadius * max(1, portHoverScale) + nodeLineWidth / 2)
    }

    var edgeBleed: CGFloat { max(edgeLineWidth, highlightedEdgeLineWidth) / 2 }
}
