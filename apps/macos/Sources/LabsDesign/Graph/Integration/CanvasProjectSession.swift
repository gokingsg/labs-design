import AppKit
import LabsGraphCore
import LabsGraphRunner
import LabsProjectStore
import SwiftUI
import UniformTypeIdentifiers

/// GraphEditor 仍负责图命令校验与剪贴板；集成层的历史额外支持整份草稿的替换。
struct CanvasProjectEditor {
    private struct Step { let document: GraphDocument; let wholeDraft: Bool }
    private var core: GraphEditor
    private var past: [Step] = []
    private var future: [Step] = []

    init(_ document: GraphDocument = GraphDocument()) { core = GraphEditor(document: document) }
    var document: GraphDocument { core.document }
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }

    mutating func apply(_ command: GraphCommand) throws -> Bool {
        let before = document
        guard try core.apply(command) else { return false }
        record(before, wholeDraft: false)
        return true
    }

    mutating func replace(_ next: GraphDocument) {
        guard next != document else { return }
        record(document, wholeDraft: true)
        core = GraphEditor(document: next)
    }

    mutating func setViewport(_ viewport: Viewport) { core.setViewport(viewport) }
    func copy(_ ids: Set<String>) -> GraphClipboard { core.copy(ids) }
    mutating func paste(_ clipboard: GraphClipboard) -> [String] {
        let before = document
        let ids = core.paste(clipboard)
        if !ids.isEmpty { record(before, wholeDraft: false) }
        return ids
    }

    mutating func undo() -> Bool {
        guard let step = past.popLast() else { return false }
        future.append(Step(document: document, wholeDraft: step.wholeDraft))
        restore(step)
        return true
    }

    mutating func redo() -> Bool {
        guard let step = future.popLast() else { return false }
        past.append(Step(document: document, wholeDraft: step.wholeDraft))
        restore(step)
        return true
    }

    private mutating func record(_ document: GraphDocument, wholeDraft: Bool) {
        if past.count == GraphEditor.historyLimit { past.removeFirst() }
        past.append(Step(document: document, wholeDraft: wholeDraft))
        future.removeAll()
        // 不保留第二套命令历史。
        core = GraphEditor(document: self.document)
    }

    private mutating func restore(_ step: Step) {
        var next = step.document
        if !step.wholeDraft { next.viewport = document.viewport }
        core = GraphEditor(document: next)
    }
}

@MainActor
final class CanvasProjectSession: ObservableObject {
    let projectID: String?
    let runs: CanvasRunController
    var editor: CanvasProjectEditor
    private(set) var loadNotice: String?

    private let files: CanvasDraftFiles?
    /// 已绑定文件夹的项目（A2）：画布与运行归档写进项目文件夹；nil 时沿用数据目录。
    private let folders: (String) -> ProjectFolder?
    private(set) var folder: ProjectFolder?
    /// 本会话编辑的工作流（一个项目可有多份，用户决定 2026-12-09）。改名后随之更新。
    private(set) var workflow: String
    private var writeBlock: String?
    private var jobID: String?
    private var pendingSave: Task<Void, Never>?
    private var dirty = false

    @Published private(set) var saveStatus: SaveStatus = .empty
    enum SaveStatus: Equatable {
        case empty, saving, saved(Date), failure(String)

