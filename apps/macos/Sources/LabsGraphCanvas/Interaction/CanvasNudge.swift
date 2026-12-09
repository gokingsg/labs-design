import AppKit

extension GraphCanvasView {
    static func nudgeDirection(_ keyCode: UInt16) -> CGPoint? {
        switch keyCode {
        case 123: return CGPoint(x: -1, y: 0)
        case 124: return CGPoint(x: 1, y: 0)
        case 125: return CGPoint(x: 0, y: 1)
        case 126: return CGPoint(x: 0, y: -1)
        default: return nil
        }
    }

    func handleNudge(_ event: NSEvent) -> Bool {
        guard window?.firstResponder === self, delegate != nil, editGesture == nil, !isPanning,
              !selectedNodeIDs.isEmpty, let direction = Self.nudgeDirection(event.keyCode) else { return false }
        if nudgeTask != nil, Set(nudgePositions.keys) != selectedNodeIDs { commitNudge() }
        let snap = theme.snapStep
        let step = snap.isFinite && snap > 0 ? snap :
            event.modifierFlags.contains(.shift) ? GraphCanvasTheme.nudgeShiftStep : GraphCanvasTheme.nudgeStep
        var positions: [String: CGPoint] = [:]
        for id in selectedNodeIDs {
            guard let start = nudgePositions[id] ?? scene.nodeByID[id]?.node.position else { continue }
            positions[id] = CGPoint(x: start.x + direction.x * step, y: start.y + direction.y * step)
        }
        nudgePositions = positions
        nudgeTask?.cancel()
        nudgeTask = Task { [weak self] in
            try? await Task.sleep(for: GraphCanvasTheme.nudgeIdle)
            if !Task.isCancelled { self?.commitNudge() }
        }
        previewGeometry(moving: positions)
        return true
    }

    func commitNudge() {
        guard let task = nudgeTask else { return }
        task.cancel()
        nudgeTask = nil
        let positions = nudgePositions.filter { baseScene?.nodeByID[$0.key]?.node.position != $0.value }
        nudgePositions = [:]
        restorePreview()
        refreshHover()
        if !positions.isEmpty { delegate?.canvas(self, apply: .moveNodes(positions)) }
    }
}
