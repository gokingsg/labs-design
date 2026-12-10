import AppKit
import os
import LabsGraphCore

public final class GraphCanvasView: NSView {
    /// 与网页版 ReactFlow 的 minZoom / maxZoom 一致。
    public static let zoomRange: ClosedRange<CGFloat> = 0.25...2
    public static let fitPadding: CGFloat = 0.1

    var layoutIsRunning: Bool { runState.values.contains { $0 == .running || $0 == .queued } }

    /// 用显示框架整理全图或选区；文档和撤销历史仍由宿主维护。
    public func tidyLayout(selectionOnly: Bool) {
        guard !layoutIsRunning, let delegate, !selectionOnly || selectedNodeIDs.count >= 2 else { return }
        commitNudge()
        cancelEditing(restoreSelection: false)
        let frames = scene.nodeByID.compactMapValues { node in
            !selectionOnly || selectedNodeIDs.contains(node.id) ? node.frame : nil
        }
        let positions = CanvasAutoLayout.layered(frames: frames, edges: document.edges.map { ($0.source, $0.target) },
            options: .init(columnGap: theme.tidyColumnGap, rowGap: theme.tidyRowGap))
        guard !positions.isEmpty else { return }
        delegate.canvas(self, apply: .moveNodes(positions))
        zoomToFit()
    }

    private var storedDocument: GraphDocument
    public var document: GraphDocument {
        get { storedDocument }
        set {
            let next = Self.normalizedDocument(newValue)
            let viewportChanged = viewport != (next.viewport ?? Viewport())
            let graphChanged = storedDocument.nodes != next.nodes || storedDocument.edges != next.edges
            if graphChanged { cancelEditing(restoreSelection: false) }
            storedDocument = next
            if graphChanged { rebuildScene() }
            if viewportChanged { updateViewportDisplay() }
            if graphChanged { setSelection(nodes: selectedNodeIDs, edge: selectedEdgeID) }
            if viewportChanged { delegate?.canvas(self, viewportChanged: viewport) }
        }
    }
    public weak var delegate: GraphCanvasDelegate? {
        didSet {
            if oldValue !== delegate { cancelEditing(restoreSelection: false); reloadBodyViews() }
        }
    }
    public var registry: NodeRegistry {
        didSet { cancelEditing(restoreSelection: false); rebuildScene(reloadAll: true, reloadBodies: true) }
    }
    /// 节点菜单选中目标后，请宿主显示属性栏；不属于草稿编辑命令。
    public var onInspectNode: (() -> Void)?

    public var runState: [String: RunStatus] = [:] {
        didSet {
            var changed = false
            for id in Set(oldValue.keys).union(runState.keys) where oldValue[id] != runState[id] {
                invalidate(item: .node(id))
                changed = markSnapshotStale(id) || changed
            }
            // 缩小时节点体以快照显示；运行状态变了要重截，否则会一直停在「生成中」（用户实测 2026-12-09）。
            if changed { updateBodyViews() }
        }
    }
    public var theme: GraphCanvasTheme {
        didSet {
            cancelEditing(restoreSelection: false)
            badges = CanvasBadges(theme: theme)
            gridTile = CanvasGridTile(theme: theme)
            chromeText = CanvasChromeText(theme: theme)
            rebuildScene(reloadAll: true)
        }
    }

    public private(set) var selectedNodeIDs: Set<String> = []
    public private(set) var selectedEdgeID: String?
    public internal(set) var hoveredItem: GraphCanvasHit?
    var hoverPoint: CGPoint?
    var scene: CanvasScene
    var badges: CanvasBadges
    var gridTile: CanvasGridTile
    var chromeText: CanvasChromeText
    var chromeOverlay: CanvasChromeOverlay?
    var editGesture: CanvasEditGesture? {
        didSet {
            // 连线拖拽开始或结束时，全图端口说明随之亮起或隐藏。
            var was = false, now = false
            if case .wire = oldValue { was = true }
            if case .wire = editGesture { now = true }
            if was != now { updatePortLabels() }
        }
    }
    var portLabels = CanvasPortLabelReveal()
    var portLabelTimer: Timer?
    var baseScene: CanvasScene?
    var marqueeAddsToSelection = false
    var edgeIDs: Set<String>
    var bodies: [String: CanvasBodyHost] = [:]
    var requestedBodies: Set<String> = []
    /// 节点体卸载前的快照：缩小到不挂载节点体时画它，代替文字占位（用户实测 2026-12-09）。
    var bodySnapshots: [String: CGImage] = [:]
    /// 内容或尺寸已变、等待重截的快照；新快照就绪前仍按原比例显示旧快照。
    var staleSnapshots: Set<String> = []

