import LabsGraphCore
import LabsGraphRunner
import SwiftUI

struct CanvasToolbar: View {
    @ObservedObject var model: CanvasPageModel
    var compact: Bool
    var showInspector: Bool
    var status: [String: RunStatus]?
    var toggleInspector: () -> Void
    var confirmClear: () -> Void
    @State private var showMore = false
    @State private var publishing: PublishSheet?
    @State private var showHistory = false
    @State private var renaming = false
    @State private var renameText = ""
    @EnvironmentObject private var navigation: AppModel

    private struct PublishSheet: Identifiable {
        let id = UUID()
        let graph: PublishedGraph
        let node: String?
        let alphaProject: String?
    }

    var body: some View {
        VStack(spacing: 0) {
            LabsToolbar(title: "专业工作台", subtitle: "\(model.document.nodes.count) 个节点 / \(model.document.edges.count) 条连线 · \(model.saveStatus.label)") {
                runButton
                if !compact { history }
                LabsButton(title: "更多", symbol: "chevron.down") { showMore.toggle() }
                    .popover(isPresented: $showMore, arrowEdge: .bottom) { more }
                if !compact { publish }
                LabsButton(title: "", symbol: "sidebar.right", kind: .icon, action: toggleInspector)
                    .accessibilityLabel(inspectorAction).help(inspectorAction)
            }
            HStack(spacing: Labs.gridGap) {
                projectMenu
                workflowMenu
                if let status {
                    let counts = CanvasRunCounts(status: status, nodeIDs: Set(model.document.nodes.map(\.id)))
                    LabsBadge(text: "运行中 \(counts.running)", tone: .accent)
                    LabsBadge(text: "完成 \(counts.completed)", tone: .success)
                    LabsBadge(text: "失败 \(counts.failed)", tone: .danger)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Labs.pagePadding).padding(.vertical, Labs.radiusS)
            .background(Labs.paper)
            .overlay(alignment: .bottom) { Rectangle().fill(Labs.hairline).frame(height: Labs.hairlineWidth) }
        }
        .sheet(item: $publishing) { sheet in
            if let project = sheet.alphaProject {
                AppsAlphaDraftDialog(graph: sheet.graph, selectedID: sheet.node,
                    project: .init(id: project, name: AlphaAccessRoles.projectName(for: project),
                                   workflows: AlphaAccessRoles.defaultWorkflows[project] ?? [:]))
            } else {
                AppsPublishDialog(graph: sheet.graph, selectedID: sheet.node, library: .appDefault()) { navigation.route = .apps }
            }
        }
        .sheet(isPresented: $showHistory) { CanvasBodyHistoryDialog(model: model) }
    }

    /// 一个项目可有多份工作流（用户决定 2026-12-09）：切换、新建空白工作流、改名。
    private var workflowMenu: some View {
        Menu {
            ForEach(model.workflowNames, id: \.self) { name in
                Button { model.switchWorkflow(name) } label: {
                    if model.workflowName == name { Label(name, systemImage: "checkmark") } else { Text(name) }
                }
            }
            Divider()
            Button { model.newWorkflow() } label: { Label("新建工作流", systemImage: "plus") }
            Button {
                renameText = model.workflowName
                renaming = true
            } label: { Label("重命名当前工作流…", systemImage: "pencil") }
            .disabled(model.runs.isRunning)
        } label: {
            menuLabel("工作流：\(model.workflowName)", symbol: "point.3.connected.trianglepath.dotted")
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .fixedSize()
        .help("切换或新建本项目的工作流；每份工作流有独立的画布、撤销历史和运行记录。")
        .alert("重命名工作流", isPresented: $renaming) {
            TextField("工作流名称", text: $renameText)
            Button("取消", role: .cancel) {}
            Button("确定") { model.renameWorkflow(to: renameText) }
        }
    }

    /// 项目、工作流切换器用 Labs 自己的样式（浅灰填充 + 小箭头），不用系统弹出按钮的蓝色箭头（用户反馈 2026-12-10）。
    private func menuLabel(_ title: String, symbol: String) -> some View {
        HStack(spacing: Labs.radiusS) {
            Image(systemName: symbol).foregroundStyle(Labs.muted)
            Text(title).foregroundStyle(Labs.ink).lineLimit(1)
            Image(systemName: "chevron.down").font(Labs.micro).foregroundStyle(Labs.muted)
        }
        .font(Labs.caption)
        .padding(.horizontal, Labs.radiusL)
        .frame(height: Labs.controlHeight)
        .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusM))
        .contentShape(RoundedRectangle(cornerRadius: Labs.radiusM))
    }

