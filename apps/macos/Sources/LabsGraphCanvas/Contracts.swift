import AppKit
import LabsGraphCore

// docs/19 §3.5 画布契约（PC00）。PC02 实现视口、绘制与命中；文档编辑由 PC03 发命令。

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