    @discardableResult
    func markSnapshotStale(_ id: String) -> Bool {
        guard bodySnapshots[id] != nil else { return false }
        staleSnapshots.insert(id)
        snapshotAttempts.remove(id)
        return true
    }
    /// 本轮缩小状态下已尝试离屏截图的节点，避免重复渲染；放大挂载后清空。
    var snapshotAttempts: Set<String> = []
    private var canvasTrackingArea: NSTrackingArea?
    private var nodeGestureMonitor: CanvasNodeGestureMonitor?
    private var spaceHeld = false
    private var panDrag: (button: Int, lastPoint: CGPoint)?
    var isPanning: Bool { panDrag != nil || spaceHeld }
    var autoPanTimer: Timer?
    var autoPanPointer: (point: CGPoint, modifiers: NSEvent.ModifierFlags)?
    var nudgePositions: [String: CGPoint] = [:]
    var nudgeTask: Task<Void, Never>?

    public init(document: GraphDocument = GraphDocument(), registry: NodeRegistry, theme: GraphCanvasTheme = GraphCanvasTheme()) {
        storedDocument = Self.normalizedDocument(document)
        self.registry = registry
        self.theme = theme
        scene = CanvasScene(document: document, registry: registry, theme: theme)
        badges = CanvasBadges(theme: theme)
        gridTile = CanvasGridTile(theme: theme)
        chromeText = CanvasChromeText(theme: theme)
        edgeIDs = Set(document.edges.map(\.id))
        super.init(frame: .zero)
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    public override var isFlipped: Bool { true }  // 与网页坐标一致：y 向下
    public override var acceptsFirstResponder: Bool { true }
    public override var mouseDownCanMoveWindow: Bool { false }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        let event = NSApp?.currentEvent
        if (spaceHeld && event?.type == .leftMouseDown) || (event?.type == .otherMouseDown && event?.buttonNumber == 2) {
            return self
        }
        let local = convert(point, from: superview)
        if editChromeContains(local) || resizeNode(at: local) != nil || menuNode(at: local) != nil { return self }
        if hit !== self, case .port = hitTest(at: local) { return self }
        return hit
    }

    var viewportVisibleRect: CGRect { visibleRect.intersection(bounds) }

    public var viewport: Viewport { storedDocument.viewport ?? Viewport() }

    func setViewport(_ value: Viewport) {
        let next = Self.normalizedViewport(value)
        guard next != viewport else { return }
        // 视口手势只更新变换，不检查或重建文档几何。
        storedDocument.viewport = next
        updateViewportDisplay()
        delegate?.canvas(self, viewportChanged: next)
    }

    private func updateViewportDisplay() {
        needsDisplay = true  // 变换会移动整个点阵与场景，整个视口都是脏区。
        updateBodyViews()
        invalidateInteraction()
        refreshHover()
    }

    /// 节点在画布坐标中的外框：宽取 width → style.width → 定义默认宽；高取 height → style.height → 内容自然高 → 占位高。
    public func frame(of node: GraphNode) -> CGRect {
        CanvasScene.frame(of: node, definition: registry.definition(node.data.defId), theme: theme,
                          contentHeight: contentHeights[node.id])
    }

    /// 宿主报告的节点体内容高度（画布点）。只影响没有显式高度的节点的布局；不写文档、不进撤销。
    public var contentHeights: [String: CGFloat] = [:] {
        didSet { if contentHeights != oldValue { rebuildScene() } }
    }

