import AppKit
import LabsGraphCore

// docs/19 §3.5 画布契约（PC00）。PC02 实现视口、绘制与命中；文档编辑由 PC03 发命令。

public protocol GraphCanvasDelegate: AnyObject {
    /// 所有修改都经命令，便于撤销（GraphEditor，PC01）。
    func canvas(_ view: GraphCanvasView, apply command: GraphCommand)
    func canvas(_ view: GraphCanvasView, selectionChanged ids: Set<String>)
    /// 节点体由 PC07 提供；返回 nil 时画布显示占位摘要。
    func canvas(_ view: GraphCanvasView, bodyViewFor node: GraphNode) -> NSView?
    /// 缩小到不挂载节点体时用于离屏截图的节点体；返回 nil（默认）则不截图，只画空白卡片。
    func canvas(_ view: GraphCanvasView, snapshotBodyFor node: GraphNode) -> NSView?
    /// 视口变化不进撤销栈，但要写回草稿（与网页版一致）。
    func canvas(_ view: GraphCanvasView, viewportChanged viewport: Viewport)
    func canvasCopy(_ view: GraphCanvasView, selection: Set<String>)
    func canvasPaste(_ view: GraphCanvasView)
    func canvasUndo(_ view: GraphCanvasView)
    func canvasRedo(_ view: GraphCanvasView)
    /// 拖线松手后报告原因；取消、悬停预判不触发。命令执行失败由宿主处理。
    func canvas(_ view: GraphCanvasView, connectionRejected reason: String)
    /// 可选的项目级可用性判断。静态未接入定义总是不可连。
    func canvas(_ view: GraphCanvasView, canConnect node: GraphNode) -> Bool
    /// 连线独立选中；原 selectionChanged 仍只报告节点选区。
    func canvas(_ view: GraphCanvasView, edgeSelectionChanged id: String?)
}

/// 节点体自己按画布缩放排版（例如 SwiftUI 用 scaleEffect），画布不再缩放它的边界。
/// NSHostingView 放在缩放边界里绘制正确，但点击坐标不随缩放换算，缩放不是 100% 时按钮点不中
/// （PC12 实测，2026-12-09）。size 为画布坐标尺寸，scale 为当前缩放。
public protocol CanvasScaledBody: NSView {
    func canvasLayout(size: CGSize, scale: CGFloat)
}

extension GraphCanvasDelegate {
    public func canvas(_ view: GraphCanvasView, selectionChanged ids: Set<String>) {}
    public func canvas(_ view: GraphCanvasView, bodyViewFor node: GraphNode) -> NSView? { nil }
    public func canvas(_ view: GraphCanvasView, snapshotBodyFor node: GraphNode) -> NSView? { nil }
    public func canvas(_ view: GraphCanvasView, viewportChanged viewport: Viewport) {}
    public func canvasCopy(_ view: GraphCanvasView, selection: Set<String>) {}
    public func canvasPaste(_ view: GraphCanvasView) {}
    public func canvasUndo(_ view: GraphCanvasView) {}
    public func canvasRedo(_ view: GraphCanvasView) {}
    public func canvas(_ view: GraphCanvasView, connectionRejected reason: String) {}
    public func canvas(_ view: GraphCanvasView, canConnect node: GraphNode) -> Bool { true }
    public func canvas(_ view: GraphCanvasView, edgeSelectionChanged id: String?) {}
}
