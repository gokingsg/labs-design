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

    init(model: CanvasPageModel? = nil, initialSearch: String = "", initialInspector: Bool? = nil) {
        _model = StateObject(wrappedValue: model ?? CanvasPageModel())
        _search = State(initialValue: initialSearch)
        _inspectorOverride = State(initialValue: initialInspector)
    }

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < Labs.narrowWidth + Labs.cardWidth
            let showInspector = inspectorOverride ?? !compact
            // 运行器接入后（集成，2026-12-08）：没运行过时不显示计数条，不展示假计数。
            let status: [String: RunStatus]? = model.runs.statuses.isEmpty ? nil : model.runs.statuses
            PageScaffold {
                CanvasToolbar(model: model, compact: compact, showInspector: showInspector, status: status,
                              toggleInspector: { inspectorOverride = !showInspector },
                              confirmClear: { confirmClear = true })
            } content: {
                HStack(spacing: 0) {
                    CanvasPalette(query: $search, addNode: { model.addAtCenter($0) },
                                  addTemplate: { model.insertTemplate($0) })
                        .frame(width: Labs.searchWidth + Labs.gridGap)
                    separator
                    CanvasSurface(model: model, status: status ?? [:])
                        .onDrop(of: [CanvasNodeDrag.type], delegate: CanvasNodeDrop(model: model))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
            Button("清空画布", role: .destructive) { model.clear() }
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

    private var editor = GraphEditor()
    let runs: CanvasRunController
    private var bag: Set<AnyCancellable> = []

    init(environment: CanvasRunEnvironment? = nil) {
        runs = CanvasRunController(environment: environment ?? .live())
        runs.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
            self?.scheduleBodyHeights()
        }.store(in: &bag)
        runs.applyPatches = { [weak self] patches in self?.applyRunPatches(patches) }
        runs.notify = { [weak self] text in self?.showNotice(text) }
    }
    var document: GraphDocument { editor.document }
    @Published private(set) var selection: Set<String> = []
    @Published private(set) var notice: Notice?
    private weak var canvasView: GraphCanvasView?

    var canUndo: Bool { editor.canUndo }
    var canRedo: Bool { editor.canRedo }

    func attach(_ view: GraphCanvasView) {
        canvasView = view
        view.delegate = self
        view.document = document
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

    func updateBodyHeights() {
        guard let canvasView else { return }
        canvasView.contentHeights = bodyHeights.heights(for: self, inset: canvasView.theme.contentInset)
    }

    @discardableResult
    func apply(_ command: GraphCommand) -> Bool {
        do {
            guard try editor.apply(command) else { return false }
            refresh()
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
        // 平移/缩放不触发 SwiftUI 重绘，也不进入撤销历史。
        editor.setViewport(viewport)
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
        refresh()
        view.setSelection(nodes: ids)
        selection = ids
    }
    func canvasUndo(_ view: GraphCanvasView) { undo() }
    func canvasRedo(_ view: GraphCanvasView) { redo() }
    func canvas(_ view: GraphCanvasView, connectionRejected reason: String) { showNotice(reason) }

    func undo() { if editor.undo() { refresh() } }
    func redo() { if editor.redo() { refresh() } }

    private func refresh() {
        objectWillChange.send()
        canvasView?.document = document
        scheduleBodyHeights()
        runs.prune(to: Set(document.nodes.map(\.id)))
        let remaining = selection.intersection(document.nodes.map(\.id))
        if selection != remaining { selection = remaining }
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

    private func add(_ id: String, at point: CGPoint) -> Bool {
        guard !NodeCatalog.isInternal(id), let definition = NodeCatalog.standard.definition(id),
              definition.executor != .unavailable else { return false }
        let node = NodeCatalog.makeNode(definitionID: id, position: point)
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

    func simulate() { runs.simulate(document) }
    func runNode(_ id: String) { runs.runNode(id, in: document) }

    /// 运行写回的参数（nil 表示删除该键）合成一条命令；节点已被删除的跳过。
    private func applyRunPatches(_ patches: [String: [String: JSONValue?]]) {
        let commands: [GraphCommand] = patches.sorted { $0.key < $1.key }.compactMap { id, patch in
            guard let node = document.nodes.first(where: { $0.id == id }) else { return nil }
            let params = RunOutcome.applying(patch: patch, to: node.data.params)
            return params == node.data.params ? nil : .setParams(id, params)
        }
        guard !commands.isEmpty else { return }
        apply(commands.count == 1 ? commands[0] : .batch(commands))
    }

    func setBypass(_ id: String, enabled: Bool) { apply(.setBypass([id], enabled)) }
    func deleteSelection() { apply(.removeNodes(selection)) }
    func clear() { apply(.batch([.removeNodes(Set(document.nodes.map(\.id))), .disconnect(Set(document.edges.map(\.id)))])) }
}

private struct CanvasSurface: NSViewRepresentable {
    let model: CanvasPageModel
    let status: [String: RunStatus]

    func makeNSView(context: Context) -> GraphCanvasView {
        let view = GraphCanvasView(registry: NodeCatalog.standard, theme: Self.theme)
        model.attach(view)
        return view
    }

    func updateNSView(_ view: GraphCanvasView, context: Context) {
        if view.runState != status { view.runState = status }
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
        theme.reviewFill = NSColor(Labs.warningSoft)
        theme.errorFill = NSColor(Labs.errorSoft)
        theme.doneInk = NSColor(Labs.success)
        theme.reviewInk = NSColor(Labs.warning)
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
        Task { @MainActor in
            if let id = await CanvasNodeDrag.definitionID(from: provider) { model.dropNode(id, atViewPoint: point) }
        }
        return true
    }
}