    /// 选中态不入文档；节点和单独选中的连线分别通过代理报告。
    public func setSelection(nodes: Set<String>, edge: String? = nil) {
        let nodes = nodes.filter { scene.nodeByID[$0] != nil }
        let edge = nodes.isEmpty ? edge.flatMap { scene.edgeByID[$0] == nil ? nil : $0 } : nil
        let previousNodes = selectedNodeIDs, previousEdge = selectedEdgeID
        guard previousNodes != nodes || previousEdge != edge else { return }
        selectedNodeIDs = nodes
        selectedEdgeID = edge
        if previousNodes != nodes {
            scene.elevate(nodes)
            updateBodyViews(geometryChanged: true, stackingChanged: true)
            refreshHover()
        }
        for id in nodes.symmetricDifference(previousNodes) {
            invalidate(item: .node(id))
            if let node = scene.nodeByID[id] {
                setNeedsDisplay(resizeHandle(for: node).integral.insetBy(dx: -1, dy: -1))
            }
        }
        chromeOverlay?.needsDisplay = true
        if previousEdge != edge {
            if let previousEdge { invalidate(item: .edge(previousEdge)) }
            if let edge { invalidate(item: .edge(edge)) }
        }
        if previousNodes != nodes { delegate?.canvas(self, selectionChanged: nodes) }
        if previousEdge != edge { delegate?.canvas(self, edgeSelectionChanged: edge) }
    }

    func invalidate(item: GraphCanvasHit?) {
        switch item {
        case .node(let id): if let node = scene.nodeByID[id] { invalidate(canvasRect: node.paintBounds) }
        case .port(let port): invalidate(item: .node(port.nodeID))
        case .edge(let id): if let edge = scene.edgeByID[id] { invalidateEdge(edge) }
        case nil: break
        }
    }

    func invalidate(canvasRect: CGRect) {
        let rect = viewRect(fromCanvas: canvasRect).integral.insetBy(dx: -1, dy: -1).intersection(bounds)
        if !rect.isEmpty { setNeedsDisplay(rect) }
    }

    private func invalidateEdge(_ edge: CanvasEdgeLayout) {
        invalidate(canvasRect: edge.bounds.insetBy(dx: -theme.edgeBleed, dy: -theme.edgeBleed))
    }

    private func rebuildScene(reloadAll: Bool = false, reloadBodies: Bool = false) {
        let old = scene
        edgeIDs = Set(storedDocument.edges.map(\.id))
        let committed = CanvasScene(document: storedDocument, old: reloadAll ? nil : (nudgeTask == nil ? old : baseScene),
                                    registry: registry, theme: theme, contentHeights: contentHeights, selected: selectedNodeIDs)
        if nudgeTask != nil {
            // 节点体测高可在按键序列中回报；更新基础框架，但保留未提交的微移。
            baseScene = committed
            scene = CanvasScene(document: storedDocument, old: old, registry: registry, theme: theme,
                                moving: nudgePositions, contentHeights: contentHeights, selected: selectedNodeIDs)
        } else { scene = committed }
        if reloadAll {
            needsDisplay = true
        } else {
            let newOrder = scene.nodes.map(\.id), oldOrder = old.nodes.map(\.id)
            let newEdges = scene.edges.map(\.id), oldEdges = old.edges.map(\.id)
            // 插入/删除不算重排；真正重排时，相对遮挡可能改变。
            let nodesReordered = newOrder.filter { old.nodeByID[$0] != nil } != oldOrder.filter { scene.nodeByID[$0] != nil }
            let edgesReordered = newEdges.filter { old.edgeByID[$0] != nil } != oldEdges.filter { scene.edgeByID[$0] != nil }
            for node in old.nodes where nodesReordered || scene.nodeByID[node.id]?.node != node.node
                || scene.nodeByID[node.id]?.frame != node.frame || scene.nodeByID[node.id]?.portStates != node.portStates {
                invalidate(canvasRect: node.paintBounds)
            }
            for node in scene.nodes where nodesReordered || old.nodeByID[node.id]?.node != node.node
                || old.nodeByID[node.id]?.frame != node.frame || old.nodeByID[node.id]?.portStates != node.portStates {
                invalidate(canvasRect: node.paintBounds)
                if old.nodeByID[node.id]?.node != node.node || old.nodeByID[node.id]?.bodyFrame.size != node.bodyFrame.size {
                    markSnapshotStale(node.id)
                }
            }
            for edge in old.edges where edgesReordered || scene.edgeByID[edge.id]?.path !== edge.path { invalidateEdge(edge) }
            for edge in scene.edges where edgesReordered || old.edgeByID[edge.id]?.path !== edge.path { invalidateEdge(edge) }
            // 参数、尺寸与旁路变化不会重建正在编辑的表单。其提供方持有绑定，必要时显式刷新。
            for id in Array(requestedBodies) where old.nodeByID[id]?.node.data.defId != scene.nodeByID[id]?.node.data.defId {
                removeBody(for: id)
            }
        }
        if reloadBodies { reloadBodyViews() } else { updateBodyViews(geometryChanged: true, stackingChanged: true) }
        // 小地图的投影域可能改变，需要清掉旧的缩略节点位置。
        if let map = minimap { setNeedsDisplay(map.rect.insetBy(dx: -theme.widgetLineWidth, dy: -theme.widgetLineWidth)) }
        if old.nodes.isEmpty != scene.nodes.isEmpty { needsDisplay = true }
        chromeOverlay?.needsDisplay = true
        refreshHover()
        if reloadAll { setSelection(nodes: selectedNodeIDs, edge: selectedEdgeID) }
    }

