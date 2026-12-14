import SwiftUI
import LabsWebsiteCore

@MainActor
struct WebsiteCanvasPage: View {
    @StateObject private var model: WebsiteCanvasModel
    @ObservedObject private var library: ProjectLibrary
    @State private var projectID: String?
    @State private var projectError: String?

    private let requestedProjectID: String?
    private let drawer: ((WebsiteCanvasModel) -> AnyView)?
    private let inspector: ((WebsiteCanvasModel) -> AnyView)?
    private let designBoard: ((WebsiteCanvasModel) -> AnyView)?
    private let stageAction: ((WebsiteCanvasModel) -> AnyView)?
    private let highlightedGap: Int?

    init(model: WebsiteCanvasModel, library: ProjectLibrary, projectID: String? = nil,
         drawer: ((WebsiteCanvasModel) -> AnyView)? = nil,
         inspector: ((WebsiteCanvasModel) -> AnyView)? = nil,
         designBoard: ((WebsiteCanvasModel) -> AnyView)? = nil,
         stageAction: ((WebsiteCanvasModel) -> AnyView)? = nil,
         highlightedGap: Int? = nil) {
        _model = StateObject(wrappedValue: model)
        self.library = library
        requestedProjectID = projectID
        _projectID = State(initialValue: projectID ?? model.project?.id)
        self.drawer = drawer; self.inspector = inspector; self.designBoard = designBoard
        self.stageAction = stageAction; self.highlightedGap = highlightedGap
    }

    private struct ProjectChoice: Equatable {
        let id: String?
        let project: WebsiteProject?
    }

    private var projects: [ProjectLibrary.Item] { library.items }
    private var project: WebsiteProject? {
        guard let item = projects.first(where: { $0.id == projectID }), item.status != .missing, let root = item.root else { return nil }
        return WebsiteProject(id: item.id, name: item.name, root: root, style: item.manifest?.style,
                              writable: item.status == .available)
    }

    var body: some View {
        PageScaffold {
            LabsToolbar(title: "网站画布", subtitle: model.project?.name ?? "尚未选择项目") {
                projectPicker
                historyControls
                WebsiteAgentToolbarEntry(model: model)
                primaryAction
            }
        } content: {
            VStack(spacing: 0) {
                stageBar
                if model.project != nil, model.readOnly {
                    LabsHint(text: "当前项目为只读，可以查看草稿，不能修改网站。", symbol: "lock")
                        .frame(maxWidth: .infinity).background(Labs.warningSoft)
                }
                if model.project == nil {
                    LabsEmpty(symbol: "folder", title: "选择网站项目", detail: "从页头选择已绑定本地文件夹的项目。")
                        .frame(maxHeight: .infinity)
                } else { workspace }
            }
        }
        .modifier(WebsiteAgentPresentation(model: model))
        .alert("移除被引用的区块？", isPresented: Binding(get: { model.pendingRemoval != nil },
                set: { if !$0 { model.pendingRemoval = nil } }), presenting: model.pendingRemoval) { block in
            Button("取消", role: .cancel) {}
            Button("移除并稍后修正", role: .destructive) { model.apply(.removeBlock(block.id)) }
        } message: { block in
            Text("「" + model.incomingLinks(to: block.id).joined(separator: "、") + "」含有指向此区块的链接。移除后需在内容阶段重新选择目标。")
        }
        .background { WebsiteCanvasKeyMonitor(model: model).allowsHitTesting(false) }
        .overlay(alignment: .bottom) {
            if let error = model.lastError ?? projectError {
                LabsToast(text: error).padding(.bottom, Labs.gridGap)
                    .task(id: error) {
                        do { try await Task.sleep(for: .seconds(4)) } catch { return }
                        if model.lastError == error { model.clearError() }
                        if projectError == error { projectError = nil }
                    }
            }
        }
        .onChange(of: requestedProjectID) { old, new in
            if projectID == old || new != nil { projectID = new }
        }
        .onChange(of: ProjectChoice(id: projectID, project: project), initial: true) { _, choice in
            // 允许集成方在 ProjectLibrary 加载前挂载已经打开的项目。
            if choice.project == nil, let id = choice.id, id == model.project?.id,
               !projects.contains(where: { $0.id == id }) { return }
            switchProject(to: choice.project)
        }
        .onDisappear {
            model.canvasDrag.cancel()
            model.drawer = nil
            model.finishContentEditing()
            model.flushSave()
        }
    }

    private func switchProject(to project: WebsiteProject?) {
        guard !model.renderState.isRunning else { projectID = model.project?.id; return }
        if var opened = model.project, let project,
           opened.root.standardizedFileURL.path == project.root.standardizedFileURL.path {
            // 文件夹 URL 是否带末尾斜杠不应触发重开，避免清掉选择、阶段或撤销栈。
            opened.root = project.root
            if opened == project { projectError = nil; return }
        }
        if project == model.project {
            projectError = project == nil && projectID != nil ? "找不到项目文件夹，请到「我的项目」重新定位。" : nil
            return
        }
        guard model.finishContentEditing() else { projectID = model.project?.id; return }
        model.flushSave()
        guard !model.hasUnsavedChanges else { projectID = model.project?.id; return }
        projectError = nil
        if let project { model.open(project); model.stage = .wireframe }
        else {
            model.close()
            if projectID != nil { projectError = "找不到项目文件夹，请到「我的项目」重新定位。" }
        }
    }

