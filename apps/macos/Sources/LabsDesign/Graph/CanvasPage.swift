import AppKit
import Combine
import LabsGraphCanvas
import LabsGraphCore
import LabsGraphRunner
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct CanvasPage: View {
    @StateObject private var model: CanvasPageModel
    @State private var search: String
    @State private var inspectorOverride: Bool?
    @State private var confirmClear = false
    private let bindWorkspace: Bool

    init(model: CanvasPageModel? = nil, initialSearch: String = "", initialInspector: Bool? = nil,
         bindWorkspace: Bool = !CanvasDataDirectory.isTesting) {
        self.bindWorkspace = bindWorkspace
        _model = StateObject(wrappedValue: model ?? CanvasPageModel())
        _search = State(initialValue: initialSearch)
        _inspectorOverride = State(initialValue: initialInspector)
    }

    var body: some View {
        if bindWorkspace { content.modifier(CanvasWorkspaceBinding(canvas: model)) }
        else { content }
    }

    private var content: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < Labs.narrowWidth + Labs.cardWidth
            // 属性栏默认收起（用户决定 2026-12-10）；查看运行回放时仍展开。
            let showInspector = inspectorOverride ?? (model.replay != nil)
            // 运行器接入后（集成，2026-12-08）：没运行过时不显示计数条，不展示假计数。
            let status: [String: RunStatus]? = model.runs.statuses.isEmpty ? nil : model.runs.statuses
            PageScaffold {
                CanvasToolbar(model: model, compact: compact, showInspector: showInspector, status: status,
                              toggleInspector: { inspectorOverride = !showInspector },
                              confirmClear: { confirmClear = true })
                CanvasReplayBanner(model: model)
            } content: {
                HStack(spacing: 0) {
                    CanvasSidebar(initialQuery: search, addNode: { model.addAtCenter($0) }, addTemplate: { model.insertTemplate($0) }) {
                        CanvasSurface(model: model, status: status ?? [:], onInspectNode: { inspectorOverride = true })
                            .id("\(model.projectID ?? "")|\(model.workflowName)")
                            .onDrop(of: [CanvasNodeDrag.type], delegate: CanvasNodeDrop(model: model))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if showInspector && !compact { separator; inspector }
                }
                .overlay(alignment: .trailing) {
                    if showInspector && compact {
                        HStack(spacing: 0) { separator; inspector }
                    }
                }
                .overlay(alignment: .bottom) {
                    if let notice = model.notice {
                        LabsToast(text: notice.text).id(notice.id).padding(.bottom, Labs.gridGap)
                            .allowsHitTesting(false)
                            .task(id: notice.id) {
                                try? await Task.sleep(for: .seconds(3))
                                if !Task.isCancelled { model.dismissNotice(notice.id) }
                            }
                    }
                }
            }
        }
        .alert("清空画布？", isPresented: $confirmClear) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { model.clear() }
        } message: {
            Text("将删除所有节点及连线。可通过「更多 → 撤销」恢复。")
        }
    }

    private var separator: some View {
        Rectangle().fill(Labs.hairline).frame(width: Labs.hairlineWidth)
    }

    private var inspector: some View {
        CanvasInspector(model: model).frame(width: Labs.cardWidth)
    }
}

@MainActor
final class CanvasPageModel: ObservableObject, @preconcurrency GraphCanvasDelegate {
    struct Notice { let id = UUID(); let text: String }

    let sessions: CanvasSessions
    private(set) var session: CanvasProjectSession
    private var editor: CanvasProjectEditor {
        get { session.editor }
        set { session.editor = newValue }
    }
    var runs: CanvasRunController { session.runs }
    var projectID: String? { session.projectID }
    /// 当前画布在项目文件夹里的名称（docs/20）。接入多画布前固定为「主视觉」。
    var workflowName: String { session.workflow }
    /// 每个项目上次打开的工作流（键为项目 ID，未归属项目为空串）。
    var lastWorkflow: [String: String] = [:]
    /// 应用持有的项目与素材入口。节点体由独立的 NSHostingView 承载、预览窗是 sheet，都继承不到根视图环境，
    /// 因此画布内的界面一律经这里取，不用 @EnvironmentObject（A4 核对指出）。测试未接入时为 nil。
    private(set) weak var library: ProjectLibrary?

