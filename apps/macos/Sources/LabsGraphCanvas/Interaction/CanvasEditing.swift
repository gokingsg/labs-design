import AppKit
import LabsGraphCore

enum CanvasEditGesture {
    case move(CanvasMoveDrag, clickSelection: Set<String>, guides: [CanvasGuide])
    case wire(CanvasWireDrag)
    case marquee(start: CGPoint, previousNodes: Set<String>, previousEdge: String?, rect: CGRect?)
    case resize(id: String, start: CGPoint, initial: CGSize, minimum: CGSize, preview: CGSize)
    case minimap(CanvasMiniMap)
    case control(CanvasZoomControl)
}

extension GraphCanvasView {
    var activeMinimap: CanvasMiniMap? {
        if case .minimap(let map) = editGesture { return map }
        return nil
    }

    func resizeHandle(for node: CanvasNodeLayout) -> CGRect {
        let corner = viewPoint(fromCanvas: CGPoint(x: node.frame.maxX, y: node.frame.maxY))
        let side = theme.resizeHandleSize
        return CGRect(x: corner.x - side / 2, y: corner.y - side / 2, width: side, height: side)
    }

    func resizeNode(at point: CGPoint) -> CanvasNodeLayout? {
        guard !selectedNodeIDs.isEmpty, viewportVisibleRect.contains(point) else { return nil }
        let bleed = max(0, (theme.resizeHitSize - theme.resizeHandleSize) / 2)
        // 上层节点可挡住下层拖柄，和普通命中使用同一遮挡顺序。
        let onCanvas = canvasPoint(fromView: point)
        for node in scene.paintOrder.reversed() {
            if selectedNodeIDs.contains(node.id), resizeHandle(for: node).insetBy(dx: -bleed, dy: -bleed).contains(point) { return node }
            if node.outline.contains(onCanvas) { return nil }
        }
        return nil
    }

    func editChromeContains(_ point: CGPoint) -> Bool {
        zoomControl(at: point) != nil || minimap?.rect.contains(point) == true
    }

    func beginEditing(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        commitNudge()
        cancelEditing()
        let additive = !modifiers.intersection([.shift, .command]).isEmpty
        let position = canvasPoint(fromView: point)
        updateHover(at: point)
        if let control = zoomControl(at: point) { editGesture = .control(control); return }
        if let map = minimap, map.rect.contains(point) {
            editGesture = .minimap(map)
            centerViewport(on: map.canvasPoint(point))
            return
        }
        if let node = resizeNode(at: point) {
            let size = node.frame.size
            editGesture = .resize(id: node.id, start: position, initial: size,
                                  minimum: theme.minimumSize(of: node.node, definition: registry.definition(for: node.node, edges: document.edges)), preview: size)
            return
        }
        switch hoveredItem {
        case .port(let port):
            guard let layout = scene.nodeByID[port.nodeID]?.port(port.direction, port.name) else { return }
            let connection = CanvasConnection(origin: port, document: document, registry: registry) {
                delegate?.canvas(self, canConnect: $0) ?? true
            }
            var eligible: [String: Set<String>] = [:]
            for node in scene.nodes {
                for candidate in node.ports where connection.rejection(for: candidate.id) == nil {
                    eligible[node.id, default: []].insert(candidate.id.name)
                }
            }
            editGesture = .wire(CanvasWireDrag(connection: connection, start: layout.anchor(radius: theme.portRadius), end: position, eligible: eligible))
            refreshHover()
            needsDisplay = true
        case .node(let id):
            let click = additive ? selectedNodeIDs.symmetricDifference([id]) : [id]
            if !selectedNodeIDs.contains(id) { setSelection(nodes: click) }
            editGesture = .move(CanvasMoveDrag(anchor: id, start: position, selected: selectedNodeIDs, scene: scene),
                                clickSelection: click, guides: [])
        case .edge(let id):
            setSelection(nodes: [], edge: additive && selectedEdgeID == id ? nil : id)
        case nil:
            editGesture = .marquee(start: position, previousNodes: selectedNodeIDs, previousEdge: selectedEdgeID, rect: nil)
            marqueeAddsToSelection = additive
            if !additive { setSelection(nodes: []) }
        }
    }

    func updateEditing(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        let position = canvasPoint(fromView: point)
        hoverPoint = point
        switch editGesture {
        case .wire(var drag):
            let previous = drag.snappedPort
            let target = nearestWirePort(to: point, drag: drag)
            drag.snappedPort = target?.id
            drag.end = target?.anchor(radius: theme.portRadius) ?? position
            editGesture = .wire(drag)
            if previous != drag.snappedPort {
                if let previous { invalidate(item: .port(previous)) }
                if let target { invalidate(item: .port(target.id)) }
            }
            invalidateInteraction()
        case .move(let drag, let click, _):
            guard passedThreshold(from: drag.start, to: position) else { return }
            let geometry = drag.geometry(at: position, snap: modifiers.contains(.command) ? 0 : theme.snapStep,
                                         tolerance: theme.alignmentTolerance / viewport.zoom)
            editGesture = .move(drag, clickSelection: click, guides: geometry.guides)
            previewGeometry(moving: geometry.positions)
        case .resize(let id, let start, let initial, let minimum, _):
            guard passedThreshold(from: start, to: position) else { return }
            let size = position == start ? initial : CGSize(width: max(minimum.width, initial.width + position.x - start.x),
                                                           height: max(minimum.height, initial.height + position.y - start.y))
            editGesture = .resize(id: id, start: start, initial: initial, minimum: minimum, preview: size)
            previewGeometry(resizing: (id, size))
        case .marquee(let start, let previous, let edge, let oldRect):
            guard oldRect != nil || passedThreshold(from: start, to: position) else { return }
            let rect = canvasSelectionRect(start, position)
            let hits = scene.nodes.lazy.filter { rect.contains($0.frame) }.map(\.id)
            editGesture = .marquee(start: start, previousNodes: previous, previousEdge: edge, rect: rect)
            setSelection(nodes: (marqueeAddsToSelection ? previous : []).union(hits))
            invalidateInteraction()
        case .minimap(let map): centerViewport(on: map.canvasPoint(point))
        case .control, nil: break
        }
    }