        var label: String {
            switch self {
            case .empty: "暂无已保存草稿"
            case .saving: "保存中…"
            case .saved(let date): "已保存 \(Self.clock.string(from: date))"
            case .failure(let reason): "保存失败：\(reason)"
            }
        }
        private static let clock: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "HH:mm:ss"
            return formatter
        }()
    }

    init(projectID: String?, workflow: String = CanvasProjectFolderBridge.defaultWorkflow, files: CanvasDraftFiles?,
         jobs: CanvasJobs, environment: CanvasRunEnvironment, folders: @escaping (String) -> ProjectFolder? = { _ in nil }) {
        self.projectID = projectID
        self.workflow = workflow
        self.files = files
        self.folders = folders
        runs = CanvasRunController(environment: environment)
        editor = CanvasProjectEditor()
        let loaded = load()
        editor = CanvasProjectEditor(loaded.document)

        runs.didStart = { [weak self] event in
            guard let self else { return }
            self.jobID = jobs.start(event, project: projectID, workflow: self.workflow, history: environment.historyDirectory)
        }
        runs.didFinish = { [weak self] event in
            guard let id = self?.jobID else { return }
            self?.jobID = nil
            jobs.finish(id, event)
            if let record = jobs.record(id) { self?.archive(record, history: environment.historyDirectory) }
        }
        runs.applyPatches = { [weak self] in self?.applyRunPatches($0) }
    }

    /// 选定存放位置并读取草稿：项目文件夹里有这张画布就读它；否则读数据目录里的旧草稿（下次保存写进项目文件夹）。
    private func load() -> CanvasDraftFiles.Loaded {
        var loaded = CanvasDraftFiles.Loaded()
        var block: String?
        folder = projectID.flatMap(folders)
        do {
            if let folder, let stored = try CanvasProjectFolderBridge.load(workflow, from: folder) { loaded = stored }
            else if let files { loaded = try files.load(projectID, workflow: workflow) }
        } catch {
            block = error.localizedDescription
            loaded.notice = "无法打开草稿：\(error.localizedDescription) 原文件未改动。"
        }
        // 先读后锁：被别处占用或只读时仍显示画布，只是不保存。
        if block == nil, let folder {
            if folder.isReadOnly { block = "项目文件夹由更新版本的应用创建，当前只读，改动不会保存。" }
            else {
                do { try folder.acquireLock() }
                catch { block = "\(error.localizedDescription)。改动不会保存。" }
            }
            if let block, loaded.notice == nil { loaded.notice = block }
        }
        // 节点目录改过端口（如去掉 PPT 的色板输入）：失效的连线读入时去掉，下次保存写回。
        let dropped = NodeCatalog.standard.droppingDanglingEdges(&loaded.document)
        if dropped > 0, loaded.notice == nil { loaded.notice = "已移除 \(dropped) 条指向已删除端口的连线（色板现以图片和文字输出）。" }
        loadNotice = loaded.notice
        writeBlock = block
        if let block { saveStatus = .failure(block) }
        else if let stamp = loaded.savedAt { saveStatus = .saved(stamp) }
        else { saveStatus = .empty }
        return loaded
    }

    private var canPersist: Bool { files != nil || folder != nil }

    func isRunning(_ record: CanvasJob) -> Bool { jobID == record.id && runs.isRunning }

    func reloadIfClean() {
        guard !dirty, !runs.isRunning, canPersist || projectID.flatMap(folders) != nil else { return }
        let loaded = load()
        // 读取失败时 load() 返回空画布，不能拿它覆盖当前内容。
        let unreadable = writeBlock != nil && loaded.document == GraphDocument()
        if !unreadable, loaded.document != editor.document {
            // 文件在离开期间被外部更改（或项目刚绑定文件夹）：不要让原来的撤销命令覆盖它。
            editor = CanvasProjectEditor(loaded.document)
            runs.restoreStoredOutputs([:])
        }
    }

    /// 内容改动（节点、连线、参数）停手 300 毫秒后保存。
    func changed() {
        guard canPersist else { return }
        dirty = true
        contentPending = true
        guard writeBlock == nil else { return }
        if saveStatus != .saving { saveStatus = .saving }
        schedule(after: .milliseconds(300))
    }

    /// 只有平移/缩放：不显示「保存中」，停手 5 秒后顺带写盘；切页、切项目、退出时也会立即写（用户反馈 2026-12-09：移动画布就保存太频繁）。
    func viewportChanged() {
        guard canPersist else { return }
        dirty = true
        // 已有内容保存在排队时，视口随它一起写，不另排、不推迟它。
        guard writeBlock == nil, !contentPending else { return }
        schedule(after: .seconds(5))
    }

    private var contentPending = false
    private func schedule(after delay: Duration) {
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            self?.flush()
        }
    }

    @discardableResult
    func flush() -> Bool {
        pendingSave?.cancel()
        pendingSave = nil
        contentPending = false
        guard dirty, canPersist else { return true }
        // 拒绝覆盖不可读/较新文件，不拦住用户切走；会话驻留且可手动导出。
        guard writeBlock == nil else { return false }
        do {
            if let folder { try CanvasProjectFolderBridge.save(editor.document, as: workflow, to: folder) }
            else { try files?.save(editor.document, for: projectID, workflow: workflow) }
            dirty = false
            saveStatus = .saved(Date())
            return true
        } catch {
            saveStatus = .failure(error.localizedDescription)
            return false
        }
    }

    /// 改名：先落盘再移动文件；返回实际名称（项目文件夹会按安全命名规则调整）。
    func rename(to requested: String) throws -> String {
        let name = SafeName.sanitize(requested.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !name.isEmpty else { throw CanvasFileError("工作流名称不能为空。") }
        guard name != workflow else { return workflow }
        guard writeBlock == nil else { throw CanvasFileError(writeBlock ?? "当前工作流不可写。") }
        dirty = true
        guard flush() else { throw CanvasFileError("当前工作流未能保存，暂不改名。") }
        if let folder {
            workflow = try folder.renameWorkflow(workflow, to: name)
        } else if let files {
            try files.rename(projectID, from: workflow, to: name)
            workflow = name
        } else { workflow = name }
        return workflow
    }

    /// 项目文件夹的单写者锁：每分钟续期，退出时释放（崩溃留下的锁按 A1 规则可被抢占）。
    func refreshLock() { if writeBlock == nil { try? folder?.refreshLock() } }
    func releaseLock() { folder?.releaseLock() }

    /// 运行结束后把结果图与运行记录归档进项目文件夹（后台执行）；未绑定文件夹的项目只有数据目录里的记录。
    private func archive(_ job: CanvasJob, history: URL) {
        guard let folder, writeBlock == nil, let record = try? CanvasJobs.encode(job) else { return }
        let images = job.candidates.compactMap { candidate in
            CanvasBodyImageLoader.historyFile(candidate.url, history: history).map { (file: $0, title: candidate.title) }
        }
        let (id, name, createdAt, mock) = (job.id, job.name, job.createdAt, job.mock)
        Task { [weak self] in
            let failure = await Task.detached(priority: .utility) { () -> String? in
                do {
                    try CanvasProjectFolderBridge.archive(run: record, runID: id, name: name, createdAt: createdAt, mock: mock,
                                                          images: images, to: folder)
                    return nil
                } catch { return error.localizedDescription }
            }.value
            if let failure { self?.loadNotice = "运行结果未能归档到项目文件夹：\(failure)" }
        }
    }

    /// 正在运行时允许切页/切项目，参数回写仍路由到发起运行的项目。
    var didApplyPatches: () -> Void = {}
    private func applyRunPatches(_ patches: [String: [String: JSONValue?]]) {
        let commands: [GraphCommand] = patches.sorted { $0.key < $1.key }.compactMap { id, patch in
            guard let node = editor.document.nodes.first(where: { $0.id == id }) else { return nil }
            let params = RunOutcome.applying(patch: patch, to: node.data.params)
            return params == node.data.params ? nil : .setParams(id, params)
        }
        guard !commands.isEmpty, (try? editor.apply(commands.count == 1 ? commands[0] : .batch(commands))) == true else { return }
        changed()
        didApplyPatches()
    }
}

