import AppKit
import LabsGraphCore
import LabsGraphRunner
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

    init(projectID: String?, files: CanvasDraftFiles?, jobs: CanvasJobs, environment: CanvasRunEnvironment) {
        self.projectID = projectID
        self.files = files
        runs = CanvasRunController(environment: environment)
        var loaded = CanvasDraftFiles.Loaded()
        var block: String?
        do { if let files { loaded = try files.load(projectID) } }
        catch {
            block = error.localizedDescription
            loaded.notice = "无法打开草稿：\(error.localizedDescription) 原文件未改动。"
        }
        editor = CanvasProjectEditor(loaded.document)
        loadNotice = loaded.notice
        writeBlock = block
        if let block { saveStatus = .failure(block) }
        else if let stamp = loaded.savedAt { saveStatus = .saved(stamp) }

        runs.didStart = { [weak self] event in
            self?.jobID = jobs.start(event, project: projectID, history: environment.historyDirectory)
        }
        runs.didFinish = { [weak self] event in
            guard let id = self?.jobID else { return }
            self?.jobID = nil
            jobs.finish(id, event)
        }
        runs.applyPatches = { [weak self] in self?.applyRunPatches($0) }
    }

    func isRunning(_ record: CanvasJob) -> Bool { jobID == record.id && runs.isRunning }

    func reloadIfClean() {
        guard !dirty, !runs.isRunning, let files else { return }
        do {
            let loaded = try files.load(projectID)
            if loaded.document != editor.document {
                // 文件在离开期间被外部更改：不要让原来的撤销命令覆盖它。
                editor = CanvasProjectEditor(loaded.document)
                runs.restoreStoredOutputs([:])
            }
            loadNotice = loaded.notice
            writeBlock = nil
            saveStatus = loaded.savedAt.map(SaveStatus.saved) ?? .empty
        } catch {
            writeBlock = error.localizedDescription
            loadNotice = "无法打开草稿：\(error.localizedDescription) 原文件未改动。"
            saveStatus = .failure(error.localizedDescription)
        }
    }

    /// 内容改动（节点、连线、参数）停手 300 毫秒后保存。
    func changed() {
        guard files != nil else { return }
        dirty = true
        contentPending = true
        guard writeBlock == nil else { return }
        if saveStatus != .saving { saveStatus = .saving }
        schedule(after: .milliseconds(300))
    }

    /// 只有平移/缩放：不显示「保存中」，停手 5 秒后顺带写盘；切页、切项目、退出时也会立即写（用户反馈 2026-12-09：移动画布就保存太频繁）。
    func viewportChanged() {
        guard files != nil else { return }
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
        guard dirty, let files else { return true }
        // 拒绝覆盖不可读/较新文件，不拦住用户切走；会话驻留且可手动导出。
        guard writeBlock == nil else { return false }
        do {
            try files.save(editor.document, for: projectID)
            dirty = false
            saveStatus = .saved(Date())
            return true
        } catch {
            saveStatus = .failure(error.localizedDescription)
            return false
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
    private enum Key: Hashable { case unassigned, project(String) }
    private let files: CanvasDraftFiles?
    private let environment: CanvasRunEnvironment
    let jobs: CanvasJobs
    private var sessions: [Key: CanvasProjectSession] = [:]

    init(root: URL?, jobs: CanvasJobs, environment: CanvasRunEnvironment) {
        files = root.map(CanvasDraftFiles.init)
        self.jobs = jobs
        self.environment = environment
    }

    func session(_ id: String?) -> CanvasProjectSession {
        let key = id.map(Key.project) ?? .unassigned
        if let existing = sessions[key] {
            existing.reloadIfClean()
            return existing
        }
        let session = CanvasProjectSession(projectID: id, files: files, jobs: jobs, environment: environment)
        sessions[key] = session
        return session
    }

    func flush() { for session in sessions.values { session.flush() } }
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