    func attach(library: ProjectLibrary) {
        guard self.library !== library else { return }
        self.library = library
        sessions.projectFolder = { [weak library] id in try? library?.folder(id) }
        let resolver = library.assetResolver
        runs.resolveAsset = resolver?.dataURL
        CanvasBodyImageLoader.setAssetResolver(resolver?.fileURL)
    }
    var saveStatus: CanvasProjectSession.SaveStatus { session.saveStatus }
    @Published var projects: [Project] = []
    @Published var replay: CanvasReplay?
    var runNodeToReveal: String?
    private var bag: Set<AnyCancellable> = []
    private var sessionBag: Set<AnyCancellable> = []
    private var syncingViewport = false

    init(environment: CanvasRunEnvironment? = nil, dataDirectory: URL? = CanvasDataDirectory.live,
         jobs: CanvasJobs? = nil) {
        var runEnvironment = environment ?? .live()
        if let dataDirectory, environment == nil {
            runEnvironment.historyDirectory = dataDirectory.appendingPathComponent("history", isDirectory: true)
        }
        if CanvasDataDirectory.isTesting, dataDirectory == nil, environment == nil {
            runEnvironment.historyDirectory = CanvasDataDirectory.testScratch.appendingPathComponent("inert-history", isDirectory: true)
        }
        sessions = CanvasSessions(root: dataDirectory, jobs: jobs ?? (dataDirectory == CanvasDataDirectory.live
            ? CanvasJobs.appDefault() : CanvasJobs(root: dataDirectory)), environment: runEnvironment)
        session = sessions.session(nil)
        observeSession()
        restoreWorkflowOutputs()
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .merge(with: NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)
                .filter { Self.shouldFlushOnClose($0.object as? NSWindow) })
            .sink { [weak self] _ in self?.flushDrafts() }.store(in: &bag)
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in self?.sessions.releaseLocks() }.store(in: &bag)
    }

    /// 不在关闭 WebKit 离屏窗口、工具面板或弹窗时同步保存所有工作流。
    static func shouldFlushOnClose(_ window: NSWindow?) -> Bool {
        guard let window, !(window is NSPanel), window.sheetParent == nil else { return false }
        return window.styleMask.contains(.titled)
    }

    func activate(_ next: CanvasProjectSession) {
        session = next
        replay = nil
        runNodeToReveal = nil
        select([])
        observeSession()
        restoreWorkflowOutputs()
        refresh()
    }

    /// 打开项目画布时带回各节点最近一次的结果（sea flow 画板的结果随工作流保存）；
    /// 本会话已有结果或正在运行时不动。
    private func restoreWorkflowOutputs() {
        guard !runs.isRunning, runs.outputs.isEmpty else { return }
        let stored = workflowOutputs()
        if !stored.isEmpty { runs.restoreStoredOutputs(stored) }
    }

    private func observeSession() {
        sessionBag.removeAll()
        session.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &sessionBag)
        runs.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
            self?.scheduleBodyHeights()
        }.store(in: &sessionBag)
        session.didApplyPatches = { [weak self, weak session] in
            guard let self, self.session === session else { return }
            self.refresh()
        }
        runs.notify = { [weak self, weak session] text in
            guard let self, self.session === session else { return }
            self.showNotice(text)
        }
        if let text = session.loadNotice { showNotice(text) }
    }

    func select(_ ids: Set<String>) {
        selection = ids
        canvasView?.setSelection(nodes: ids)
    }

    func replaceDraft(_ next: GraphDocument) {
        editor.replace(next)
        select([])
        runs.restoreStoredOutputs([:])
        refresh(savedChange: true)
    }

    func revealRunNode(in view: GraphCanvasView) {
        guard canvasView === view, !view.bounds.isEmpty, let id = runNodeToReveal,
              let node = document.nodes.first(where: { $0.id == id }) else { return }
        runNodeToReveal = nil
        guard let viewport = CanvasRecordCamera.viewport(toReveal: node, in: view) else { return }
        var displayed = document
        displayed.viewport = viewport
        // 历史定位是临时呈现，不覆盖用户草稿的视口。此后用户手动平移/缩放照常保存。
        syncingViewport = true
        view.document = displayed
        syncingViewport = false
    }

    private func updateCanvasDocument() {
        syncingViewport = true
        canvasView?.document = document
        syncingViewport = false
    }
    var document: GraphDocument { editor.document }
    @Published private(set) var selection: Set<String> = []
    @Published private(set) var notice: Notice?
    private weak var canvasView: GraphCanvasView?

    var canUndo: Bool { editor.canUndo }
    var canRedo: Bool { editor.canRedo }

    /// 画布隐藏时交出键盘焦点（焦点在画布或节点体输入框里时）。
    func resignKeyboard() {
        guard let view = canvasView, let window = view.window,
              let responder = window.firstResponder as? NSView, responder === view || responder.isDescendant(of: view) else { return }
        window.makeFirstResponder(nil)
    }

    func attach(_ view: GraphCanvasView) {
        canvasView = view
        view.delegate = self
        updateCanvasDocument()
        view.setSelection(nodes: selection)
        updateBodyHeights()
    }

    /// 节点自然高度：文档或运行态变化后合并到下一轮主队列再量，避免同一轮多次重排。
    let bodyHeights = CanvasBodyHeights()
    private var heightsScheduled = false

    func scheduleBodyHeights() {
        guard !heightsScheduled else { return }
        heightsScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.heightsScheduled = false
                self.updateBodyHeights()
            }
        }
    }

    /// 节点体从实际渲染回报自然高度（见 CanvasBodyHeights.rendered）。
    func reportBodyHeight(_ id: String, _ height: CGFloat) {
        if bodyHeights.report(id, height: height) { scheduleBodyHeights() }
    }

    func updateBodyHeights() {
        guard let canvasView else { return }
        canvasView.contentHeights = bodyHeights.heights(for: self, inset: canvasView.theme.contentInset)
    }

    @discardableResult
    func apply(_ command: GraphCommand) -> Bool {
        do {
            guard try editor.apply(command) else { return false }
            refresh(savedChange: true)
            return true
        } catch {
            showNotice(error.localizedDescription)
            return false
        }
    }

    func canvas(_ view: GraphCanvasView, apply command: GraphCommand) { apply(command) }
    func canvas(_ view: GraphCanvasView, bodyViewFor node: GraphNode) -> NSView? {
        CanvasBodyFactory.make(for: node, model: self)
    }

    lazy var bodyEdits = CanvasBodyEdits(model: self)

    func generateFromBody(_ id: String) {
        bodyEdits.flush()
        guard let node = document.nodes.first(where: { $0.id == id }), !node.data.bypass else { return }
        runNode(id)
    }

    func selectBodyCandidate(_ id: String, index: Int?) {
        if let index {
            updateParams(id, patch: ["selectedCand": .number(Double(index))])
        } else if let node = document.nodes.first(where: { $0.id == id }), !node.data.bypass {
            var params = node.data.params
            params.removeValue(forKey: "selectedCand")
            apply(.setParams(id, params))
        }
    }

    func setBodyImageSource(_ id: String, port: String, value: JSONValue, from source: GraphEdge? = nil) {
        guard let node = document.nodes.first(where: { $0.id == id }), !node.data.bypass else { return }
        let old = Set(document.edges.filter { $0.target == id && $0.targetHandle == port }.map(\.id))
        if old.isEmpty, source == nil { updateParams(id, patch: [port: value]); return }
        var changes: [GraphCommand] = [.disconnect(old), .setParams(id, node.data.params.merging([port: value]) { _, next in next })]
        if let source { changes.append(.connect(source)) }
        apply(.batch(changes))
    }

    func deriveBodyNode(from id: String, candidate: Int? = nil) {
        guard let source = document.nodes.first(where: { $0.id == id }), !source.data.bypass,
              let derivation = CanvasBodyDerivation(source: source) else { return }
        if derivation.definition == "io.image",
           let edge = document.edges.first(where: { edge in
               edge.source == id && document.nodes.contains { $0.id == edge.target && $0.data.defId == "io.image" }
           }) {
            if let canvasView { canvasView.setSelection(nodes: [edge.target]) }
            else { selection = [edge.target] }
            return
        }
        apply(derivation.command(source: source, candidate: candidate))
    }
    func canvas(_ view: GraphCanvasView, selectionChanged ids: Set<String>) { selection = ids }
    func canvas(_ view: GraphCanvasView, viewportChanged viewport: Viewport) {
        // 平移/缩放不进入撤销历史；过滤设置整份草稿时的回声。
        guard !syncingViewport, viewport != document.viewport else { return }
        editor.setViewport(viewport)
        session.viewportChanged()
    }

    // PC03 编辑交互：画布识别快捷键后交给宿主，撤销历史与剪贴板都在 GraphEditor（集成接线，2026-12-08）。
    private var clipboard: GraphClipboard?
    func canvasCopy(_ view: GraphCanvasView, selection: Set<String>) {
        guard !selection.isEmpty else { return }
        clipboard = editor.copy(selection)
    }
    func canvasPaste(_ view: GraphCanvasView) {
        guard let clipboard else { return }
        let ids = Set(editor.paste(clipboard))
        guard !ids.isEmpty else { return }
        refresh(savedChange: true)
        view.setSelection(nodes: ids)
        selection = ids
    }
    func canvasUndo(_ view: GraphCanvasView) { undo() }
    func canvasRedo(_ view: GraphCanvasView) { redo() }
    func canvas(_ view: GraphCanvasView, connectionRejected reason: String) { showNotice(reason) }

    /// 一键整理布局（PC14）；运行中不可用。
    func tidyLayout(selectionOnly: Bool) {
        guard !runs.isRunning else { return }
        canvasView?.tidyLayout(selectionOnly: selectionOnly)
    }

    func undo() { if editor.undo() { refresh(savedChange: true) } }
    func redo() { if editor.redo() { refresh(savedChange: true) } }

    private func refresh(savedChange: Bool = false) {
        objectWillChange.send()
        updateCanvasDocument()
        scheduleBodyHeights()
        if !runs.isRunning { runs.prune(to: Set(document.nodes.map(\.id))) }
        let remaining = selection.intersection(document.nodes.map(\.id))
        if selection != remaining { selection = remaining }
        if savedChange { session.changed() }
    }

    func showNotice(_ text: String) { notice = Notice(text: text) }
    func dismissNotice(_ id: UUID) { if notice?.id == id { notice = nil } }

    @discardableResult
    func addAtCenter(_ id: String) -> Bool {
        guard let view = canvasView else { return false }
        let center = view.canvasPoint(fromView: CGPoint(x: view.bounds.midX, y: view.bounds.midY))
        // App.jsx：以视口中央为基准，x 左移 100，再四舍五入。
        return add(id, at: CGPoint(x: floor(center.x - 100 + 0.5), y: floor(center.y + 0.5)))
    }

    @discardableResult
    func dropNode(_ id: String, atViewPoint point: CGPoint) -> Bool {
        guard let view = canvasView, view.bounds.contains(point) else { return false }
        return add(id, at: view.canvasPoint(fromView: point))
    }

    /// 新放置的节点按内容需要放宽（不改已有节点与模板布局）。
    nonisolated static func placedNode(_ definitionID: String, at point: CGPoint) -> GraphNode {
        var node = NodeCatalog.makeNode(definitionID: definitionID, position: point)
        let width = node.style?.width ?? 0
        if width < Double(Labs.nodePlacedMinimumWidth) {
            node.style = NodeStyle(width: Double(Labs.nodePlacedMinimumWidth), height: node.style?.height, extra: node.style?.extra ?? [:])
        }
        return node
    }

    private func add(_ id: String, at point: CGPoint) -> Bool {
        guard !NodeCatalog.isInternal(id), let definition = NodeCatalog.standard.definition(id),
              definition.executor != .unavailable else { return false }
        let node = Self.placedNode(id, at: point)
        guard apply(.addNodes([node])) else { return false }
        canvasView?.setSelection(nodes: [node.id])
        return true
    }

    func insertTemplate(_ template: GraphTemplate) {
        let view = canvasView
        let center = view.map { $0.canvasPoint(fromView: CGPoint(x: $0.bounds.midX, y: $0.bounds.midY)) } ?? .zero
        let rightEdge = document.nodes.map { node in
            view?.frame(of: node).maxX ?? node.position.x + (node.width ?? node.style?.width ?? 0)
        }.max()
        let origin = CGPoint(x: rightEdge.map { max(center.x, $0 + Labs.gridGap) } ?? center.x, y: center.y)
        let insert = template.makeDocument(origin: origin)
        guard apply(.batch([.addNodes(insert.nodes)] + insert.edges.map(GraphCommand.connect))) else { return }
        view?.zoomToFit()
    }

    func updateParams(_ id: String, patch: [String: JSONValue]) {
        guard let node = document.nodes.first(where: { $0.id == id }), !node.data.bypass,
              let definition = NodeCatalog.standard.definition(node.data.defId), definition.executor != .unavailable else { return }
        apply(.setParams(id, node.data.params.merging(patch) { _, new in new }))
    }

    // MARK: - 运行（PC05a 接线）

    func runGraph() { bodyEdits.flush(); replay = nil; runs.runGraph(document) }
    func runNode(_ id: String) { bodyEdits.flush(); replay = nil; runs.runNode(id, in: document) }

    func setBypass(_ id: String, enabled: Bool) { apply(.setBypass([id], enabled)) }
    func deleteSelection() { apply(.removeNodes(selection)) }
    func clear() { apply(.batch([.removeNodes(Set(document.nodes.map(\.id))), .disconnect(Set(document.edges.map(\.id)))])) }
}

