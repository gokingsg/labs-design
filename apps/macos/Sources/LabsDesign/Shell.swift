import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: WorkspaceStore
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: ProjectLibrary
    @Environment(\.captureServices) private var captureServices
    @Environment(\.accessibilityReduceMotion) private var reduced
    /// 专业画布的图与运行状态随窗口存活：切换侧栏不丢图，运行中离开页面结果仍会落回（集成修正，2026-12-08）。
    /// 草稿落盘仍归 PC08，退出应用后不保留。
    @StateObject private var canvasModel = CanvasPageModel()
    /// 专业画布第一次打开后常驻：切到其它页面只隐藏，回来不重建画布、不重拍节点快照（用户建议 2026-12-09）。
    @State private var canvasResident = false

    private var onCanvas: Bool { model.route == .canvas }

    var body: some View {
        HStack(spacing: 0) {
            SidebarView()
            Rectangle().fill(Labs.hairline).frame(width: Labs.hairlineWidth)
            ZStack {
                if canvasResident || onCanvas {
                    CanvasPage(model: canvasModel)
                        .opacity(onCanvas ? 1 : 0)
                        .allowsHitTesting(onCanvas)
                        .disabled(!onCanvas)
                        .accessibilityHidden(!onCanvas)
                }
                if !onCanvas { page }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(\.captureServices, captureServices ?? (CanvasDataDirectory.isTesting ? nil : CaptureLiveServices.make(library: library)))
        .onAppear {
            canvasModel.attach(library: library)
            if onCanvas { canvasResident = true }
        }
        .onChange(of: model.route) { old, new in
            if new == .canvas { canvasResident = true }
            // 隐藏的画布不能留着键盘焦点，否则在别的页面按删除键会删节点。
            if old == .canvas, new != .canvas { canvasModel.resignKeyboard() }
        }
        .background(Labs.paper)
        .ignoresSafeArea(.container, edges: .top)
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                LabsToast(text: toast).id(toast).padding(.bottom, 24)
                    .transition(reduced ? .opacity : .opacity.combined(with: .offset(y: 10)))
            }
        }
        .animation(reduced ? nil : LabsMotion.toast, value: model.toast)
        .sheet(isPresented: $model.showNewProject) {
            NewProjectSheet().environmentObject(store).environmentObject(model)
        }
    }

    @ViewBuilder private var page: some View {
        switch model.route {
        case .projects: ProjectsPage()
        case .project(let id): ProjectDetailPage(projectID: id)
        case .documents: DocumentsPage()
        case .assets: AssetsPage()
        case .styles: StylesPage()
        case .inspiration: InspirationPage()
        case .elements: ElementsPage()
        case .calendar: CalendarPage()
        case .tasks: TasksPage()
        case .account: AccountPage()
        case .styleguide: StyleGuidePage()
        case .canvas: EmptyView()  // 由常驻层显示
        case .apps: AppsLibraryPage(projectID: canvasModel.projectID)
        case .capture: CapturePage(projectID: canvasModel.projectID)
        case .website:
            PlaceholderPage(title: "网站画布", subtitle: "从结构到双宽交付", items: [
                ("rectangle.split.2x1", "双宽检查", "1440 与 375 两个宽度通过检查后再导出。"),
                ("square.grid.2x2", "模块编排", "模块、变体和内容，在同一处组织。"),
                ("arrow.down.doc", "离线导出", "保留 HTML、资源和可追溯的渲染证据。")])
        }
    }
}

