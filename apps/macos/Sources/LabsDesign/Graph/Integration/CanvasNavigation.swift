import Foundation
import LabsGraphCanvas
import LabsGraphCore
import LabsGraphRunner
import SwiftUI

struct CanvasOpenRequest: Equatable {
    /// `workflow`：项目里的某张画布（一个项目可有多份工作流，2026-12-09）；`newWorkflow`：在项目里新建空白工作流。
    enum Target: Equatable { case project(String), workflow(project: String, name: String), newWorkflow(String), record(String) }
    let id = UUID()
    let target: Target
}

struct CanvasReplay {
    enum State { case showing, graphChanged, waitForRun }
    let job: CanvasJob
    let state: State
    var missingArchive = false
}

extension CanvasPageModel {
    var projectLabel: String { canvasProjectLabel(projectID, projects: projects) }

    /// 切换项目或工作流。不指定工作流时回到该项目上次打开的工作流（没有则取最近修改的一份）。
    func switchProject(_ id: String?, workflow: String? = nil) {
        if workflow == nil, projectID == id { return }
        let target = workflow ?? lastWorkflow[id ?? ""] ?? sessions.workflows(for: id).first ?? CanvasProjectFolderBridge.defaultWorkflow
        guard projectID != id || workflowName != target else { return }
        bodyEdits.flush()
        let saved = session.flush()
        activate(sessions.session(id, workflow: target))
        lastWorkflow[id ?? ""] = target
        if !saved { showNotice("上一张画布的草稿未能保存，改动仍保留在本次会话中。可切回并导出工作流。") }
    }

    func switchWorkflow(_ name: String) { switchProject(projectID, workflow: name) }

    /// 工具栏「新建工作流」：在当前项目里开一张空白画布，首次改动时落盘。
    func newWorkflow() {
        let name = sessions.newWorkflowName(for: projectID)
        switchProject(projectID, workflow: name)
        // 新建即落盘，项目详情与其它入口立刻能看到它。
        session.changed()
        session.flush()
        objectWillChange.send()
    }

    func renameWorkflow(to name: String) {
        guard !runs.isRunning else { showNotice("请在运行结束后再改名。"); return }
        bodyEdits.flush()
        do {
            try sessions.rename(session, to: name)
            lastWorkflow[projectID ?? ""] = workflowName
            objectWillChange.send()
        } catch { showNotice("改名失败：\(error.localizedDescription)") }
    }

    var workflowNames: [String] { sessions.workflows(for: projectID) }

    func flushDrafts() {
        bodyEdits.flush()
        sessions.flush()
    }

    func importWorkflow(from url: URL) throws {
        guard !runs.isRunning else { throw CanvasFileError("请在本项目运行结束后再导入。") }
        let next = try CanvasWorkflowFiles.read(url)
        bodyEdits.flush()
        replay = nil
        replaceDraft(next)
    }

    func exportWorkflow(to url: URL) async throws {
        bodyEdits.flush()
        let snapshot = document
        let resolve = runs.resolveAsset
        let missing = try await Task.detached(priority: .userInitiated) {
            var unreadable: Set<String> = []
            let expanded = try AssetReferenceExpansion.expand(snapshot) { reference in
                do {
                    guard let resolve else { throw CanvasFileError("项目存储不可用") }
                    return try resolve(reference)
                } catch {
                    unreadable.insert(reference)
                    return reference
                }
            }
            try CanvasDraftSnapshot.write(expanded).write(to: url, options: .atomic)
            return unreadable.count
        }.value
        showNotice(missing == 0 ? "已导出工作流 JSON。" : "有 \(missing) 张参考图无法读取，已保留引用")
    }

    func chooseWorkflowImport() {
        guard let file = CanvasWorkflowFiles.chooseImport() else { return }
        do { try importWorkflow(from: file); showNotice("已导入工作流，可撤销。") }
        catch { showNotice("导入失败：\(error.localizedDescription)") }
    }

    func chooseWorkflowExport() {
        bodyEdits.flush()
        guard let file = CanvasWorkflowFiles.chooseExport() else { return }
        Task {
            do { try await exportWorkflow(to: file) }
            catch { showNotice("导出失败：\(error.localizedDescription)") }
        }
    }

    func navigate(_ request: CanvasOpenRequest.Target) {
        switch request {
        case .project(let id): switchProject(id); replay = nil
        case .workflow(let id, let name): switchProject(id, workflow: name); replay = nil
        case .newWorkflow(let id): switchProject(id); newWorkflow(); replay = nil
        case .record(let id):
            guard let job = sessions.jobs.record(id) else { showNotice("这条画布运行记录已不存在。"); return }
            openRecord(job)
        }
    }

