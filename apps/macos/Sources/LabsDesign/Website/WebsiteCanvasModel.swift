import Foundation
import LabsProjectStore
import LabsWebsiteCore
import SwiftUI

// WC00b · 网站画布界面模型（docs/22 §3.7）。WC05、WC06、WC07 只通过它读写草稿与状态。
// 本文件由集成负责人维护，各卡不得修改；需要新状态或新方法时停下并在验收记录里说明。

@MainActor
final class WebsiteCanvasModel: ObservableObject {
    enum Stage: String, CaseIterable, Identifiable {
        case wireframe, content, design, delivery
        var id: String { rawValue }
        var title: String {
            switch self {
            case .wireframe: "白模"
            case .content: "内容"
            case .design: "设计"
            case .delivery: "交付"
            }
        }
        var hint: String {
            switch self {
            case .wireframe: "插入区块，调整布局、对齐与元素"
            case .content: "按元素填写文案、链接与图片"
            case .design: "选择风格，生成双宽渲染并检查"
            case .delivery: "检查通过后导出站点"
            }
        }
    }

    /// 抽屉面板（docs/22 §0），顺序即图标栏顺序。
    enum DrawerPanel: String, CaseIterable, Identifiable {
        case outline, blocks, assets, references, styles
        var id: String { rawValue }
        var title: String {
            switch self {
            case .outline: "大纲"
            case .blocks: "区块"
            case .assets: "素材"
            case .references: "参考"
            case .styles: "风格"
            }
        }
        var symbol: String {
            switch self {
            case .outline: "list.bullet.indent"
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

    @Published private(set) var project: WebsiteProject?
    @Published private(set) var draft = WebsiteDraft()
    /// 进入设计阶段时收起抽屉，避免浮层遮住双宽截图；回到白模 / 内容可再展开。
    @Published var stage: Stage = .wireframe { didSet { if stage == .design, oldValue != .design { drawer = nil } } }
    @Published var selection = WebsiteSelection()
    @Published var viewport: Int = WebsiteWidths.desktop
    @Published var zoom: Double = 0.62
    @Published var drawer: DrawerPanel? = .outline
    @Published private(set) var issues: [WebsiteIssue] = []
    @Published private(set) var images: [ProjectImage] = []
    @Published private(set) var versions: [WebsiteVersionRecord] = []
    @Published private(set) var exports: [WebsiteExportRecord] = []
    @Published private(set) var renderState: RenderState = .idle
    @Published private(set) var hasUnsavedChanges = false
    @Published private(set) var readOnly = false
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
    /// 自动保存的防抖间隔；测试可设为 0。
    var saveDelay: Duration = .milliseconds(800)

    init(store: any WebsiteStoring, pipeline: @escaping @MainActor () -> any WebsitePipelining,
         exporter: any WebsiteExporting, ids: WebsiteIDGenerator = .random) {
        self.store = store; self.makePipeline = pipeline; self.exporter = exporter; self.ids = ids
    }

    // MARK: 查询

    var style: SiteStyle? { SiteStyles.resolve(draft: draft.style, project: project?.style) }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var canEdit: Bool { project != nil && !readOnly && !renderState.isRunning }
    var blockingIssues: [WebsiteIssue] { issues.blocking }
    var availableAssets: Set<String> { Set(images.map(\.reference)) }
    var currentVersion: WebsiteVersionRecord? {
        versions.first { $0.snapshot.map { $0.sameDesign(as: draft) } ?? false }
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
        flushSave()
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
    }

    func close() {
        flushSave()
        project = nil; draft = WebsiteDraft(); images = []; versions = []; exports = []; issues = []
        undoStack = []; redoStack = []; selection = WebsiteSelection(); renderState = .idle
    }

    /// 重新读取项目图片素材（抽屉存入、改分组后调用）。
    func refreshImages() {
        guard let project else { images = []; revalidate(); return }
        do {
            let collection = try AssetCollection(root: project.root, readOnly: true)
            let allowed: Set<String> = ["image/png", "image/jpeg", "image/webp", "image/gif"]
            images = try collection.records().filter { $0.kind == .image && $0.trashedAt == nil && allowed.contains($0.mime) }
                .map { record in
                    ProjectImage(record: record,
                                 reference: AssetReference(destination: .project(project.id), assetID: record.id).string,
                                 fileURL: try collection.fileURL(for: record))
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
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// 素材分组不进撤销历史（分组改名、删除会改磁盘上的素材标签，撤销无法同步恢复）：撤销、重做、恢复版本都保留当前分组。
    func undo() {
        guard canEdit, var previous = undoStack.popLast() else { return }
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
        if stage == .design || stage == .delivery { stage = .content }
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
    func generate() async {
        guard let project, canEdit else { return }
        flushSave()
        if !blockingIssues.isEmpty {
            renderState = .failed("还有 \(blockingIssues.count) 项内容需要补全，补全后再生成。")
            return
        }
        renderState = .running(.validating)
        do {
            let record = try await pipeline.generate(draft, project: project) { [weak self] step in
                self?.renderState = .running(step)
            }
            reloadRecords()
            renderState = .finished(record.id)
            stage = .design
        } catch {
            renderState = .failed(error.localizedDescription)
        }
    }

    /// 把版本快照恢复为当前草稿（可撤销）。
    func restore(_ versionID: String) {
        guard let project, canEdit else { return }
        flushSave()
        do {
            var restored = try store.restore(versionID: versionID, project)
            undoStack.append(draft); redoStack = []
            let keepGroups = restored.assetGroups != draft.assetGroups
            restored.assetGroups = draft.assetGroups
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
        defer { reloadRecords() }
        do {
            let record = try exporter.export(version, project)
            return project.root.appendingPathComponent(record.file)
        } catch {
            lastError = error.localizedDescription
            return nil
        }
    }

    func folderURL(for version: WebsiteVersionRecord) -> URL? {
        project?.root.appendingPathComponent(version.folder, isDirectory: true)
    }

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
        issues = WebsiteValidation.issues(draft, availableAssets: availableAssets)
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