    func finishEditing(at point: CGPoint, modifiers: NSEvent.ModifierFlags) {
        // 松手坐标和修饰键可能比最后一次 mouseDragged 更新。
        let wasDragging = baseScene != nil || marqueeRect != nil
        if wasDragging { updateEditing(at: point, modifiers: modifiers) }
        var command: GraphCommand?, rejected: CanvasConnection.Rejection?, control: CanvasZoomControl?
        var selection: Set<String>?
        switch editGesture {
        case .wire(let wire):
            switch wireDrop(at: point, drag: wire) {
            case .failure(let reason): rejected = reason
            case .success(let port):
                let (output, input) = wire.connection.endpoints(with: port)
                // 项目可用性可能在拖线期间变化，松手时再查两端。
                let nodes = [output.nodeID, input.nodeID].compactMap { scene.nodeByID[$0]?.node }
                if nodes.contains(where: { delegate?.canvas(self, canConnect: $0) == false }) {
                    rejected = .unavailable
                } else {
                    // 导入草稿可以含任意 ID；新边不能与已有边重名。
                    var id = GraphIDGenerator.shared.nextId("e")
                    while edgeIDs.contains(id) { id = GraphIDGenerator.shared.nextId("e") }
                    command = wire.connection.command(for: GraphEdge(id: id, source: output.nodeID, sourceHandle: output.name,
                                                                     target: input.nodeID, targetHandle: input.name))
                }
            case nil: break
            }
        case .move(let drag, let click, _):
            if baseScene != nil {
                let positions = drag.order.compactMap { id -> (String, CGPoint)? in
                    guard let next = scene.nodeByID[id]?.frame.origin, next != drag.frames[id]?.origin else { return nil }
                    return (id, next)
                }
                if !positions.isEmpty { command = .moveNodes(Dictionary(uniqueKeysWithValues: positions)) }
            } else { selection = click }
        case .resize(let id, _, let initial, _, let preview):
            if preview != initial { command = .resizeNode(id, preview) }
        case .marquee(_, _, _, let rect):
            if rect == nil { selection = [] }
        case .minimap(let map): centerViewport(on: map.canvasPoint(point))
        case .control(let candidate):
            if zoomControl(at: point) == candidate { control = candidate }
        case nil: break
        }
        cancelEditing(restoreSelection: false)
        updateHover(at: point)
        if let selection { setSelection(nodes: selection) }
        if let control { performZoomControl(control) }
        if let rejected { delegate?.canvas(self, connectionRejected: rejected.rawValue) }
        if let command { delegate?.canvas(self, apply: command) }
    }

    private var marqueeRect: CGRect? {
        if case .marquee(_, _, _, let rect) = editGesture { return rect }
        return nil
    }

    private func passedThreshold(from start: CGPoint, to end: CGPoint) -> Bool {
        baseScene != nil || hypot(end.x - start.x, end.y - start.y) * viewport.zoom >= theme.dragThreshold
    }

    func previewGeometry(moving: [String: CGPoint] = [:], resizing: (id: String, size: CGSize)? = nil) {
        if baseScene == nil { baseScene = scene }
        scene = CanvasScene(document: document, old: scene, registry: registry, theme: theme, moving: moving, resizing: resizing,
                            contentHeights: contentHeights, selected: selectedNodeIDs)
        updateBodyViews(geometryChanged: true)
        needsDisplay = true
        invalidateInteraction()
    }

    func cancelEditing(restoreSelection: Bool = true) {
        stopAutoPan()
        let gesture = editGesture
        guard gesture != nil || nudgeTask != nil else { return }
        nudgeTask?.cancel()
        nudgeTask = nil
        nudgePositions = [:]
        editGesture = nil
        restorePreview()
        if case .wire = gesture { needsDisplay = true }
        if restoreSelection, case .marquee(_, let previous, let edge, _) = gesture { setSelection(nodes: previous, edge: edge) }
        refreshHover()
        invalidateInteraction()
    }

    func restorePreview() {
        if let committed = baseScene {
            scene = committed
            scene.elevate(selectedNodeIDs)
            baseScene = nil
            updateBodyViews(geometryChanged: true)
            needsDisplay = true
        }
    }

    func handleEditKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags
        if event.keyCode == 53, editGesture != nil || nudgeTask != nil { cancelEditing(); return true }
        guard modifiers.intersection([.option, .control]).isEmpty else { return false }
        if modifiers.contains(.command) {
            commitNudge()
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a": cancelEditing(); setSelection(nodes: Set(scene.nodeByID.keys))
            case "c": delegate?.canvasCopy(self, selection: selectedNodeIDs)
            case "v": cancelEditing(); delegate?.canvasPaste(self)
            case "z":
                cancelEditing()
                if modifiers.contains(.shift) { delegate?.canvasRedo(self) }
                else { delegate?.canvasUndo(self) }
            default: return false
            }
            return true
        }
        if handleNudge(event) { return true }
        if event.keyCode == 51 || event.keyCode == 117 {
            commitNudge()
            cancelEditing()
            if !selectedNodeIDs.isEmpty { delegate?.canvas(self, apply: .removeNodes(selectedNodeIDs)) }
            else if let selectedEdgeID { delegate?.canvas(self, apply: .disconnect([selectedEdgeID])) }
            return true
        }
        return false
    }
}