    private func openRecord(_ job: CanvasJob) {
        switchProject(job.labsProject, workflow: job.workflowName)
        let restored = job.draft.document.nodes.first { $0.id == job.focusNode }
        guard let restored, document.nodes.contains(where: { $0.id == restored.id && $0.data.defId == restored.data.defId }) else {
            runNodeToReveal = nil
            select([])
            if !runs.isRunning { runs.restoreStoredOutputs(workflowOutputs()) }
            replay = CanvasReplay(job: job, state: .graphChanged)
            return
        }
        runNodeToReveal = restored.id
        select([restored.id])
        if runs.isRunning {
            replay = CanvasReplay(job: job, state: session.isRunning(job) ? .showing : .waitForRun)
            return
        }
        showStoredResult(job)
    }

    func restoreRunDraft() {
        guard let replay, replay.state == .graphChanged, !runs.isRunning else { return }
        bodyEdits.flush()
        let job = sessions.jobs.record(replay.job.id) ?? replay.job
        replaceDraft(job.draft.document)
        if let node = job.focusNode {
            runNodeToReveal = node
            select([node])
        }
        showStoredResult(job)
    }

    /// 当前工作流各节点的最近结果。每次运行都会登记任务记录，所以只看记录即可，
    /// 不会把上一次打开旧记录时叠加的旧结果带过来。
    func workflowOutputs() -> [String: NodeOutput] {
        sessions.jobs.latestOutputs(project: projectID, workflow: workflowName, matching: document)
    }

    private func showStoredResult(_ job: CanvasJob) {
        let history = runs.environment.historyDirectory
        let missing = CanvasArchiveReference.missing(in: job, history: history)
        let definitions = Dictionary(uniqueKeysWithValues: job.draft.document.nodes.map { ($0.id, $0.data.defId) })
        let matching = Set(document.nodes.filter { definitions[$0.id] == $0.data.defId }.map(\.id))
        // 先铺整条工作流各节点的最近结果，再用这条记录自己的结果覆盖，
        // 只高亮进入的节点；不再把其它节点清空（用户反馈 2026-12-09）。
        var outputs = workflowOutputs()
        for (id, output) in job.outputs where matching.contains(id) { outputs[id] = output.value }
        if let id = job.focusNode, matching.contains(id) {
            if let error = job.error, outputs[id] == nil { outputs[id] = .init(status: .error, notes: error, mock: job.mock) }
            if missing, var output = outputs[id] {
                output.notes = [output.notes, "存档文件不存在"].compactMap { $0 }.joined(separator: "\n")
                outputs[id] = output
            }
        }
        runs.restoreStoredOutputs(outputs)
        replay = CanvasReplay(job: job, state: .showing, missingArchive: missing)
    }
}

@MainActor
enum CanvasRecordCamera {
    static func viewport(toReveal node: GraphNode, in view: GraphCanvasView) -> Viewport? {
        let frame = view.frame(of: node)
        let header = view.viewPoint(fromCanvas: CGPoint(x: frame.midX, y: frame.minY + view.theme.headerHeight / 2))
        // 50% 以下画布只画占位摘要，至少放大到能显示节点体。
        guard view.viewport.zoom < 0.5 || !view.bounds.contains(header) else { return nil }
        let zoom = max(view.viewport.zoom, 0.75)
        let top = max(view.theme.headerHeight, (view.bounds.height - frame.height * zoom) / 2)
        return Viewport(x: view.bounds.midX - frame.midX * zoom,
                        y: view.bounds.minY + top - frame.minY * zoom, zoom: zoom)
    }
}

func canvasProjectLabel(_ id: String?, projects: [Project]) -> String {
    guard let id else { return "未归属项目" }
    guard let project = projects.first(where: { $0.id == id }) else { return "项目 \(id)（不在当前列表）" }
    return project.isSample ? project.name + "（示例）" : project.name
}

/// 接收应用壳现有的环境对象；离屏/单元测试可直接给页面模型注入项目和导航请求。
struct CanvasWorkspaceBinding: ViewModifier {
    @EnvironmentObject private var store: WorkspaceStore
    @EnvironmentObject private var app: AppModel
    let canvas: CanvasPageModel
    var projectsOverride: [Project]? = nil

    func body(content: Content) -> some View {
        content
            .onChange(of: projectsOverride ?? store.projects, initial: true) { _, projects in canvas.projects = projects }
            .onChange(of: app.canvasRequest, initial: true) { _, request in
                guard let request else { return }
                canvas.navigate(request.target)
                app.canvasRequest = nil
            }
    }
}

