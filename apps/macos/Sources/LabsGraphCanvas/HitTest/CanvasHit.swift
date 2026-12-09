import AppKit
import LabsGraphCore

public enum GraphCanvasPortDirection: Hashable { case input, output }

/// 端口身份来自注册表；未接入的端口可查询，但不可连线。
public struct GraphCanvasPort: Equatable {
    public let nodeID: String
    public let direction: GraphCanvasPortDirection
    public let name: String
    public let type: PortType
    public let isConnectable: Bool
}

public enum GraphCanvasHit: Equatable {
    case node(String)
    case port(GraphCanvasPort)
    case edge(String)
}

extension GraphCanvasView {
    /// 以本视图坐标查询。上层节点（包括端口）优先于下层节点，连线在所有节点之后。
    public func hitTest(at viewPoint: CGPoint) -> GraphCanvasHit? {
        guard viewportVisibleRect.contains(viewPoint) else { return nil }
        let point = canvasPoint(fromView: viewPoint)
        if let hit = nodeHit(at: point) { return hit }
        let radius = theme.edgeHitRadius / viewport.zoom
        guard radius > 0 else { return nil }
        for edge in scene.edges.reversed() {
            guard edge.bounds.insetBy(dx: -radius, dy: -radius).contains(point) else { continue }
            // 圆头描边的填充区即距曲线不超过 radius 的区域。仅对包围盒候选计算，不做全图曲线采样。
            if edge.path.copy(strokingWithWidth: 2 * radius, lineCap: .round, lineJoin: .round, miterLimit: 1).contains(point) {
                return .edge(edge.id)
            }
        }
        return nil
    }

    func nodeHit(at point: CGPoint) -> GraphCanvasHit? {
        for node in scene.paintOrder.reversed() where node.paintBounds.contains(point) {
            let ports = node.ports.filter { $0.hitFrame(radius: theme.portHitRadius).contains(point) }
            if let port = ports.min(by: { abs($0.center.y - point.y) < abs($1.center.y - point.y) }) {
                return .port(port.id)
            }
            if node.outline.contains(point) { return .node(node.id) }
        }
        return nil
    }

    func nearestWirePort(to viewPoint: CGPoint, drag: CanvasWireDrag) -> CanvasPortLayout? {
        let visible = viewportVisibleRect
        let radius = theme.connectionSnapRadius / viewport.zoom
        guard visible.contains(viewPoint), !editChromeContains(viewPoint), radius.isFinite, radius > 0 else { return nil }
        let point = canvasPoint(fromView: viewPoint)
        let search = CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius)
        var best: CanvasPortLayout?, limit = radius * radius
        // 先按包围盒粗筛；等距时保留最上层候选。不吸向被遮挡或在视口外的端口。
        for node in scene.paintOrder.reversed() where drag.eligible[node.id] != nil && node.paintBounds.intersects(search) {
            for port in node.ports where drag.highlights(port.id) {
                let dx = point.x - port.center.x, dy = point.y - port.center.y
                let distance = dx * dx + dy * dy
                guard distance <= limit, best == nil || distance < limit else { continue }
                let center = self.viewPoint(fromCanvas: port.center)
                guard visible.contains(center), !editChromeContains(center), nodeHit(at: port.center) == .port(port.id) else { continue }
                best = port
                limit = distance
            }
        }
        return best
    }

    func wireDrop(at viewPoint: CGPoint, drag: CanvasWireDrag) -> Result<GraphCanvasPort, CanvasConnection.Rejection>? {
        guard viewportVisibleRect.contains(viewPoint), !editChromeContains(viewPoint) else { return nil }
        if let port = nearestWirePort(to: viewPoint, drag: drag) { return .success(port.id) }
        let point = canvasPoint(fromView: viewPoint)
        if case .port(let port) = nodeHit(at: point) {
            guard port != drag.connection.origin else { return nil }
            if let reason = drag.connection.rejection(for: port) { return .failure(reason) }
            return .success(port)
        }
        return scene.paintOrder.last(where: { $0.frame.contains(point) }).map { drag.connection.firstFreePort(on: $0) }
    }

    /// 端口圆心（画布坐标）；供编辑器绘制连线预览。
    public func portCenter(nodeID: String, direction: GraphCanvasPortDirection, name: String) -> CGPoint? {
        scene.nodeByID[nodeID]?.port(direction, name)?.center
    }

    public func updateHover(at viewPoint: CGPoint?) {
        hoverPoint = viewPoint
        refreshHover()
    }

    func refreshHover() {
        let hit: GraphCanvasHit?
        if case .wire = editGesture { hit = nil }
        else { hit = hoverPoint.flatMap { editChromeContains($0) ? nil : hitTest(at: $0) } }
        updateConnectionHelp(for: hit)
        guard hit != hoveredItem else { return }
        invalidate(item: hoveredItem)
        let old = hoveredItem
        hoveredItem = hit
        invalidate(item: hit)
        portHoverChanged(from: old, to: hit)
    }

    private func updateConnectionHelp(for hit: GraphCanvasHit?) {
        let help: String?
        switch hit {
        case .edge(let id): help = scene.edgeByID[id]?.typeError
        case .port(let port): help = scene.nodeByID[port.nodeID]?.port(port.direction, port.name)?.state.typeError
        default: help = nil
        }
        if toolTip != help { toolTip = help }
    }
}

extension CanvasPortLayout {
    func hitFrame(radius: CGFloat) -> CGRect {
        CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
    }

    func anchor(radius: CGFloat) -> CGPoint {
        CGPoint(x: center.x + (id.direction == .output ? radius : -radius), y: center.y)
    }
}
