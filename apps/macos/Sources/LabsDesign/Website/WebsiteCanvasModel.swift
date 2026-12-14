import Foundation
import LabsProjectStore
import LabsWebsiteCore
import SwiftUI

// WC00b · 网站画布界面模型（docs/22 §3.7）。WC05、WC06、WC07 只通过它读写草稿与状态。
// 本文件由集成负责人维护，各卡不得修改；需要新状态或新方法时停下并在验收记录里说明。

@MainActor
final class WebsiteCanvasModel: ObservableObject {
    enum Stage: String, CaseIterable, Identifiable {
        case wireframe, content, design
        var id: String { rawValue }
        var title: String {
            switch self {
            case .wireframe: "白模"
            case .content: "内容"
            case .design: "设计"
            }
        }
        var hint: String {
            switch self {
            case .wireframe: "插入区块，调整布局、对齐与元素"
            case .content: "按元素填写文案、链接与图片"
            case .design: "实时预览，保存版本时检查双宽"
            }
        }
    }

    /// 抽屉面板（docs/22 §7.2）：图标栏随阶段变化，见 `panels(for:)`。
    enum DrawerPanel: String, CaseIterable, Identifiable {
        case blocks, assets, references, styles
        var id: String { rawValue }
        var title: String {
            switch self {
            case .blocks: "模块"
            case .assets: "素材"
            case .references: "参考"
            case .styles: "风格"
            }
        }
        /// 各阶段图标栏里的面板，顺序即图标栏顺序。发布弹窗保留设计阶段的抽屉。
        static func panels(for stage: Stage) -> [DrawerPanel] {
            switch stage {
            case .wireframe: [.blocks, .references]
            case .content: [.assets, .references]
            case .design: [.styles, .assets]
            }
        }
        var symbol: String {
            switch self {
            case .blocks: "square.grid.2x2"
            case .assets: "photo.on.rectangle"
            case .references: "globe"
            case .styles: "paintpalette"
            }
        }
    }

    enum RenderState: Equatable {
        case idle
        case running(WebsiteRenderProgress)
        case failed(String)
        case finished(String)     // 版本 id
        var isRunning: Bool { if case .running = self { true } else { false } }
    }

    /// AI 助手（WC18）的运行状态。
    enum AgentState: Equatable {
        case idle
        case running(WebsiteAgentTask)
        case failed(String)
        var isRunning: Bool { if case .running = self { true } else { false } }
    }

    enum SourceState: Equatable {
        case idle
        case running(WebsiteSourceProgress)
        case failed(String)
        var isRunning: Bool { if case .running = self { true } else { false } }
    }

    /// 当前项目里可供网站引用的图片素材。
    struct ProjectImage: Identifiable, Equatable {
        var record: AssetRecord
        var reference: String     // asset:<项目ID>/<素材ID>
        var fileURL: URL
        var id: String { record.id }
        /// 本素材所在的网站分组（`网站分组:` 标签）。
        var groups: [String] { record.tags.compactMap(WebsiteAssetGroupTag.group(of:)) }
    }

    // MARK: 状态

    let contentEdits = WebsiteContentEdits()
    @Published var pendingRemoval: WebsiteBlock?

    func incomingLinks(to id: String) -> [String] {
        draft.displayed.blocks.filter { block in
            block.id != id && block.elements.contains { element in
                (element.kind == .button && element.href == "#" + id) ||
                element.items.contains { $0.href == "#" + id }
            }
        }.map(\.name)
    }

    func requestRemoval(_ block: WebsiteBlock) {
        if !incomingLinks(to: block.id).isEmpty { pendingRemoval = block }
        else { apply(.removeBlock(block.id)) }
    }