struct SidebarView: View {
    @EnvironmentObject private var store: WorkspaceStore
    @EnvironmentObject private var model: AppModel
    @Environment(\.openSettings) private var openSettings
    private struct Group { var title: String; var items: [Item] }
    private struct Item { var title: String; var symbol: String; var route: Route }
    private var groups: [Group] { [
        Group(title: "工作", items: [
            Item(title: "工作日历", symbol: "calendar", route: .calendar),
            Item(title: "我的项目", symbol: "folder", route: .projects),
            Item(title: "任务记录", symbol: "checklist", route: .tasks)]),
        Group(title: "设计", items: [
            Item(title: "专业画布", symbol: "point.3.connected.trianglepath.dotted", route: .canvas),
            Item(title: "应用库", symbol: "square.grid.2x2", route: .apps),
            Item(title: "网站画布", symbol: "rectangle.3.group", route: .website),
            Item(title: "网页抓取", symbol: "globe", route: .capture)]),
        Group(title: "资产", items: [
            Item(title: "素材", symbol: "photo.on.rectangle", route: .assets),
            Item(title: "风格", symbol: "swatchpalette", route: .styles),
            Item(title: "灵感", symbol: "lightbulb", route: .inspiration),
            Item(title: "元素", symbol: "square.3.layers.3d", route: .elements),
            Item(title: "文档", symbol: "doc.text", route: .documents)])
    ] }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "square.stack.3d.up.fill").font(Labs.font(16, .medium))
                Text("Labs Design").font(Labs.font(15, .semibold)).tracking(-0.5)
                Spacer(minLength: 0)
            }.foregroundStyle(Labs.ink).padding(.horizontal, 18).padding(.top, 49).padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(groups, id: \.title) { group in
                        LabsSidebarGroupLabel(title: group.title)
                        ForEach(group.items, id: \.route) { item in
                            LabsSidebarRow(title: item.title, symbol: item.symbol, selected: isSelected(item.route),
                                           badge: item.route == .projects ? "\(store.projects.count)" : nil) { model.route = item.route }
                                .padding(.horizontal, 10)
                        }
                    }
                }.padding(.bottom, 16)
            }.scrollIndicators(.hidden)
            VStack(spacing: 2) {
                LabsSidebarRow(title: "界面与动效", symbol: "slider.horizontal.3", selected: model.route == .styleguide, badge: nil) { model.route = .styleguide }
                LabsSidebarRow(title: "我的账号", symbol: "person.crop.circle", selected: model.route == .account) { model.route = .account }
                LabsSidebarRow(title: "设置", symbol: "gearshape", selected: false, badge: nil) { openSettings() }
            }.padding(.horizontal, 10).padding(.bottom, 14)
        }.frame(width: Labs.sidebarWidth).background(Labs.sidebar)
    }
    private func isSelected(_ route: Route) -> Bool {
        if case .project = model.route { return route == .projects }
        return route == model.route
    }
}

// 二级页面的唯一骨架。旧 PageContainer 保留为兼容入口。
struct PageScaffold<Toolbar: View, Content: View>: View {
    @ViewBuilder var toolbar: Toolbar
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: Labs.titlebarInset)
            toolbar
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Labs.paper)
    }
}
struct PageContainer<Toolbar: View, Content: View>: View {
    @ViewBuilder var toolbar: Toolbar
    @ViewBuilder var content: Content
    var body: some View { PageScaffold { toolbar } content: { content } }
}

struct PlaceholderPage: View {
    var title: String
    var subtitle: String
    var items: [(String, String, String)]
    var body: some View {
        PageContainer {
            LabsToolbar(title: title, subtitle: subtitle) { LabsBadge(text: "尚未接入", tone: .neutral) }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    LabsEmpty(symbol: items.first?.0 ?? "square.grid.2x2", title: "原生工作区正在准备中", detail: "本轮预览聚焦界面与交互，不执行模型任务。")
                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: item.0).font(Labs.font(16, .light)).foregroundStyle(Labs.muted)
                                .frame(width: 36, height: 36).background(Labs.subtle).clipShape(RoundedRectangle(cornerRadius: Labs.radiusM))
                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.1).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                                Text(item.2).font(Labs.caption).foregroundStyle(Labs.muted)
                            }
                            Spacer()
                        }.labsEntrance(index: index)
                    }
                }.frame(maxWidth: 560).frame(maxWidth: .infinity)
                    .padding(Labs.pagePadding)
            }
        }
    }
}