private struct CanvasSurface: NSViewRepresentable {
    let model: CanvasPageModel
    let status: [String: RunStatus]
    let onInspectNode: () -> Void

    func makeNSView(context: Context) -> GraphCanvasView {
        let view = GraphCanvasView(registry: NodeCatalog.standard, theme: Self.theme)
        view.onInspectNode = onInspectNode
        model.attach(view)
        return view
    }

    func updateNSView(_ view: GraphCanvasView, context: Context) {
        view.onInspectNode = onInspectNode
        if view.runState != status { view.runState = status }
        model.revealRunNode(in: view)
    }

    private static var theme: GraphCanvasTheme {
        var theme = GraphCanvasTheme(background: NSColor(Labs.subtle), nodeFill: NSColor(Labs.paper),
                                     nodeStroke: NSColor(Labs.hairline), nodeCornerRadius: Labs.radiusL)
        theme.ink = NSColor(Labs.ink)
        theme.mutedInk = NSColor(Labs.muted)
        theme.hoverStroke = NSColor(Labs.quiet)
        theme.accent = NSColor(Labs.link)
        theme.bypassFill = NSColor(Labs.sidebar)
        theme.bypassStroke = NSColor(Labs.quiet)
        theme.unavailableFill = NSColor(Labs.wash)
        theme.unavailableBadgeInk = NSColor(Labs.muted)
        theme.unavailableBadgeFill = NSColor(Labs.hairline)
        theme.unavailablePort = NSColor(Labs.quiet)
        theme.badgeFill = NSColor(Labs.wash)
        theme.runningFill = NSColor(Labs.accentSoft)
        theme.doneFill = NSColor(Labs.successSoft)
        theme.errorFill = NSColor(Labs.errorSoft)
        theme.doneInk = NSColor(Labs.success)
        theme.errorInk = NSColor(Labs.error)
        theme.dividerWidth = Labs.hairlineWidth
        return theme
    }
}

private struct CanvasNodeDrop: DropDelegate {
    let model: CanvasPageModel

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .copy) }

    func performDrop(info: DropInfo) -> Bool {
        guard let provider = info.itemProviders(for: [CanvasNodeDrag.type]).first else { return false }
        // DropInfo 与 flipped GraphCanvasView 都以接收视图左上角为原点。
        let point = info.location
        let project = model.projectID
        Task { @MainActor in
            if let id = await CanvasNodeDrag.definitionID(from: provider), project == model.projectID {
                model.dropNode(id, atViewPoint: point)
            }
        }
        return true
    }
}