    let designChat = WebsiteDesignChat()
    let canvasDrag = WebsiteCanvasDragSession()
    @Published private(set) var project: WebsiteProject?
    @Published private(set) var draft = WebsiteDraft()
    /// 收起时保持收起；已展开的面板不可用时才切到新阶段的第一个面板。
    @Published var stage: Stage = .wireframe {
        didSet {
            guard stage != oldValue else { return }
            if oldValue == .content { contentEdits.flush(self) }
            if oldValue == .design { invalidateFill(); designChat.cancel() }
            canvasDrag.cancel()
            if let drawer, !drawerPanels.contains(drawer) { self.drawer = drawerPanels.first }
        }
    }
    @Published var selection = WebsiteSelection()
    @Published var viewport: Int = WebsiteWidths.desktop
    @Published var zoom: Double = 0.62
    @Published var drawer: DrawerPanel? = nil
    /// 当前阶段图标栏里的面板。
    var drawerPanels: [DrawerPanel] { DrawerPanel.panels(for: stage) }
    @Published private(set) var issues: [WebsiteIssue] = []
    @Published private(set) var images: [ProjectImage] = []
    @Published private(set) var versions: [WebsiteVersionRecord] = []
    @Published private(set) var exports: [WebsiteExportRecord] = []
    @Published private(set) var renderState: RenderState = .idle
    @Published private(set) var hasUnsavedChanges = false
    @Published private(set) var readOnly = false
    /// 本项目采集的网页来源（docs/22 §7），新的在前。
    @Published private(set) var sources: [WebsiteSource] = []
    @Published private(set) var sourceState: SourceState = .idle
    @Published private(set) var agentState: AgentState = .idle
    /// 等待用户预览、采用或放弃的 AI 结果；采用或放弃后清空。
    @Published private(set) var agentSuggestion: WebsiteAgentResult?
    /// 交给 pi 的模型名；空为 pi 默认模型。记在本机偏好里，下次打开沿用。
    @Published var agentModel = UserDefaults.standard.string(forKey: WebsiteCanvasModel.agentModelKey) ?? "" {
        didSet { UserDefaults.standard.set(agentModel, forKey: Self.agentModelKey) }
    }
    static let agentModelKey = "website.agentModel"
    /// 本机 pi 可用的模型（`provider/model`）；`loadAgentModels()` 读取。
    @Published private(set) var agentModels: [String] = []
    /// 最近一次操作的错误，界面显示后调用 `clearError()`。
    @Published private(set) var lastError: String?

    private var undoStack: [WebsiteDraft] = []
    private var redoStack: [WebsiteDraft] = []
    private var ids: WebsiteIDGenerator
    private var saveTask: Task<Void, Never>?

    let store: any WebsiteStoring
    private let makePipeline: @MainActor () -> any WebsitePipelining
    private let exporter: any WebsiteExporting
    private lazy var pipeline: any WebsitePipelining = makePipeline()
    private let sourceStore: (any WebsiteSourceStoring)?
    private let makeCapturer: (@MainActor () -> any WebsiteSourceCapturing)?
    private lazy var capturer: (any WebsiteSourceCapturing)? = makeCapturer?()
    private let inferrer: (any WebsiteWireframeInferring)?
    private var captureTask: Task<WebsiteSource, Error>?
    private let agentPlanner: (any WebsiteAgentPlanning)?
    private let agentRunner: (any WebsiteAgentRunning)?
    private var agentTask: Task<WebsiteAgentResult, Error>?
    private var agentSourceID: String?
    private var agentBaseBlocks: [WebsiteBlock]?
    /// 自动保存的防抖间隔；测试可设为 0。
    var saveDelay: Duration = .milliseconds(800)

    /// 来源相关依赖可为空（旧测试与未接线时）：为空时来源功能不可用，`canCaptureSources` 为 false。
    init(store: any WebsiteStoring, pipeline: @escaping @MainActor () -> any WebsitePipelining,
         exporter: any WebsiteExporting, ids: WebsiteIDGenerator = .random,
         sources: (any WebsiteSourceStoring)? = nil,
         capturer: (@MainActor () -> any WebsiteSourceCapturing)? = nil,
         inferrer: (any WebsiteWireframeInferring)? = nil,
         agentPlanner: (any WebsiteAgentPlanning)? = nil,
         agentRunner: (any WebsiteAgentRunning)? = nil) {
        self.store = store; self.makePipeline = pipeline; self.exporter = exporter; self.ids = ids
        self.sourceStore = sources; self.makeCapturer = capturer; self.inferrer = inferrer
        self.agentPlanner = agentPlanner; self.agentRunner = agentRunner
    }

    // MARK: 查询

