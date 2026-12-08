import AppKit
import LabsGraphCore

public final class GraphCanvasView: NSView {
    /// 与网页版 ReactFlow 的 minZoom / maxZoom 一致。
    public static let zoomRange: ClosedRange<CGFloat> = 0.25...2
    public static let fitPadding: CGFloat = 0.1

    private var storedDocument: GraphDocument
    public var document: GraphDocument {
        get { storedDocument }
        set {
            let next = Self.normalizedDocument(newValue)
            let viewportChanged = viewport != (next.viewport ?? Viewport())
            let graphChanged = storedDocument.nodes != next.nodes || storedDocument.edges != next.edges
            storedDocument = next
            if graphChanged { rebuildScene() }
            if viewportChanged { updateViewportDisplay() }
            if graphChanged { setSelection(nodes: selectedNodeIDs, edge: selectedEdgeID) }
            if viewportChanged { delegate?.canvas(self, viewportChanged: viewport) }
        }
    }
    public weak var delegate: GraphCanvasDelegate? {
        didSet { if oldValue !== delegate { reloadBodyViews() } }
    }
    public var registry: NodeRegistry { didSet { rebuildScene(reloadAll: true, reloadBodies: true) } }
    public var runState: [String: RunStatus] = [:] {
        didSet {
            for id in Set(oldValue.keys).union(runState.keys) where oldValue[id] != runState[id] { invalidate(item: .node(id)) }
        }
    }
    public var theme: GraphCanvasTheme {
        didSet {
            badges = CanvasBadges(theme: theme)
            gridTile = CanvasGridTile(theme: theme)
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
    var bodies: [String: CanvasBodyHost] = [:]
    var requestedBodies: Set<String> = []
    private var canvasTrackingArea: NSTrackingArea?
    private var spaceHeld = false
    private var panDrag: (button: Int, lastPoint: CGPoint)?

    public init(document: GraphDocument = GraphDocument(), registry: NodeRegistry, theme: GraphCanvasTheme = GraphCanvasTheme()) {
        storedDocument = Self.normalizedDocument(document)
        self.registry = registry
        self.theme = theme
        scene = CanvasScene(document: document, registry: registry, theme: theme)
        badges = CanvasBadges(theme: theme)
        gridTile = CanvasGridTile(theme: theme)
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
        refreshHover()
    }

    /// 节点在画布坐标中的外框：宽取 width → style.width → 定义默认宽；高取 height → style.height → 占位高。
    public func frame(of node: GraphNode) -> CGRect {
        CanvasScene.frame(of: node, definition: registry.definition(node.data.defId), theme: theme)
    }

    /// 选中态不入文档；PC00 的代理只接收节点 ID，选中的连线另由 `selectedEdgeID` 提供。
    public func setSelection(nodes: Set<String>, edge: String? = nil) {
        let nodes = nodes.filter { scene.nodeByID[$0] != nil }
        let edge = nodes.isEmpty ? edge.flatMap { scene.edgeByID[$0] == nil ? nil : $0 } : nil
        let previousNodes = selectedNodeIDs, previousEdge = selectedEdgeID
        guard previousNodes != nodes || previousEdge != edge else { return }
        selectedNodeIDs = nodes
        selectedEdgeID = edge
        for id in nodes.symmetricDifference(previousNodes) { invalidate(item: .node(id)) }
        if previousEdge != edge {
            if let previousEdge { invalidate(item: .edge(previousEdge)) }
            if let edge { invalidate(item: .edge(edge)) }
        }
        if previousNodes != nodes { delegate?.canvas(self, selectionChanged: nodes) }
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
        scene = CanvasScene(document: storedDocument, old: reloadAll ? nil : old, registry: registry, theme: theme)
        if reloadAll {
            needsDisplay = true
        } else {
            let newOrder = scene.nodes.map(\.id), oldOrder = old.nodes.map(\.id)
            let newEdges = scene.edges.map(\.id), oldEdges = old.edges.map(\.id)
            // 插入/删除不算重排；真正重排时，相对遮挡可能改变。
            let nodesReordered = newOrder.filter { old.nodeByID[$0] != nil } != oldOrder.filter { scene.nodeByID[$0] != nil }
            let edgesReordered = newEdges.filter { old.edgeByID[$0] != nil } != oldEdges.filter { scene.edgeByID[$0] != nil }
            for node in old.nodes where nodesReordered || scene.nodeByID[node.id]?.node != node.node { invalidate(canvasRect: node.paintBounds) }
            for node in scene.nodes where nodesReordered || old.nodeByID[node.id]?.node != node.node { invalidate(canvasRect: node.paintBounds) }
            for edge in old.edges where edgesReordered || scene.edgeByID[edge.id]?.path !== edge.path { invalidateEdge(edge) }
            for edge in scene.edges where edgesReordered || old.edgeByID[edge.id]?.path !== edge.path { invalidateEdge(edge) }
            // 参数、尺寸与旁路变化不会重建正在编辑的表单。其提供方持有绑定，必要时显式刷新。
            for id in Array(requestedBodies) where old.nodeByID[id]?.node.data.defId != scene.nodeByID[id]?.node.data.defId {
                removeBody(for: id)
            }
        }
        if reloadBodies { reloadBodyViews() } else { updateBodyViews(geometryChanged: true) }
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
        if let window {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
        }
        resetInput()
        super.viewWillMove(toWindow: newWindow)
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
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

    public override func scrollWheel(with event: NSEvent) { scrollCanvas(with: event) }
    public override func magnify(with event: NSEvent) {
        let point = point(for: event)
        updateHover(at: point)
        zoom(byMagnification: event.magnification, anchor: point)
    }

    public override func keyDown(with event: NSEvent) {
        if event.keyCode == 49 && event.modifierFlags.intersection([.command, .control, .option]).isEmpty { spaceHeld = true }
        else { super.keyDown(with: event) }
    }
    public override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 && spaceHeld { spaceHeld = false }
        else { super.keyUp(with: event) }
    }
    public override func resignFirstResponder() -> Bool {
        spaceHeld = false
        return super.resignFirstResponder()
    }

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = point(for: event)
        if spaceHeld { panDrag = (event.buttonNumber, point); return }
        updateHover(at: point)
        switch hoveredItem {
        case .node(let id): setSelection(nodes: [id])
        case .port(let port): setSelection(nodes: [port.nodeID])
        case .edge(let id): setSelection(nodes: [], edge: id)
        case nil: setSelection(nodes: [])
        }
    }
    public override func mouseDragged(with event: NSEvent) { dragViewport(with: event) }
    public override func mouseUp(with event: NSEvent) { endPan(with: event) }

    public override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 { panDrag = (2, point(for: event)) }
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
        spaceHeld = false
        panDrag = nil
        updateHover(at: nil)
    }
}