    private var projectMenu: some View {
        Menu {
            Button { model.switchProject(nil) } label: {
                if model.projectID == nil { Label("未归属项目", systemImage: "checkmark") }
                else { Text("未归属项目") }
            }
            if !model.projects.isEmpty { Divider() }
            ForEach(model.projects) { project in
                let title = project.isSample ? project.name + "（示例）" : project.name
                Button { model.switchProject(project.id) } label: {
                    if model.projectID == project.id { Label(title, systemImage: "checkmark") }
                    else { Text(title) }
                }
            }
        } label: {
            menuLabel("项目：\(model.projectLabel)", symbol: "folder")
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .fixedSize()
        .help("切换 Labs 项目；每个项目有独立的草稿和撤销历史。")
    }

    // 源 App.jsx 顶栏「模拟试跑」原生改为真实「运行整图」（用户决定 2026-12-09）；整图运行时改为「停止」。
    @ViewBuilder private var runButton: some View {
        if model.runs.activity == .live {
            LabsButton(title: "停止", symbol: "stop") { model.runs.cancel() }
                .help("取消本次整图运行；正在运行的节点结束后停止")
        } else {
            LabsButton(title: "运行整图", symbol: "play") { model.runGraph() }
                .disabled(model.runs.isRunning || model.document.nodes.isEmpty)
                .help("按连线顺序依次执行全部节点，会调用 Alpha 并消耗平台额度。")
        }
    }

    private var inspectorAction: String { showInspector ? "收起节点属性" : "展开节点属性" }
    private var history: some View {
        LabsButton(title: "运行历史", symbol: "clock") { showHistory = true }
    }
    private var publish: some View {
        LabsButton(title: "封装为应用", kind: .primary) { openPublish(export: false) }
    }

    private func openPublish(export: Bool) {
        let graph = PublishedGraph(model.document)
        let node = model.selection.count == 1 ? model.selection.first : nil
        let selected = graph.nodes.first { $0.id == node }?.id
        showMore = false
        publishing = PublishSheet(graph: graph, node: selected, alphaProject: export ? model.runs.projectId : nil)
    }

    private func pending(_ title: String, symbol: String? = nil, reason: String, kind: LabsButtonStyle.Kind = .secondary) -> some View {
        LabsButton(title: title, symbol: symbol, kind: kind) {}.disabled(true)
            .help(reason).accessibilityHint(reason)
    }

    private var more: some View {
        VStack(alignment: .leading, spacing: Labs.radiusXS) {
            if compact {
                LabsButton(title: "运行历史", symbol: "clock", kind: .quiet) {
                    showMore = false; showHistory = true
                }
                LabsButton(title: "封装为应用", kind: .quiet) { openPublish(export: false) }
                Divider()
            }
            let selectionOnly = model.selection.count >= 2
            let running = model.runs.isRunning
            LabsButton(title: selectionOnly ? "整理所选节点" : "整理布局", kind: .quiet) {
                showMore = false
                model.tidyLayout(selectionOnly: selectionOnly)
            }.disabled(running || model.document.nodes.isEmpty)
                .help(running ? "运行中不可整理布局" : "从左到右排列节点，可撤销。")
            LabsButton(title: "导入工作流", kind: .quiet) {
                showMore = false; model.chooseWorkflowImport()
            }.disabled(model.runs.isRunning)
                .help("从 JSON 导入并替换当前草稿，可撤销；运行中不可导入。")
            LabsButton(title: "导出工作流 JSON", kind: .quiet) {
                showMore = false; model.chooseWorkflowExport()
            }
            moreItem("存入素材", reason: UnavailableCanvasProjectAssetWriter.reason)
            LabsButton(title: "导出 alphamate 草案", kind: .quiet) { openPublish(export: true) }
            moreItem("Alpha 项目与凭证", reason: "账号与项目设置待接入")
            Divider()
            HStack {
                LabsButton(title: "撤销", symbol: "arrow.uturn.backward", kind: .quiet) {
                    showMore = false; model.undo()
                }.disabled(!model.canUndo)
                LabsButton(title: "重做", symbol: "arrow.uturn.forward", kind: .quiet) {
                    showMore = false; model.redo()
                }.disabled(!model.canRedo)
            }
            LabsButton(title: "清空画布", symbol: "trash", kind: .quiet) {
                showMore = false; confirmClear()
            }.disabled(model.document.nodes.isEmpty && model.document.edges.isEmpty)
        }.padding(Labs.gridGap)
    }

    private func moreItem(_ title: String, reason: String) -> some View {
        HStack(spacing: Labs.radiusS) {
            pending(title, reason: reason, kind: .quiet)
            Text(reason).font(Labs.micro).foregroundStyle(Labs.muted)
        }
    }
}

struct CanvasRunCounts {
    private(set) var running = 0
    private(set) var completed = 0
    private(set) var failed = 0

    init(status: [String: RunStatus], nodeIDs: Set<String>) {
        for (id, state) in status where nodeIDs.contains(id) {
            switch state {
            case .running: running += 1
            case .done: completed += 1
            case .error: failed += 1
            case .idle, .queued, .skipped: break
            }
        }
    }
}