@MainActor
final class CanvasSessions {
    private struct Key: Hashable { let project: String?; let workflow: String }
    private let files: CanvasDraftFiles?
    private let environment: CanvasRunEnvironment
    let jobs: CanvasJobs
    private var sessions: [Key: CanvasProjectSession] = [:]
    /// 由应用接入（`CanvasPageModel.attach(library:)`）；测试未接入时所有项目都用数据目录。
    var projectFolder: (String) -> ProjectFolder? = { _ in nil }
    private var lockTimer: Timer?

    init(root: URL?, jobs: CanvasJobs, environment: CanvasRunEnvironment) {
        files = root.map(CanvasDraftFiles.init)
        self.jobs = jobs
        self.environment = environment
    }

    func session(_ id: String?, workflow: String = CanvasProjectFolderBridge.defaultWorkflow) -> CanvasProjectSession {
        let key = Key(project: id, workflow: workflow)
        if let existing = sessions[key] {
            existing.reloadIfClean()
            return existing
        }
        let session = CanvasProjectSession(projectID: id, workflow: workflow, files: files, jobs: jobs, environment: environment,
                                           folders: { [weak self] in self?.projectFolder($0) })
        sessions[key] = session
        if lockTimer == nil, session.folder != nil {
            lockTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.sessions.values.forEach { $0.refreshLock() } }
            }
        }
        return session
    }

    /// 项目的全部工作流名称：已保存的按修改时间从新到旧，再补上本次打开过但还没落盘的；至少有主工作流。
    func workflows(for project: String?) -> [String] {
        var names: [String]
        if let project, let folder = projectFolder(project) {
            names = ((try? folder.workflows()) ?? []).sorted { $0.modifiedAt > $1.modifiedAt }.map(\.name)
        } else {
            names = files?.workflows(for: project).map(\.name) ?? []
        }
        for key in sessions.keys where key.project == project && !names.contains(key.workflow) { names.append(key.workflow) }
        if names.isEmpty { names = [CanvasProjectFolderBridge.defaultWorkflow] }
        return names
    }

    /// 新建空白工作流的名称：「未命名工作流」「未命名工作流 2」……，不与已有的重名。
    func newWorkflowName(for project: String?) -> String {
        let existing = Set(workflows(for: project))
        let base = "未命名工作流"
        if !existing.contains(base) { return base }
        var index = 2
        while existing.contains("\(base) \(index)") { index += 1 }
        return "\(base) \(index)"
    }

    /// 会话改名后换键，保留撤销历史与运行状态。
    func rename(_ session: CanvasProjectSession, to name: String) throws {
        let old = Key(project: session.projectID, workflow: session.workflow)
        let target = SafeName.sanitize(name.trimmingCharacters(in: .whitespacesAndNewlines))
        if target != session.workflow, workflows(for: session.projectID).contains(target) {
            throw CanvasFileError("已有同名工作流「\(target)」。")
        }
        let actual = try session.rename(to: target)
        sessions[old] = nil
        sessions[Key(project: session.projectID, workflow: actual)] = session
    }

    func flush() { for session in sessions.values { session.flush() } }
    func releaseLocks() { for session in sessions.values { session.releaseLock() } }
}

@MainActor
enum CanvasWorkflowFiles {
    static func read(_ file: URL) throws -> GraphDocument {
        try CanvasDraftSnapshot.read(Data(contentsOf: file))
    }

    static func write(_ document: GraphDocument, to file: URL) throws {
        try CanvasDraftSnapshot.write(document).write(to: file, options: .atomic)
    }

    static func chooseImport() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "导入工作流"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseExport() -> URL? {
        let panel = NSSavePanel()
        panel.title = "导出工作流 JSON"
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "flow-canvas.json"
        return panel.runModal() == .OK ? panel.url : nil
    }
}