    public override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        var rects: UnsafePointer<NSRect>?, count = 0
        getRectsBeingDrawn(&rects, count: &count)
        if let rects, count > 0 {
            for dirty in UnsafeBufferPointer(start: rects, count: count) { render(dirty, in: ctx) }
        } else {
            render(dirtyRect, in: ctx)
        }
    }

    public override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.size != newSize
        super.setFrameSize(newSize)
        if changed { visibleAreaChanged() }
    }

    public override func setBoundsSize(_ newSize: NSSize) {
        let changed = bounds.size != newSize
        super.setBoundsSize(newSize)
        if changed { visibleAreaChanged() }
    }

    public override func setBoundsOrigin(_ newOrigin: NSPoint) {
        let changed = bounds.origin != newOrigin
        super.setBoundsOrigin(newOrigin)
        if changed { visibleAreaChanged() }
    }

    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        nodeGestureMonitor = nil
        if let window {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
        }
        resetInput()
        super.viewWillMove(toWindow: newWindow)
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            nodeGestureMonitor = CanvasNodeGestureMonitor(canvas: self)
            NotificationCenter.default.addObserver(self, selector: #selector(windowResignedKey(_:)), name: NSWindow.didResignKeyNotification, object: window)
        }
        visibleAreaChanged()
    }

    public override func viewWillMove(toSuperview newSuperview: NSView?) {
        NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: nil)
        super.viewWillMove(toSuperview: newSuperview)
    }

    public override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        if let clip = enclosingScrollView?.contentView {
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(clipBoundsChanged(_:)), name: NSView.boundsDidChangeNotification, object: clip)
        }
        visibleAreaChanged()
    }

    @objc private func clipBoundsChanged(_ notification: Notification) { visibleAreaChanged() }
    @objc private func windowResignedKey(_ notification: Notification) { resetInput() }

    private func visibleAreaChanged() {
        updateBodyViews()
        refreshHover()
        needsDisplay = true
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let canvasTrackingArea { removeTrackingArea(canvasTrackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInKeyWindow, .mouseEnteredAndExited,
                                                        .mouseMoved, .enabledDuringMouseDrag], owner: self, userInfo: nil)
        addTrackingArea(area)
        canvasTrackingArea = area
    }

    public override func mouseEntered(with event: NSEvent) { updateHover(at: point(for: event)) }
    public override func mouseMoved(with event: NSEvent) { updateHover(at: point(for: event)) }
    public override func mouseExited(with event: NSEvent) { updateHover(at: nil) }

    public override func scrollWheel(with event: NSEvent) {
        guard editGesture == nil else { return }
        let point = point(for: event)
        guard nodeGestureRoute(at: point, type: .scrollWheel) != .nativeScroll else { return }
        if let map = minimap, map.rect.contains(point) {
            zoomForScrollWheel(event, anchor: viewPoint(fromCanvas: map.canvasPoint(point)))
        } else {
            scrollCanvas(with: event)
        }
    }
    public override func magnify(with event: NSEvent) {
        guard editGesture == nil else { return }
        let point = point(for: event)
        updateHover(at: point)
        zoom(byMagnification: event.magnification, anchor: point)
    }

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, event.modifierFlags.contains(.command), handleEditKey(event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    public override func keyDown(with event: NSEvent) {
        // 未消费的按键会沿响应链传给父视图；节点体或其它控件有焦点时不要截走。
        if let window, window.firstResponder !== self { super.keyDown(with: event); return }
        if handleEditKey(event) { return }
        if event.keyCode == 49 && event.modifierFlags.intersection([.command, .control, .option]).isEmpty { spaceHeld = true }
        else { super.keyDown(with: event) }
    }
    public override func keyUp(with event: NSEvent) {
        if window?.firstResponder === self, Self.nudgeDirection(event.keyCode) != nil, nudgeTask != nil { commitNudge() }
        else if event.keyCode == 49 && spaceHeld { spaceHeld = false }
        else { super.keyUp(with: event) }
    }
    public override func flagsChanged(with event: NSEvent) {
        if let pointer = autoPanPointer { autoPanPointer = (pointer.point, event.modifierFlags) }
        if case .move = editGesture, baseScene != nil, let hoverPoint { updateEditing(at: hoverPoint, modifiers: event.modifierFlags) }
        super.flagsChanged(with: event)
    }

    public override func resignFirstResponder() -> Bool {
        resetInput()
        return super.resignFirstResponder()
    }

    public override func menu(for event: NSEvent) -> NSMenu? {
        let location = point(for: event)
        guard !editChromeContains(location), case .node(let id) = hitTest(at: location),
              let node = scene.nodeByID[id] else { return super.menu(for: event) }
        return nodeMenu(for: node)
    }

    public override func mouseDown(with event: NSEvent) {
        logBodyClickMiss(event)
        commitNudge()
        window?.makeFirstResponder(self)
        let point = point(for: event)
        if spaceHeld { cancelEditing(); panDrag = (event.buttonNumber, point); return }
        if !editChromeContains(point), let node = menuNode(at: point) {
            cancelEditing()
            NSMenu.popUpContextMenu(nodeMenu(for: node), with: event, for: self)
            return
        }
        beginEditing(at: point, modifiers: event.modifierFlags)
    }
    public override func mouseDragged(with event: NSEvent) {
        if panDrag != nil { dragViewport(with: event) }
        else {
            let point = point(for: event)
            updateEditing(at: point, modifiers: event.modifierFlags)
            updateAutoPan(at: point, modifiers: event.modifierFlags)
        }
    }
    public override func mouseUp(with event: NSEvent) {
        if panDrag != nil { endPan(with: event) }
        else { finishEditing(at: point(for: event), modifiers: event.modifierFlags) }
    }

    public override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 { commitNudge(); cancelEditing(); panDrag = (2, point(for: event)) }
        else { super.otherMouseDown(with: event) }
    }
    public override func otherMouseDragged(with event: NSEvent) {
        if event.buttonNumber == 2 { dragViewport(with: event) }
        else { super.otherMouseDragged(with: event) }
    }
    public override func otherMouseUp(with event: NSEvent) {
        if event.buttonNumber == 2 { endPan(with: event) }
        else { super.otherMouseUp(with: event) }
    }

    private func dragViewport(with event: NSEvent) {
        guard let drag = panDrag, drag.button == event.buttonNumber else { return }
        let point = point(for: event)
        hoverPoint = point
        panDrag = (drag.button, point)
        pan(by: CGPoint(x: point.x - drag.lastPoint.x, y: point.y - drag.lastPoint.y))
    }

    private func endPan(with event: NSEvent) {
        if panDrag?.button == event.buttonNumber { panDrag = nil }
        updateHover(at: point(for: event))
    }

    private func resetInput() {
        commitNudge()
        spaceHeld = false
        panDrag = nil
        cancelEditing()
        updateHover(at: nil)
    }

    func invalidateInteraction() {
        if let chromeOverlay { chromeOverlay.needsDisplay = true }
        else { needsDisplay = true }
    }
}

extension GraphCanvasView {
    private static let clickLog = Logger(subsystem: "io.insea.labs-design", category: "canvas-click")

    /// 点击本该落在已挂载的节点体上、却到了画布：记录原因，供排查偶发的点击无反应。
    func logBodyClickMiss(_ event: NSEvent) {
        let location = point(for: event)
        guard let (id, host) = bodies.first(where: { $0.value.frame.contains(location) }) else { return }
        let inSuper = convert(location, to: superview)
        let port: String
        if case .port(let portID) = hitTest(at: location) { port = "\(portID)" } else { port = "-" }
        let message = "节点体点击落到画布 node=\(id) zoom=\(viewport.zoom) space=\(spaceHeld) resize=\(resizeNode(at: location)?.id ?? "-") menu=\(menuNode(at: location)?.id ?? "-") port=\(port) chrome=\(editChromeContains(location)) selected=\(selectedNodeIDs.sorted()) \(host.diagnose(inSuper))"
        Self.clickLog.notice("\(message, privacy: .public)")
    }
}