    var style: SiteStyle? { SiteStyles.resolve(draft: draft.style, project: project?.style) }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var canEdit: Bool { project != nil && !readOnly && !renderState.isRunning }
    var blockingIssues: [WebsiteIssue] { issues.blocking }
    var availableAssets: Set<String> { Set(images.map(\.reference)) }
    var currentVersion: WebsiteVersionRecord? {
        let effectiveStyle = style?.id
        return versions.first { version in
            guard version.style == effectiveStyle, let snapshot = version.snapshot,
                  snapshot.schemaVersion == WebsiteDraft.currentSchemaVersion else { return false }
            return snapshot.blocks == draft.blocks && snapshot.appearance == draft.appearance
        }
    }

    var selectedBlock: WebsiteBlock? { selection.block.flatMap(block) }
    var selectedElement: BlockElement? {
        guard let block = selectedBlock, let id = selection.element else { return nil }
        return block.elements.first { $0.id == id }
    }

    func block(_ id: String) -> WebsiteBlock? { draft.blocks.first { $0.id == id } }
    func issues(forBlock id: String) -> [WebsiteIssue] { issues.filter { $0.block == id } }
    func image(for reference: String?) -> ProjectImage? {
        guard let reference else { return nil }
        return images.first { $0.reference == reference }
    }

    // MARK: 打开项目

    /// 打开项目：读草稿（没有时为空草稿）、版本、导出记录与图片素材。读失败时只读打开并提示。
    func open(_ project: WebsiteProject) {
        canvasDrag.cancel()
        flushSave()
        cancelSourceCapture()
        sourceState = .idle
        pendingRemoval = nil
        contentEdits.reset()
        resetAgent()
        drawer = nil
        self.project = project
        undoStack = []; redoStack = []; selection = WebsiteSelection(); renderState = .idle
        hasUnsavedChanges = false; lastError = nil
        readOnly = !project.writable
        do {
            draft = try store.loadDraft(project) ?? WebsiteDraft()
        } catch {
            draft = WebsiteDraft()
            readOnly = true
            lastError = error.localizedDescription
        }
        reloadRecords()
        refreshImages()
        reloadSources()
    }

    func close() {
        canvasDrag.cancel()
        flushSave()
        cancelSourceCapture()
        pendingRemoval = nil
        contentEdits.reset()
        resetAgent()
        drawer = nil
        project = nil; draft = WebsiteDraft(); images = []; versions = []; exports = []; issues = []; sources = []
        undoStack = []; redoStack = []; selection = WebsiteSelection(); renderState = .idle
    }

    /// 重新读取项目图片素材（抽屉存入、改分组后调用）。
    func refreshImages() {
        guard let project else { images = []; revalidate(); return }
        do {
            let collection = try AssetCollection(root: project.root, readOnly: true)
            let allowed: Set<String> = ["image/png", "image/jpeg", "image/webp", "image/gif"]
            images = try collection.previewImages().filter { allowed.contains($0.record.mime) }
                .map { record, url in
                    ProjectImage(record: record,
                                 reference: AssetReference(destination: .project(project.id), assetID: record.id).string,
                                 fileURL: url)
                }
        } catch {
            images = []
            lastError = error.localizedDescription
        }
        revalidate()
    }

    func reloadRecords() {
        guard let project else { return }
        versions = (try? store.versions(project)) ?? []
        exports = (try? store.exports(project)) ?? []
    }

    // MARK: 编辑

