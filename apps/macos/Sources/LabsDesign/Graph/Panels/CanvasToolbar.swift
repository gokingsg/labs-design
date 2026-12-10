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
    @State private var showProjects = false
    @State private var showWorkflows = false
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
        // 顶栏一行（用户决定 2026-12-10）：项目、工作流切换器并入顶栏，去掉第二栏和运行计数；按钮文案两个字以控制宽度。
        LabsToolbar(title: "专业工作台", subtitle: "\(model.document.nodes.count) 个节点 / \(model.document.edges.count) 条连线 · \(model.saveStatus.label)") {
            projectMenu
            workflowMenu
            runButton
            if !compact { history }
            LabsButton(title: "更多", symbol: "chevron.down") { showMore.toggle() }
                .popover(isPresented: $showMore, arrowEdge: .bottom) { more }
            if !compact { publish }
            LabsButton(title: "", symbol: "sidebar.right", kind: .icon, action: toggleInspector)
                .accessibilityLabel(inspectorAction).help(inspectorAction)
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
        CanvasSwitcherButton(title: model.workflowName, symbol: "point.3.connected.trianglepath.dotted",
                             help: "工作流：\(model.workflowName)。切换或新建本项目的工作流；每份工作流有独立的画布、撤销历史和运行记录。") {
            showWorkflows.toggle()
        }
        .popover(isPresented: $showWorkflows, arrowEdge: .bottom) {
            CanvasSwitcherList(heading: "工作流") {
                ForEach(model.workflowNames, id: \.self) { name in
                    CanvasSwitcherRow(title: name, selected: model.workflowName == name) {
                        showWorkflows = false; model.switchWorkflow(name)
                    }
                }
                Divider()
                LabsButton(title: "新建工作流", symbol: "plus", kind: .quiet) {
                    showWorkflows = false; model.newWorkflow()
                }
                LabsButton(title: "重命名当前工作流…", symbol: "pencil", kind: .quiet) {
                    showWorkflows = false
                    renameText = model.workflowName
                    renaming = true
                }.disabled(model.runs.isRunning)
            }
        }
        .alert("重命名工作流", isPresented: $renaming) {
            TextField("工作流名称", text: $renameText)
            Button("取消", role: .cancel) {}
            Button("确定") { model.renameWorkflow(to: renameText) }
        }
    }

    private var projectMenu: some View {
        CanvasSwitcherButton(title: model.projectLabel, symbol: "folder",
                             help: "项目：\(model.projectLabel)。切换 Labs 项目；每个项目有独立的草稿和撤销历史。") {
            showProjects.toggle()
        }
        .popover(isPresented: $showProjects, arrowEdge: .bottom) {
            CanvasSwitcherList(heading: "项目") {
                CanvasSwitcherRow(title: "未归属项目", selected: model.projectID == nil) {
                    showProjects = false; model.switchProject(nil)
                }
                if !model.projects.isEmpty { Divider() }
                ForEach(model.projects) { project in
                    CanvasSwitcherRow(title: project.isSample ? project.name + "（示例）" : project.name,
                                      selected: model.projectID == project.id) {
                        showProjects = false; model.switchProject(project.id)
                    }
                }
            }
        }
    }

    // 源 App.jsx 顶栏「模拟试跑」原生改为真实「运行整图」（用户决定 2026-12-09）；整图运行时改为「停止」。
    @ViewBuilder private var runButton: some View {
        if model.runs.activity == .live {
            LabsButton(title: "停止", symbol: "stop") { model.runs.cancel() }
                .help("取消本次整图运行；正在运行的节点结束后停止")
        } else {
            LabsButton(title: "运行", symbol: "play") { model.runGraph() }
                .disabled(model.runs.isRunning || model.document.nodes.isEmpty)
                .help("按连线顺序依次执行全部节点，会调用 Alpha 并消耗平台额度。")
        }
    }

    private var inspectorAction: String { showInspector ? "收起节点属性" : "展开节点属性" }
    private var history: some View {
        LabsButton(title: "历史", symbol: "clock") { showHistory = true }.help("运行历史")
    }
    private var publish: some View {
        LabsButton(title: "发布", kind: .primary) { openPublish(export: false) }.help("封装为应用并发布到应用库")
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
                LabsButton(title: "发布", kind: .quiet) { openPublish(export: false) }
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

/// 顶栏的项目、工作流切换器：与其它顶栏按钮同一描边样式，右侧带向下箭头，一看就是下拉（用户反馈 2026-12-10）。
private struct CanvasSwitcherButton: View {
    var title: String
    var symbol: String
    var help: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: Labs.radiusS) {
                Image(systemName: symbol).foregroundStyle(Labs.muted)
                Text(title).lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.down").font(Labs.micro).foregroundStyle(Labs.muted)
            }
            .frame(maxWidth: Labs.canvasSwitcherMaxWidth)
        }
        .buttonStyle(LabsButtonStyle(kind: .secondary))
        .fixedSize()
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct CanvasSwitcherList<Content: View>: View {
    var heading: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: Labs.radiusXS) {
            Text(heading).font(Labs.groupLabel).foregroundStyle(Labs.muted).padding(.horizontal, Labs.radiusM)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .padding(Labs.radiusL)
        .frame(minWidth: Labs.searchWidth, alignment: .leading)
    }
}

private struct CanvasSwitcherRow: View {
    var title: String
    var selected: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: Labs.radiusS) {
                Image(systemName: "checkmark").font(Labs.micro).opacity(selected ? 1 : 0)
                Text(title).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(LabsButtonStyle(kind: .quiet, fullWidth: true))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