struct CanvasReplayBanner: View {
    @ObservedObject var model: CanvasPageModel

    var body: some View {
        if let replay = model.replay {
            let job = model.sessions.jobs.record(replay.job.id) ?? replay.job
            HStack(spacing: Labs.gridGap) {
                VStack(alignment: .leading, spacing: Labs.radiusXS) {
                    Text(replay.state == .graphChanged ? "运行时的图与当前图不同" : "运行记录 · \(job.name)")
                        .font(Labs.bodyMedium)
                    if replay.state == .waitForRun { Text("请等待当前运行结束，再查看该次结果。").font(Labs.caption) }
                    if replay.missingArchive { Text("存档文件不存在").font(Labs.caption) }
                    if let error = job.error { Text(error).font(Labs.caption) }
                }
                LabsBadge(text: job.status.label, tone: job.status.tone)
                Spacer(minLength: 0)
                if replay.state == .graphChanged {
                    LabsButton(title: "恢复") { model.restoreRunDraft() }
                        .disabled(model.runs.isRunning)
                        .help("恢复运行时的图：整体替换当前草稿，可撤销。")
                } else if replay.state == .waitForRun {
                    LabsButton(title: "查看") { model.navigate(.record(job.id)) }.help("查看该次结果")
                        .disabled(model.runs.isRunning)
                }
                LabsButton(title: "", symbol: "xmark", kind: .icon) { model.replay = nil }
                    .accessibilityLabel("关闭运行记录提示")
            }
            .foregroundStyle(Labs.ink)
            .padding(.horizontal, Labs.pagePadding).padding(.vertical, Labs.radiusS)
            .background(Labs.wash)
        }
    }
}

struct CanvasJobsSection: View {
    @ObservedObject var jobs: CanvasJobs
    let projects: [Project]
    let open: (String) -> Void

    var body: some View {
        LabsSectionHeader("专业画布运行", subtitle: "打开记录可在画布中查看该次结果")
        if let issue = jobs.issue { LabsHint(text: issue) }
        if jobs.records.isEmpty { LabsHint(text: "暂无专业画布运行记录。") }
        else {
            LabsPanel(padding: 0) {
                LazyVStack(spacing: 0) {
                    ForEach(jobs.records) { job in
                        Button { open(job.id) } label: { row(job) }
                            .buttonStyle(.plain)
                            .accessibilityHint("打开对应项目的专业画布")
                        if job.id != jobs.records.last?.id { Divider().overlay(Labs.hairline) }
                    }
                }
            }
        }
    }

    private func row(_ job: CanvasJob) -> some View {
        HStack(spacing: Labs.gridGap) {
            Image(systemName: "clock").font(Labs.body).foregroundStyle(Labs.muted)
            VStack(alignment: .leading, spacing: Labs.radiusXS) {
                Text(job.name).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                let node = job.mode == .node ? nil : job.nodes.first { $0.id == job.focusNode }?.title
                Text([canvasProjectLabel(job.labsProject, projects: projects), node].compactMap { $0 }.joined(separator: " · "))
                    .font(Labs.caption).foregroundStyle(Labs.muted)
            }
            Spacer(minLength: 0)
            LabsBadge(text: job.status.label, tone: job.status.tone)
            VStack(alignment: .trailing, spacing: Labs.radiusXS) {
                let start = job.createdAt.formatted(.dateTime.year().month().day().hour(.twoDigits(amPM: .omitted))
                    .minute().second().locale(Locale(identifier: "zh_CN")))
                Text(start).accessibilityLabel("开始时间 \(start)")
                if job.status == .running {
                    TimelineView(.periodic(from: job.createdAt, by: 1)) { context in
                        Text("耗时 \(max(0, context.date.timeIntervalSince(job.createdAt)).formatted(.number.precision(.fractionLength(0)))) 秒")
                    }
                } else if let duration = job.durationMs {
                    Text("耗时 \((Double(duration) / 1_000).formatted(.number.precision(.fractionLength(1)))) 秒")
                } else { Text("耗时未知") }
            }.font(Labs.caption).monospacedDigit().foregroundStyle(Labs.muted)
            Image(systemName: "chevron.right").font(Labs.caption).foregroundStyle(Labs.muted)
        }
        .padding(Labs.gridGap)
        .contentShape(Rectangle())
    }

}

private extension CanvasJob.Status {
    var tone: LabsBadge.Tone {
        switch self {
        case .running: .accent
        case .done: .success
        case .error: .danger
        case .interrupted: .neutral
        }
    }
}