    /// 执行一个编辑命令：成功时记入撤销栈、更新选中项并安排自动保存；失败时设置 `lastError`，草稿不变。
    @discardableResult
    func apply(_ edit: WebsiteEdit) -> Bool {
        guard canEdit else { return rejectEdit() }
        var next = draft
        do {
            let suggested = try WebsiteEditor.apply(edit, to: &next, ids: &ids)
            guard next != draft else { return true }
            undoStack.append(draft)
            if undoStack.count > WebsiteLimits.undoSteps { undoStack.removeFirst(undoStack.count - WebsiteLimits.undoSteps) }
            redoStack = []
            commit(next)
            if suggested != WebsiteSelection() { selection = suggested }
            else { repairSelection() }
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// 素材分组不进撤销历史（分组改名、删除会改磁盘上的素材标签，撤销无法同步恢复）：撤销、重做、恢复版本都保留当前分组。
    func undo() {
        guard canEdit, var previous = undoStack.popLast() else { return }
        fillMessage = nil
        redoStack.append(draft)
        previous.assetGroups = draft.assetGroups
        commit(previous)
        repairSelection()
    }

    func redo() {
        guard canEdit, var next = redoStack.popLast() else { return }
        undoStack.append(draft)
        next.assetGroups = draft.assetGroups
        commit(next)
        repairSelection()
    }

    // MARK: 素材分组（不进撤销历史）

    /// 新建分组，加在末尾。
    @discardableResult
    func addAssetGroup(_ name: String) -> Bool {
        setAssetGroups(draft.assetGroups + [name])
    }

    /// 调整分组顺序或整体替换分组名单（不改素材标签）。
    @discardableResult
    func setAssetGroups(_ groups: [String]) -> Bool {
        applyUntracked(.setAssetGroups(groups))
    }

    /// 分组改名：先批量改素材的 `网站分组:` 标签，再改草稿里的分组名；目标已存在时合并。
    @discardableResult
    func renameAssetGroup(_ name: String, to newName: String) -> Bool {
        guard let project, canEdit else { return rejectEdit() }
        let target = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty, target != name else { return false }
        do {
            try store.renameAssetGroup(from: name, to: target, project)
        } catch {
            lastError = error.localizedDescription
            return false
        }
        var groups = draft.assetGroups.map { $0 == name ? target : $0 }
        var seen = Set<String>()
        groups = groups.filter { seen.insert($0).inserted }
        let ok = applyUntracked(.setAssetGroups(groups))
        refreshImages()
        return ok
    }

    /// 删除分组：去掉素材上的这个分组标签（不删素材），再从草稿里移除分组名。
    @discardableResult
    func removeAssetGroup(_ name: String) -> Bool {
        guard let project, canEdit else { return rejectEdit() }
        do {
            try store.removeAssetGroup(name, project)
        } catch {
            lastError = error.localizedDescription
            return false
        }
        let ok = applyUntracked(.setAssetGroups(draft.assetGroups.filter { $0 != name }))
        refreshImages()
        return ok
    }

    func select(block: String?, element: String? = nil, item: String? = nil) {
        selection = WebsiteSelection(block: block, element: element, item: item)
    }

    /// 选中某个问题对应的位置，并切到内容阶段（白模阶段的问题仍留在白模）。
    func focus(_ issue: WebsiteIssue) {
        selection = WebsiteSelection(block: issue.block, element: issue.element, item: issue.item)
        if stage == .design { stage = .content }
    }

    @discardableResult
    func finishContentEditing() -> Bool {
        contentEdits.flush(self)
        if let issue = contentEdits.pendingIssue {
            lastError = "还有未提交的输入，预览仅显示已保存的字段。请返回内容修正。"
            selection = WebsiteSelection(block: issue.block, element: issue.element, item: issue.item)
            return false
        }
        return true
    }

    /// 设计方案只改布局与视觉，沿用当前所有内容和素材，一次撤销。
    @discardableResult
    func applyDesign(_ proposal: WebsiteDraft, only blockID: String? = nil) -> Bool {
        guard canEdit, proposal.blocks.map(\.id) == draft.blocks.map(\.id) else { return false }
        var next = draft
        if blockID == nil {
            next.style = proposal.style
            next.appearance = proposal.appearance
        }
        for i in next.blocks.indices where blockID == nil || blockID == next.blocks[i].id {
            next.blocks[i].layout = proposal.blocks[i].layout
        }
        return commitDesignChange(next)
    }

    func beginChatEdit() { invalidateFill() }

    func commitChatEdit(_ next: WebsiteDraft, from base: WebsiteDraft) -> Bool {
        guard stage == .design, canEdit, draft == base, agentSuggestion == nil,
              !agentState.isRunning, !contentEdits.conflicts(with: next) else { return false }
        return commitDesignChange(next)
    }

    private func commitDesignChange(_ next: WebsiteDraft) -> Bool {
        guard next != draft else { return true }
        undoStack.append(draft)
        if undoStack.count > WebsiteLimits.undoSteps { undoStack.removeFirst() }
        redoStack = []
        commit(next)
        repairSelection()
        return true
    }

    func designReply(_ prompt: WebsiteAgentPrompt) async throws -> WebsiteAgentReply {
        guard let agentRunner, !agentState.isRunning else { throw WebsiteError("请先结束当前 AI 请求。") }
        return try await agentRunner.run(prompt, model: agentModel.isEmpty ? nil : agentModel, timeout: .seconds(120))
    }

    func clearError() { lastError = nil }

    /// 立即保存（离开页面、切换项目、生成前调用）。
    func flushSave() {
        saveTask?.cancel(); saveTask = nil
        guard hasUnsavedChanges, let project, !readOnly else { return }
        do {
            try store.saveDraft(draft, project)
            hasUnsavedChanges = false
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: 生成、恢复与导出

    /// 校验通过后双宽渲染并形成新版本；成功后切到设计阶段显示结果。
    func generate(designDraft: Bool = false) async {
        guard let project, canEdit else { return }
        if designDraft { contentEdits.flush(self) }
        else if !finishContentEditing() { renderState = .failed("请先修正未提交的输入。"); return }
        flushSave()
        guard !hasUnsavedChanges else { renderState = .failed("保存草稿失败，请重试。"); return }
        if !designDraft && !blockingIssues.isEmpty {
            renderState = .failed("还有 \(blockingIssues.count) 项内容需要补全，补全后再生成。")
            return
        }
        renderState = .running(.validating)
        do {
            let record = try await pipeline.generate(draft, project: project, allowIncomplete: designDraft) { [weak self] step in
                self?.renderState = .running(step)
            }
            reloadRecords()
            renderState = .finished(record.id)
            stage = .design
        } catch {
            renderState = Task.isCancelled ? .idle : .failed(error.localizedDescription)
        }
    }

    /// 把版本快照恢复为当前草稿（可撤销）。
    func restore(_ versionID: String) {
        guard let project, canEdit else { return }
        guard finishContentEditing() else { return }
        flushSave()
        guard !hasUnsavedChanges else { return }
        do {
            var restored = try store.restore(versionID: versionID, project)
            undoStack.append(draft); redoStack = []
            let keepGroups = restored.assetGroups != draft.assetGroups
            restored.assetGroups = draft.assetGroups
            invalidateFill()
            draft = restored
            hasUnsavedChanges = keepGroups
            if keepGroups { scheduleSave() }
            repairSelection()
            revalidate()
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// 导出 ZIP，返回文件地址；门禁不通过或失败时设置 `lastError` 并返回 nil。
    @discardableResult
    func export(_ version: WebsiteVersionRecord) -> URL? {
        guard let project else { return nil }
        guard finishContentEditing(), version == currentVersion, blockingIssues.isEmpty else {
            lastError = "请修正当前草稿并保存匹配的设计版本。"
            return nil
        }
        defer { reloadRecords() }
        do {
            let record = try exporter.export(version, project)
            return project.root.appendingPathComponent(record.file)
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func exportCurrentVersion() async throws -> URL {
        guard let project, canEdit, finishContentEditing(), let version = currentVersion,
              version.exportable, blockingIssues.isEmpty else { throw WebsiteError("当前版本不满足导出条件。") }
        let writer = exporter
        defer { if self.project == project { reloadRecords() } }
        let record = try await Task.detached(priority: .userInitiated) { try writer.export(version, project) }.value
        return project.root.appendingPathComponent(record.file)
    }

    func folderURL(for version: WebsiteVersionRecord) -> URL? {
        project?.root.appendingPathComponent(version.folder, isDirectory: true)
    }

    // MARK: 网站来源（docs/22 §7）

    var canCaptureSources: Bool { sourceStore != nil && makeCapturer != nil && canEdit && !sourceState.isRunning }
    var canInferWireframe: Bool { inferrer != nil && canEdit }

    func source(_ id: String) -> WebsiteSource? { sources.first { $0.record.id == id } }

    func reloadSources() {
        guard let project, let sourceStore else { sources = []; return }
        do { sources = try sourceStore.list(project) } catch { sources = []; lastError = error.localizedDescription }
    }

    /// 采集一个网页为来源（只抓 1440 宽度）。成功后加到 `sources` 最前并返回；失败写 `sourceState = .failed`。
    @discardableResult
    func captureSource(_ url: URL) async -> WebsiteSource? {
        guard let project, canCaptureSources, let capturer else { return nil }
        sourceState = .running(.loading)
        let task = Task { @MainActor [weak self] () throws -> WebsiteSource in
            try await capturer.capture(url, project: project) { step in self?.sourceState = .running(step) }
        }
        captureTask = task
        defer { captureTask = nil }
        do {
            let source = try await task.value
            guard self.project?.id == project.id else { return nil }
            sources.removeAll { $0.record.id == source.record.id }
            sources.insert(source, at: 0)
            sourceState = .idle
            return source
        } catch is CancellationError {
            sourceState = .idle
            return nil
        } catch {
            sourceState = .failed(error.localizedDescription)
            return nil
        }
    }

    func cancelSourceCapture() { captureTask?.cancel() }
    func clearSourceFailure() { if case .failed = sourceState { sourceState = .idle } }

    /// 删除来源（移到废纸篓）。已经存进项目素材的图片不受影响。
    @discardableResult
    func deleteSource(_ id: String) -> Bool {
        guard let project, let sourceStore, canEdit else { return rejectEdit() }
        do {
            try sourceStore.delete(id, project)
            sources.removeAll { $0.record.id == id }
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// 用来源推断白模初稿并替换当前草稿（一步可撤销）；图片先存进项目素材再填引用。
    @discardableResult
    func startFromSource(_ id: String) -> Bool {
        guard let source = source(id), let inferrer, canEdit else { return rejectEdit() }
        var generator = ids
        var inference = inferrer.infer(source.kit, ids: &generator)
        ids = generator
        guard !inference.blocks.isEmpty else { lastError = "没有从这个网页推断出区块。"; return false }
        fillPendingImages(&inference.blocks, pending: inference.pendingImages, source: id)
        guard apply(.replaceBlocks(inference.blocks)) else { return false }
        selection = WebsiteSelection()
        stage = .wireframe
        return true
    }

    /// 把 `pendingImages`（`<区块>/<元素>[/<条目>]` → 来源图片 id）导入项目素材并填回区块；导入失败的位置留空。
    private func fillPendingImages(_ blocks: inout [WebsiteBlock], pending: [String: String], source id: String) {
        for (key, itemID) in pending.sorted(by: { $0.key < $1.key }) {
            guard let reference = importSourceImage(source: id, item: itemID) else { continue }
            let parts = key.split(separator: "/").map(String.init)
            guard parts.count >= 2, let b = blocks.firstIndex(where: { $0.id == parts[0] }),
                  let e = blocks[b].elements.firstIndex(where: { $0.id == parts[1] }) else { continue }
            if parts.count == 3, let i = blocks[b].elements[e].items.firstIndex(where: { $0.id == parts[2] }) {
                blocks[b].elements[e].items[i].asset = reference
            } else if parts.count == 2 {
                blocks[b].elements[e].asset = reference
            }
        }
    }

    // MARK: AI 助手（WC18，docs/22 §8）

    var canUseAgent: Bool { agentPlanner != nil && agentRunner != nil }

    /// 让 pi 生成或填写内容。成功时结果放进 `agentSuggestion` 等用户预览，草稿此时不变；
    /// 失败时 `agentState = .failed(原因)` 并返回 nil。`sourceID` 为采集的网页（可选），AI 从中提取内容与图片。
    @discardableResult
    func askAgent(_ task: WebsiteAgentTask, instructions: String = "", sourceID: String? = nil) async -> WebsiteAgentResult? {
        guard let project, canEdit, let agentPlanner, let agentRunner else { _ = rejectEdit(); return nil }
        guard !agentState.isRunning, finishContentEditing() else { return nil }
        var agentSource: WebsiteAgentSource?
        if let sourceID {
            guard let source = source(sourceID) else { agentState = .failed("找不到这个参考网页。"); return nil }
            agentSource = WebsiteAgentSource(id: source.record.id, title: source.record.title,
                                             url: source.record.finalURL.isEmpty ? source.record.url : source.record.finalURL,
                                             kit: source.kit)
        }
        let request = WebsiteAgentRequest(task: task, projectName: project.name, instructions: instructions,
                                          style: style, draft: draft, source: agentSource)
        let prompt: WebsiteAgentPrompt
        do { prompt = try agentPlanner.prompt(for: request) } catch {
            agentState = .failed(error.localizedDescription); return nil
        }
        discardAgentSuggestion()
        agentState = .running(task)
        let model = agentModel.trimmingCharacters(in: .whitespaces)
        let timeout: Duration = if case .generate = task { .seconds(180) } else { .seconds(120) }
        var generator = ids
        let task = Task { () throws -> WebsiteAgentResult in
            let reply = try await agentRunner.run(prompt, model: model.isEmpty ? nil : model, timeout: timeout)
            try Task.checkCancellation()
            return try agentPlanner.parse(reply.text, model: reply.model, prompt: prompt, request: request, ids: &generator)
        }
        agentTask = task
        defer { if agentTask == task { agentTask = nil } }
        do {
            let result = try await task.value
            guard agentTask == task else { return nil }
            if task.isCancelled { agentState = .idle; return nil }
            ids = generator
            agentBaseBlocks = request.draft.blocks
            agentSourceID = sourceID
            agentSuggestion = result
            agentState = .idle
            return result
        } catch {
            guard agentTask == task else { return nil }
            if task.isCancelled || error is CancellationError || (error as? WebsiteAgentError)?.code == .cancelled {
                agentState = .idle
            } else {
                agentState = .failed(error.localizedDescription)
            }
            return nil
        }
    }

    /// 生成和填写都会替换整组区块。预览期间仍可编辑，恢复原内容后允许采用。
    var agentAdoptionIssue: String? {
        guard let result = agentSuggestion else { return "没有可采用的建议。" }
        guard agentBaseBlocks == draft.blocks else {
            return "区块已有改动。请重新生成建议，避免覆盖编辑。"
        }
        if !result.pendingImages.isEmpty, agentSourceID.flatMap({ source($0) }) == nil {
            return "参考网页已删除，无法采用其中的图片。请放弃建议并重新选择来源。"
        }
        return nil
    }

    /// 采用 `agentSuggestion`：导入引用的来源图片，一次可撤销地替换区块。生成后回到白模，填写后停在内容阶段。
    @discardableResult
    func applyAgentSuggestion() -> Bool {
        guard var result = agentSuggestion, canEdit else { return rejectEdit() }
        guard finishContentEditing() else { return false }
        guard agentAdoptionIssue == nil else { return false }
        if !result.pendingImages.isEmpty, let sourceID = agentSourceID {
            fillPendingImages(&result.blocks, pending: result.pendingImages, source: sourceID)
        }
        guard apply(.replaceBlocks(result.blocks)) else { return false }
        discardAgentSuggestion()
        selection = WebsiteSelection()
        if case .generate = result.task { stage = .wireframe } else if stage == .wireframe { stage = .content }
        return true
    }

    /// 读取本机 pi 的模型列表（运行器支持时）。当前没选模型、而 pi 默认模型不可用时，界面可据此让用户选择。
    func loadAgentModels() async {
        guard let lister = agentRunner as? any WebsiteAgentModelListing else { return }
        agentModels = await lister.listModels()
    }

    func discardAgentSuggestion() {
        agentSuggestion = nil
        agentBaseBlocks = nil
        agentSourceID = nil
    }
    func cancelAgent() { agentTask?.cancel() }
    func clearAgentFailure() { if case .failed = agentState { agentState = .idle } }

    @Published private(set) var fillingDesign = false
    @Published private(set) var fillMessage: String?
    private var fillID = UUID()
    private var lastFillPrompt: String?

    private func invalidateFill() {
        fillID = UUID()
        fillingDesign = false
        fillMessage = nil
    }

    func autoFillDesign(retry: Bool = false) async {
        guard stage == .design, canEdit, let project, let agentRunner, !fillingDesign, !designChat.running,
              !agentState.isRunning, agentSuggestion == nil else { return }
        let plan = WebsiteAutoFill(draft: draft, project: project.name)
        guard !plan.slots.isEmpty, retry || lastFillPrompt != plan.prompt.user else { return }
        let id = UUID()
        fillID = id
        fillingDesign = true
        fillMessage = nil
        defer { if fillID == id { fillingDesign = false } }
        do {
            let reply = try await agentRunner.run(plan.prompt, model: agentModel.isEmpty ? nil : agentModel,
                                                  timeout: .seconds(120))
            while renderState.isRunning && fillID == id { try await Task.sleep(for: .milliseconds(100)) }
            try Task.checkCancellation()
            guard fillID == id, self.project == project, stage == .design, canEdit,
                  !agentState.isRunning, agentSuggestion == nil else { return }
            let result = try plan.merge(reply.text, into: draft, excluding: contentEdits.hasInput)
            guard result.count > 0 else { return }
            lastFillPrompt = plan.prompt.user
            let previous = selection
            if apply(.replaceBlocks(result.blocks)) {
                selection = previous
                fillMessage = "AI 已补写 \(result.count) 项，可撤销"
            }
        } catch {
            if fillID == id && !Task.isCancelled { fillMessage = "AI 暂未补写，可继续设计" }
        }
    }

    private func resetAgent() {
        designChat.reset()
        invalidateFill()
        lastFillPrompt = nil
        agentTask?.cancel(); agentTask = nil
        agentState = .idle
        discardAgentSuggestion()
    }

    /// 把来源里的图片或图标存进项目素材（内容去重；SVG 图标转成 PNG），返回 `asset:<项目ID>/<素材ID>`。
    func importSourceImage(source sourceID: String, item: String) -> String? {
        guard let project, canEdit, let source = source(sourceID) else { _ = rejectEdit(); return nil }
        let file: String, mime: String, name: String
        if let image = source.kit.image(item) {
            file = image.file; mime = image.mime; name = image.alt.isEmpty ? "\(source.record.host) 图片" : image.alt
        } else if let icon = source.kit.icon(item) {
            file = icon.file; mime = icon.mime; name = icon.label.isEmpty ? "\(source.record.host) 图标" : icon.label
        } else { lastError = "来源里没有这张图片。"; return nil }
        do {
            var data = try Data(contentsOf: source.fileURL(file))
            var finalMime = mime
            if mime == "image/svg+xml" {
                guard let png = WebsiteSourceRaster.png(fromSVG: data, side: 256) else {
                    lastError = "这个图标无法转换为图片。"; return nil
                }
                data = png; finalMime = "image/png"
            }
            let collection = try AssetCollection(root: project.root)
            let record = try collection.add(AssetDraft(payload: .data(data), mime: finalMime, suggestedName: name,
                                                       origin: .capture(url: source.record.finalURL.isEmpty ? source.record.url : source.record.finalURL),
                                                       mock: false)).record
            refreshImages()
            return AssetReference(destination: .project(project.id), assetID: record.id).string
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    /// 来源文案（拖到画板文字元素上时用）。
    func sourceText(source sourceID: String, item: String) -> SourceText? { source(sourceID)?.kit.text(item) }

    // MARK: 内部

    private func rejectEdit() -> Bool {
        lastError = readOnly ? "项目为只读，无法编辑网站。" : (project == nil ? "请先选择项目。" : "正在生成，请稍候再编辑。")
        return false
    }

    /// 执行编辑但不记入撤销历史（素材分组）。
    private func applyUntracked(_ edit: WebsiteEdit) -> Bool {
        guard canEdit else { return rejectEdit() }
        var next = draft
        do {
            _ = try WebsiteEditor.apply(edit, to: &next, ids: &ids)
            guard next != draft else { return true }
            commit(next)
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    private func commit(_ next: WebsiteDraft) {
        draft = next
        draft.updatedAt = Date()
        hasUnsavedChanges = true
        revalidate()
        scheduleSave()
    }

    private func revalidate() {
        issues = WebsiteValidation.issues(draft, availableAssets: availableAssets) + draft.deliveryIssues
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let delay = saveDelay
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.flushSave()
        }
    }

    /// 撤销、恢复后选中项可能已不存在：逐级退回到仍存在的上一级。
    private func repairSelection() {
        guard let blockID = selection.block, let block = block(blockID) else { selection = WebsiteSelection(); return }
        guard let elementID = selection.element, let element = block.elements.first(where: { $0.id == elementID }) else {
            selection = WebsiteSelection(block: block.id); return
        }
        if let itemID = selection.item, !element.items.contains(where: { $0.id == itemID }) {
            selection = WebsiteSelection(block: block.id, element: element.id)
        }
    }
}
