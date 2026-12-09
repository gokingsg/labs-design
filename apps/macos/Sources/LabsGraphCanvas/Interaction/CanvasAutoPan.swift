// 边缘线性速度与逐帧重投影参考 xyflow（MIT，Copyright (c) 2019-2025 webkid GmbH）：
// https://github.com/xyflow/xyflow/tree/main/packages/system/src （utils/general.ts、xydrag/XYDrag.ts）。
import AppKit

extension GraphCanvasView {
    static func autoPanDelta(at p: CGPoint, in rect: CGRect, edge: CGFloat, speed: CGFloat) -> CGPoint {
        guard !rect.isEmpty, rect.contains(p), edge.isFinite, edge > 0, speed.isFinite, speed > 0 else { return .zero }
        func axis(_ p: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            let band = min(edge, (high - low) / 2)
            // 区域过窄时缩小边缘带；内容朝内挪以露出光标方向的空间。
            return (max(0, band - (p - low)) - max(0, band - (high - p))) * speed / band
        }
        return CGPoint(x: axis(p.x, rect.minX, rect.maxX), y: axis(p.y, rect.minY, rect.maxY))
    }

    private var canAutoPan: Bool {
        switch editGesture {
        case .wire: return true
        case .move: return baseScene != nil
        case .marquee(_, _, _, let rect): return rect != nil
        default: return false
        }
    }

    private func autoPanDelta(at point: CGPoint) -> CGPoint {
        Self.autoPanDelta(at: point, in: viewportVisibleRect, edge: theme.autoPanEdge, speed: theme.autoPanSpeed)
    }

    func updateAutoPan(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        guard canAutoPan, autoPanDelta(at: point) != .zero else { stopAutoPan(); return }
        autoPanPointer = (point, modifiers)
        guard autoPanTimer == nil else { return }
        let timer = Timer(timeInterval: GraphCanvasTheme.autoPanInterval, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                self.stepAutoPan()
            }
        }
        autoPanTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func stepAutoPan() {
        guard canAutoPan, let pointer = autoPanPointer else { stopAutoPan(); return }
        let delta = autoPanDelta(at: pointer.point)
        guard delta != .zero else { stopAutoPan(); return }
        pan(by: delta)
        guard canAutoPan else { return }
        // 指针没动，画布坐标却改变了；以最新视口重新计算拖动预览。
        updateEditing(at: pointer.point, modifiers: pointer.modifiers)
    }

    func stopAutoPan() {
        autoPanPointer = nil
        autoPanTimer?.invalidate()
        autoPanTimer = nil
    }
}