    private var projectPicker: some View {
        Picker("项目", selection: $projectID) {
            Text("选择项目").tag(nil as String?)
            if let projectID, !projects.contains(where: { $0.id == projectID }) {
                Text(model.project?.name ?? "当前项目（未绑定文件夹）").tag(Optional(projectID))
            }
            ForEach(projects) { item in
                Text(item.name + (item.status == .missing ? "（未找到文件夹）" : "")).tag(Optional(item.id))
            }
        }
        .font(Labs.caption).fixedSize().disabled(model.renderState.isRunning)
    }

    private var historyControls: some View {
        HStack(spacing: Labs.radiusXS) {
            LabsButton(title: "", symbol: "arrow.uturn.backward", kind: .icon) { model.undo() }
                .accessibilityLabel("撤销").help("撤销（⌘Z）").disabled(!model.canEdit || !model.canUndo)
            LabsButton(title: "", symbol: "arrow.uturn.forward", kind: .icon) { model.redo() }
                .accessibilityLabel("重做").help("重做（⇧⌘Z）").disabled(!model.canEdit || !model.canRedo)
        }
    }

    @ViewBuilder private var primaryAction: some View {
        switch model.stage {
        case .wireframe:
            LabsButton(title: "确认白模，填写内容", kind: .primary) { model.stage = .content }
                .disabled(model.draft.blocks.isEmpty)
        case .content, .design:
            if let stageAction { stageAction(model) }
            else if model.stage == .content {
                LabsButton(title: "生成", kind: .primary) {}.disabled(true).help("生成确认待接入")
            }
        }
    }

    private var stageBar: some View {
        HStack(spacing: Labs.gridGap) {
            LabsSegmented(items: WebsiteCanvasModel.Stage.allCases, label: { $0.title }, selection: $model.stage)
                .disabled(model.project == nil || model.renderState.isRunning)
            Text(model.stage.hint).lineLimit(1)
            Spacer(minLength: 0)
            if model.hasUnsavedChanges { LabsBadge(text: "有未保存改动", tone: .warning) }
            Text("\(model.draft.blocks.count) / \(WebsiteLimits.blocks) 个区块").fixedSize()
            if let style = model.style { Text("风格 · \(style.name)").lineLimit(1) }
        }
        .font(Labs.caption).foregroundStyle(Labs.muted)
        .padding(.horizontal, Labs.pagePadding).frame(height: Labs.listRowHeight)
        .background(Labs.paper)
        .overlay(alignment: .bottom) { Labs.hairline.frame(height: Labs.hairlineWidth) }
    }

    private var workspace: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    if drawer == nil {
                        VStack(spacing: Labs.radiusS) {
                            Image(systemName: "sidebar.left").font(Labs.canvasRailIcon)
                            Text("抽屉待接入").font(Labs.micro)
                        }
                        .foregroundStyle(Labs.quiet).frame(width: Labs.canvasRailWidth)
                        .frame(maxHeight: .infinity, alignment: .top).padding(.top, Labs.nodeInset)
                        .background(Labs.sidebar)
                        Labs.hairline.frame(width: Labs.hairlineWidth)
                    } else { Color.clear.frame(width: Labs.canvasRailWidth) }
                    if model.stage == .design {
                        if let designBoard { designBoard(model) } else { pending("设计画板待接入") }
                    } else {
                        ZStack {
                            WebsiteArtboard(model: model, highlightedGap: highlightedGap)
                            // 空草稿的开始页（docs/22 §7.2）；抽屉展开时避开浮动面板。
                            if WebsiteStartView.isVisible(for: model) {
                                WebsiteStartView(model: model)
                                    .padding(.leading, drawer != nil && model.drawer != nil ? Labs.canvasPanelWidth : 0)
                                    .background(Labs.wash)
                                    .overlay(alignment: .top) {
                                        if model.canvasDrag.insertionIndex == 0 {
                                            WebsiteBoardInsertionIndicator(zoom: 1).padding(Labs.pagePadding)
                                                .padding(.leading, drawer != nil && model.drawer != nil ? Labs.canvasPanelWidth : 0)
                                        }
                                    }
                            }
                        }
                    }
                }
                if let drawer { drawer(model).frame(maxHeight: .infinity, alignment: .topLeading) }
            }
            .overlay { WebsiteCanvasDragLabel(session: model.canvasDrag) }
            .coordinateSpace(name: WebsiteCanvasDragSession.coordinateSpace)
            .onChange(of: model.canEdit) { _, editable in if !editable { model.canvasDrag.cancel() } }
            Labs.hairline.frame(width: Labs.hairlineWidth)
            Group {
                if model.stage == .wireframe { WebsiteStructureInspector(model: model) }
                else if let inspector { inspector(model) }
                else { pending("\(model.stage.title)检查器待接入") }
            }.frame(width: Labs.canvasPanelWidth + Labs.pagePadding)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func pending(_ title: String) -> some View {
        LabsEmpty(symbol: "rectangle.dashed", title: title, detail: "此区域为接入预留。")
            .frame(maxHeight: .infinity).background(Labs.sidebar)
    }
}
