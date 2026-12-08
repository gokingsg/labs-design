import SwiftUI

// MARK: - 我的项目

struct ProjectsPage: View {
    @EnvironmentObject private var store: WorkspaceStore
    @EnvironmentObject private var model: AppModel

    private var filtered: [Project] {
        let key = model.search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return store.projects }
        return store.projects.filter { $0.name.localizedCaseInsensitiveContains(key) || $0.brief.localizedCaseInsensitiveContains(key) }
    }

    var body: some View {
        PageContainer {
            LabsToolbar(title: "我的项目", subtitle: "\(store.projects.count) 个项目 · \(store.sourceLabel)") {
                LabsTextField(placeholder: "搜索项目", text: $model.search).frame(width: Labs.searchWidth)
                LabsButton(title: "新建项目", symbol: "plus", kind: .primary) { model.showNewProject = true }
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if store.isSample {
                        LabsHint(text: "当前为示例项目，仅用于界面演示。", symbol: "info.circle")
                    }
                    if filtered.isEmpty {
                        LabsEmpty(symbol: "folder", title: "没有匹配的项目", detail: "换个关键词，或新建一个项目。", actionTitle: "新建项目") { model.showNewProject = true }
                    } else {
                        LazyVGrid(columns: galleryColumns, alignment: .leading, spacing: Labs.gridGap) {
                            ForEach(Array(filtered.enumerated()), id: \.element.id) { index, project in
                                ProjectCard(project: project) { model.route = .project(project.id) }
                                    .labsEntrance(index: index)
                            }
                        }
                    }
                    Divider().overlay(Labs.hairline)
                    templatesSection
                }
                .frame(maxWidth: Labs.contentMaxWidth, alignment: .leading)
                .padding(Labs.pagePadding)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var templatesSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            LabsSectionHeader("从一个想法开始", subtitle: "三种起手方向 · 静态示意，非生成结果")
            LazyVGrid(columns: galleryColumns, alignment: .leading, spacing: Labs.gridGap) {
                ForEach(Array(templates.enumerated()), id: \.element.name) { index, template in
                    Button { model.showNewProject = true } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            LabsPreview(kind: template.kind).frame(height: 104).clipped()
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(template.name).font(Labs.font(13, .semibold)).foregroundStyle(Labs.ink)
                                    Spacer()
                                    Image(systemName: "arrow.up.right").font(Labs.font(11)).foregroundStyle(Labs.quiet)
                                }
                                Text(template.detail).font(Labs.caption).foregroundStyle(Labs.muted)
                            }.padding(14)
                        }
                        .frame(width: Labs.cardWidth, alignment: .leading)
                        .demoCard()
                        .labsCardInteraction()
                    }
                    .buttonStyle(.plain)
                    .labsEntrance(index: index)
                }
            }
        }
    }

    private let templates: [(name: String, detail: String, kind: String)] = [
        ("活动与品牌", "主视觉、报名与活动议程", "editorial"),
        ("产品与服务", "价值主张、特性与行动入口", "dark"),
        ("演示与提案", "清晰结构，讲好一个故事", "system")
    ]
}

struct ProjectCard: View {
    var project: Project
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                LabsPreview(kind: project.style)
                    .frame(height: Labs.coverHeight)
                    .clipped()
                    .overlay(alignment: .bottomTrailing) {
                        Text("设计示意").font(Labs.font(10, .medium)).foregroundStyle(Labs.muted)
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .background(Labs.paper.opacity(0.94), in: RoundedRectangle(cornerRadius: Labs.radiusXS))
                            .padding(10)
                    }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(project.name).font(Labs.font(14, .semibold)).foregroundStyle(Labs.ink).lineLimit(1)
                        Spacer(minLength: 0)
                        if project.isSample { Text("示例").font(Labs.font(10)).foregroundStyle(Labs.quiet) }
                    }
                    Text(project.brief.isEmpty ? "尚未填写项目简介" : project.brief)
                        .font(Labs.caption).foregroundStyle(Labs.muted).lineLimit(2)
                        .frame(height: 34, alignment: .topLeading)
                    HStack {
                        Text(updatedText)
                        Spacer(minLength: 4)
                        Text("\(project.nodeCount) 节点")
                    }.font(Labs.font(10)).foregroundStyle(Labs.quiet)
                }.padding(14)
            }
            .frame(width: Labs.cardWidth, alignment: .leading)
            .demoCard()
            .labsCardInteraction()
        }.buttonStyle(.plain)
    }

    private var updatedText: String {
        guard let date = project.updatedAt else { return "未保存" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - 项目详情

struct ProjectDetailPage: View {
    var projectID: String
    @EnvironmentObject private var store: WorkspaceStore
    @EnvironmentObject private var model: AppModel
    private var project: Project? { store.projects.first { $0.id == projectID } }

    var body: some View {
        PageContainer {
            LabsToolbar(title: project?.name ?? "项目", subtitle: "项目概览") {
                LabsButton(title: "返回", symbol: "chevron.left") { model.route = .projects }
                LabsButton(title: "文档", symbol: "doc.text") { model.route = .documents }
                LabsButton(title: "打开专业画布", symbol: "point.3.connected.trianglepath.dotted", kind: .primary) {
                    model.openCanvas(.project(projectID))
                }.disabled(project == nil)
            }
        } content: {
            if let project {
                ScrollView {
                    VStack(alignment: .leading, spacing: Labs.gridGap) {
                        HStack(alignment: .top, spacing: Labs.gridGap) {
                            LabsPreview(kind: project.style).frame(width: Labs.cardWidth, height: Labs.coverHeight).demoCard()
                            VStack(alignment: .leading, spacing: 12) {
                                Text(project.name).font(Labs.pageTitle).foregroundStyle(Labs.ink)
                                Text(project.brief.isEmpty ? "尚未填写需求。先整理项目资料，再进入画布。" : project.brief)
                                    .font(Labs.body).foregroundStyle(Labs.muted)
                                HStack(spacing: 8) {
                                    LabsBadge(text: "只读概览")
                                    if project.isSample { LabsBadge(text: "示例", tone: .warning) }
                                }
                            }.padding(.vertical, 10)
                            Spacer(minLength: 0)
                        }
                        LabsPanel {
                            LabsSectionHeader("项目资料", subtitle: "来自现有工作区")
                            VStack(spacing: 12) {
                                keyValue("风格方向", styleLabel)
                                keyValue("数据来源", store.sourceLabel)
                                keyValue("项目 ID", project.id)
                            }.padding(.top, 18)
                        }
                        HStack(alignment: .top, spacing: Labs.gridGap) {
                            LabsPanel {
                                LabsSectionHeader("节点图", subtitle: "历史工作区统计")
                                HStack(spacing: 32) {
                                    metric("节点", project.nodeCount)
                                    metric("连线", project.edgeCount)
                                    metric("区块", project.sectionCount)
                                    Spacer(minLength: 0)
                                }.padding(.top, 18)
                                LabsHint(text: "此处为历史工作区统计，不代表当前原生草稿。")
                                    .padding(.top, 16)
                            }
                            LabsPanel {
                                LabsSectionHeader("网站交付", subtitle: "\(project.websiteVersion > 0 ? "历史版本 v\(project.websiteVersion)" : "尚未生成")")
                                Text("1440 / 375 双宽检查通过后才允许导出。当前原生版本暂未接入。")
                                    .font(Labs.caption).foregroundStyle(Labs.muted).padding(.top, 18)
                                LabsButton(title: "打开网站画布", symbol: "arrow.up.right") { model.route = .website }.padding(.top, 16)
                            }
                        }
                        HStack(spacing: 8) {
                            LabsButton(title: "项目素材", symbol: "photo") { model.route = .assets }
                            LabsButton(title: "风格参考", symbol: "paintpalette") { model.route = .styles }
                            LabsButton(title: "任务记录", symbol: "clock") { model.route = .tasks }
                        }
                    }
                    .frame(maxWidth: Labs.contentMaxWidth, alignment: .leading)
                    .padding(Labs.pagePadding).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                LabsEmpty(symbol: "questionmark.folder", title: "项目不存在", detail: "它可能已被删除。", actionTitle: "返回项目列表") { model.route = .projects }
            }
        }
    }

    private var styleLabel: String {
        switch project?.style { case "dark": return "深色科技"; case "system": return "简洁系统"; default: return "编辑排版" }
    }
    private func keyValue(_ key: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(key).font(Labs.caption).foregroundStyle(Labs.muted).frame(width: 80, alignment: .leading)
            Text(value).font(Labs.body).foregroundStyle(Labs.ink).textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }
    private func metric(_ label: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(value)").font(Labs.font(24, .medium)).foregroundStyle(Labs.ink)
            Text(label).font(Labs.caption).foregroundStyle(Labs.muted)
        }
    }
}

// MARK: - 文档

struct DocumentsPage: View {
    @EnvironmentObject private var model: AppModel
    private let docs = [
        ("设计说明 · 品牌开放日", "品牌开放日", "设计说明", "12月1日"),
        ("需求简报 · GPU 集群落地页", "GPU 集群落地页", "需求简报", "11月30日"),
        ("周会纪要 · 第 49 周", "Labs 团队", "会议纪要", "11月28日")
    ]

    var body: some View {
        PageContainer {
            LabsToolbar(title: "文档", subtitle: "设计说明、需求与交付记录") {
                LabsButton(title: "新建文档", symbol: "plus", kind: .primary) { model.show("演示模式：文档编辑尚未接入") }
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    LabsHint(text: "以下为示例文档，不读取或写入项目文件。")
                    LabsPanel(padding: 0) {
                        ForEach(docs.indices, id: \.self) { index in
                            let doc = docs[index]
                            HStack(spacing: 14) {
                                Image(systemName: "doc.text").font(Labs.font(18)).foregroundStyle(Labs.muted)
                                    .frame(width: 38, height: 42).background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusS))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(doc.0).font(Labs.font(13, .medium)).foregroundStyle(Labs.ink)
                                    Text(doc.1).font(Labs.font(11)).foregroundStyle(Labs.quiet)
                                }
                                Spacer()
                                Text(doc.2).font(Labs.caption).foregroundStyle(Labs.muted)
                                Text(doc.3).font(Labs.font(11)).foregroundStyle(Labs.quiet).frame(width: 76, alignment: .trailing)
                            }.padding(16)
                            if index < docs.count - 1 { Divider().overlay(Labs.hairline).padding(.leading, 68) }
                        }
                    }
                }.frame(maxWidth: Labs.contentMaxWidth, alignment: .leading)
                    .padding(Labs.pagePadding).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - 素材

struct AssetsPage: View {
    @EnvironmentObject private var model: AppModel
    @State private var category = "全部"
    @State private var search = ""
    private let assets: [DemoGalleryItem] = [
        .init(id: "kv-1", title: "品牌主视觉", detail: "图像 · 设计示意", category: "图像", kind: "editorial", symbol: "photo"),
        .init(id: "kv-2", title: "产品发布封面", detail: "图像 · 设计示意", category: "图像", kind: "dark", symbol: "photo"),
        .init(id: "logo", title: "品牌字标排版", detail: "矢量 · 设计示意", category: "矢量", kind: "system", symbol: "square.on.circle"),
        .init(id: "banner", title: "活动横幅", detail: "图像 · 设计示意", category: "图像", kind: "editorial", symbol: "rectangle"),
        .init(id: "icons", title: "界面图标集", detail: "图标 · 设计示意", category: "图标", kind: "system", symbol: "square.grid.2x2"),
        .init(id: "type", title: "字体与层级", detail: "文档 · 设计示意", category: "文档", kind: "editorial", symbol: "textformat")
    ]
    private var filtered: [DemoGalleryItem] { filterGallery(assets, category: category, search: search) }

    var body: some View {
        PageContainer {
            LabsToolbar(title: "素材", subtitle: "上传、捕获与运行结果") {
                LabsTextField(placeholder: "搜索素材", text: $search).frame(width: Labs.searchWidth)
                LabsButton(title: "导入", symbol: "plus", kind: .primary) { model.show("演示模式：素材导入尚未接入") }
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    LabsFilterBar(items: ["全部", "图像", "矢量", "图标", "文档"], selection: $category)
                    LabsHint(text: "示例素材 · 封面为原生绘制示意，不是真实素材或生成结果。")
                    if filtered.isEmpty {
                        LabsEmpty(symbol: "photo", title: "没有匹配的素材", detail: "试试其他分类或关键词。")
                    } else {
                        LazyVGrid(columns: galleryColumns, alignment: .leading, spacing: Labs.gridGap) {
                            ForEach(Array(filtered.enumerated()), id: \.element.id) { index, item in
                                DemoGalleryCard(item: item).labsEntrance(index: index)
                            }
                        }
                    }
                }.frame(maxWidth: Labs.contentMaxWidth, alignment: .leading)
                    .padding(Labs.pagePadding).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - 风格

struct StylesPage: View {
    @EnvironmentObject private var model: AppModel
    @State private var selected = "editorial"
    private let styles = [
        (id: "editorial", name: "编辑排版", english: "Editorial", detail: "衬线标题、暖纸留白与清晰的阅读节奏"),
        (id: "dark", name: "深色科技", english: "Dark Tech", detail: "墨色背景、单一强调色与精确的信息层级"),
        (id: "system", name: "简洁系统", english: "System", detail: "灰阶分层、规整网格与最少的视觉装饰")
    ]

    var body: some View {
        PageContainer {
            LabsToolbar(title: "风格", subtitle: "从视觉语言开始设计") {
                LabsButton(title: "从素材提取", symbol: "wand.and.stars") { model.show("演示模式：风格提取尚未接入") }
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    LabsHint(text: "三种示例风格 · 预览为原生静态示意，应用操作不写入项目。")
                    LazyVGrid(columns: galleryColumns, alignment: .leading, spacing: Labs.gridGap) {
                        ForEach(Array(styles.enumerated()), id: \.element.id) { index, style in
                            Button { selected = style.id } label: {
                                VStack(alignment: .leading, spacing: 0) {
                                    LabsPreview(kind: style.id).frame(height: Labs.coverHeight).clipped()
                                    VStack(alignment: .leading, spacing: 10) {
                                        HStack {
                                            Text(style.name).font(Labs.font(14, .semibold)).foregroundStyle(Labs.ink)
                                            Spacer()
                                            Image(systemName: selected == style.id ? "checkmark.circle.fill" : "circle")
                                                .font(Labs.font(15)).foregroundStyle(selected == style.id ? Labs.ink : Labs.hairline)
                                        }
                                        Text(style.english).font(Labs.font(10, .medium)).foregroundStyle(Labs.quiet)
                                        Text(style.detail).font(Labs.caption).foregroundStyle(Labs.muted)
                                            .frame(height: 36, alignment: .topLeading)
                                        HStack(spacing: 5) {
                                            ForEach([Labs.ink, Labs.muted, Labs.wash, Labs.paper].indices, id: \.self) { colorIndex in
                                                Circle().fill([Labs.ink, Labs.muted, Labs.wash, Labs.paper][colorIndex])
                                                    .frame(width: 16, height: 16).overlay(Circle().strokeBorder(Labs.hairline, lineWidth: 1))
                                            }
                                            Spacer()
                                            Text("示例").font(Labs.font(10)).foregroundStyle(Labs.quiet)
                                        }
                                    }.padding(16)
                                }.frame(width: Labs.cardWidth, alignment: .leading).demoCard()
                                    .overlay(RoundedRectangle(cornerRadius: Labs.radiusL).strokeBorder(selected == style.id ? Labs.ink : Labs.hairline, lineWidth: 1))
                                    .labsCardInteraction()
                            }.buttonStyle(.plain).labsEntrance(index: index)
                        }
                    }
                    HStack(spacing: 12) {
                        Image(systemName: "paintpalette").font(Labs.font(16)).foregroundStyle(Labs.muted)
                        Text("已选择「\(styles.first { $0.id == selected }?.name ?? "编辑排版")」")
                            .font(Labs.body).foregroundStyle(Labs.ink)
                        Spacer()
                        LabsButton(title: "应用到项目", kind: .primary) { model.show("演示模式：已选择风格，尚未写入项目") }
                    }.padding(16).background(Labs.sidebar, in: RoundedRectangle(cornerRadius: Labs.radiusM))
                }.frame(maxWidth: Labs.contentMaxWidth, alignment: .leading)
                    .padding(Labs.pagePadding).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - 灵感（本地搜索与分类）

struct InspirationPage: View {
    @EnvironmentObject private var model: AppModel
    @State private var category = "全部"
    @State private var search = ""
    private let items: [DemoGalleryItem] = [
        .init(id: "stripe", title: "Stripe", detail: "Stripe · 金融服务与编辑排版", category: "网页", kind: "editorial", symbol: "globe"),
        .init(id: "vercel", title: "Vercel", detail: "Vercel · 开发者平台与极简布局", category: "产品", kind: "system", symbol: "square.stack"),
        .init(id: "linear", title: "Linear", detail: "Linear · 工具产品与深色界面", category: "产品", kind: "dark", symbol: "square.stack"),
        .init(id: "figma", title: "Figma", detail: "Figma · 品牌表达与创意协作", category: "品牌", kind: "editorial", symbol: "seal"),
        .init(id: "raycast", title: "Raycast", detail: "Raycast · 桌面效率与层级", category: "产品", kind: "dark", symbol: "square.stack"),
        .init(id: "notion", title: "Notion", detail: "Notion · 内容组织与纸感阅读", category: "网页", kind: "system", symbol: "globe")
    ]
    private var filtered: [DemoGalleryItem] { filterGallery(items, category: category, search: search) }

    var body: some View {
        PageContainer {
            LabsToolbar(title: "灵感", subtitle: "参考方向与视觉语言") {
                LabsTextField(placeholder: "搜索名称或关键词", text: $search).frame(width: Labs.searchWidth)
                LabsButton(title: "捕获网页", symbol: "globe") { model.show("演示模式：网页捕获尚未接入") }
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        LabsFilterBar(items: ["全部", "网页", "产品", "品牌"], selection: $category)
                        Spacer()
                        Text("\(filtered.count) 项参考").font(Labs.caption).foregroundStyle(Labs.quiet)
                    }
                    LabsHint(text: "示例参考目录 · 封面是排版示意，并非这些品牌的真实页面截图。")
                    if filtered.isEmpty {
                        LabsEmpty(symbol: "magnifyingglass", title: "没有找到相关灵感", detail: "换个关键词，或回到全部分类。", actionTitle: "清除筛选") {
                            category = "全部"; search = ""
                        }
                    } else {
                        LazyVGrid(columns: galleryColumns, alignment: .leading, spacing: Labs.gridGap) {
                            ForEach(Array(filtered.enumerated()), id: \.element.id) { index, item in
                                DemoGalleryCard(item: item).labsEntrance(index: index)
                            }
                        }
                    }
                }.frame(maxWidth: Labs.contentMaxWidth, alignment: .leading)
                    .padding(Labs.pagePadding).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - 工作日历

struct CalendarPage: View {
    @EnvironmentObject private var model: AppModel
    private let events = [
        (day: 1, title: "品牌开放日 · 主视觉评审", kind: "设计"),
        (day: 2, title: "GPU 落地页 · 内容确认", kind: "设计"),
        (day: 3, title: "周会", kind: "会议"),
        (day: 4, title: "活动 Banner 交付", kind: "设计"),
        (day: 5, title: "周会准备", kind: "会议")
    ]
    private let weekdays = ["一", "二", "三", "四", "五", "六", "日"]

    var body: some View {
        PageContainer {
            LabsToolbar(title: "工作日历", subtitle: "2026 年 12 月 · 示例周历") {
                LabsButton(title: "本周") { model.show("演示模式：日历切换尚未接入") }
                LabsButton(title: "登记工作", symbol: "plus", kind: .primary) { model.show("演示模式：排期编辑尚未接入") }
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    LabsHint(text: "示例排期，尚未读取本机日历或同步团队。")
                    LabsPanel(padding: 0) {
                        HStack(alignment: .top, spacing: 0) {
                            ForEach(weekdays.indices, id: \.self) { index in
                                VStack(alignment: .leading, spacing: 0) {
                                    HStack {
                                        Text("周" + weekdays[index]).foregroundStyle(Labs.muted)
                                        Spacer(minLength: 0)
                                        Text("\(index + 1)").foregroundStyle(Labs.quiet)
                                    }.font(Labs.font(11, .medium)).padding(12)
                                    Divider().overlay(Labs.hairline)
                                    VStack(alignment: .leading, spacing: 8) {
                                        ForEach(events.indices.filter { events[$0].day == index + 1 }, id: \.self) { eventIndex in
                                            let event = events[eventIndex]
                                            VStack(alignment: .leading, spacing: 6) {
                                                Text(event.kind).font(Labs.font(10, .medium)).foregroundStyle(Labs.quiet)
                                                Text(event.title).font(Labs.font(11, .medium)).foregroundStyle(Labs.ink).lineLimit(3)
                                            }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                                                .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusS))
                                        }
                                        Spacer(minLength: 0)
                                    }.padding(8).frame(height: 230, alignment: .top)
                                }.frame(maxWidth: .infinity)
                                if index < weekdays.count - 1 { Rectangle().fill(Labs.hairline).frame(width: 1) }
                            }
                        }.fixedSize(horizontal: false, vertical: true)
                    }
                }.frame(maxWidth: Labs.contentMaxWidth, alignment: .leading)
                    .padding(Labs.pagePadding).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - 任务记录

struct TasksPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: WorkspaceStore
    @StateObject private var jobs: CanvasJobs
    private let projectsOverride: [Project]?

    init(projectsOverride: [Project]? = nil, jobs: CanvasJobs? = nil) {
        self.projectsOverride = projectsOverride
        _jobs = StateObject(wrappedValue: jobs ?? CanvasJobs.appDefault())
    }

    private let tasks: [(title: String, project: String, status: String, tone: LabsBadge.Tone, updated: String)] = [
        ("主视觉 v2 评审", "品牌开放日", "等待选择", .warning, "12月1日 23:41"),
        ("内容填充与双宽渲染", "GPU 集群落地页", "进行中", .accent, "12月1日 22:10"),
        ("活动 Banner 导出", "品牌开放日", "已完成", .success, "11月30日 17:22"),
        ("Alpha 工作流试跑", "Labs 团队", "失败", .danger, "11月30日 09:05")
    ]

    var body: some View {
        PageContainer {
            LabsToolbar(title: "任务记录", subtitle: "运行状态与结果") { EmptyView() }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: Labs.gridGap) {
                    AppsTaskRecords(jobs: jobs, projects: projectsOverride ?? store.projects) { record in
                        Self.openRecord(record, navigation: model, apps: { .appDefault() })
                    }
                    Divider().padding(.vertical, Labs.radiusS)
                    HStack {
                        LabsSectionHeader("示例任务", subtitle: "以下示例不代表真实 Alpha 运行记录")
                        LabsBadge(text: "示例", tone: .warning)
                    }
                    LabsPanel(padding: 0) {
                        ForEach(tasks.indices, id: \.self) { index in
                            let task = tasks[index]
                            HStack(spacing: 14) {
                                Image(systemName: task.status == "已完成" ? "checkmark.circle" : task.status == "失败" ? "exclamationmark.circle" : "clock")
                                    .font(Labs.font(17)).foregroundStyle(Labs.muted).frame(width: 28)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(task.title).font(Labs.font(13, .medium)).foregroundStyle(Labs.ink)
                                    Text(task.project).font(Labs.font(11)).foregroundStyle(Labs.quiet)
                                }
                                Spacer()
                                LabsBadge(text: task.status, tone: task.tone)
                                Text(task.updated).font(Labs.font(11)).foregroundStyle(Labs.quiet).frame(width: 112, alignment: .trailing)
                            }.padding(16)
                            if index < tasks.count - 1 { Divider().overlay(Labs.hairline).padding(.leading, 58) }
                        }
                    }
                }.frame(maxWidth: Labs.contentMaxWidth, alignment: .leading)
                    .padding(Labs.pagePadding).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @MainActor static func openRecord(_ record: CanvasJob, navigation: AppModel, apps: () -> AppsLibraryModel) {
        if record.app != nil {
            apps().open(record)
            navigation.route = .apps
        } else {
            navigation.openCanvas(.record(record.id))
        }
    }
}

// MARK: - 账号

struct AccountPage: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        PageContainer {
            LabsToolbar(title: "我的账号", subtitle: "Alpha 身份与团队") {
                LabsButton(title: "设置", symbol: "gearshape") { model.show("用 ⌘, 打开设置窗口") }
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    AlphaAccountSection()
                }.frame(maxWidth: 760, alignment: .leading)
                    .padding(Labs.pagePadding).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - 新建项目

struct NewProjectSheet: View {
    @EnvironmentObject private var store: WorkspaceStore
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var platform = "网页"
    @State private var styleID = "editorial"
    @State private var requirement = ""
    @State private var template = "空白"
    private let platforms = ["网页", "PPT", "APP", "小程序"]
    private let templates = ["空白", "活动页", "落地页"]
    private let styles = [(id: "editorial", name: "编辑排版"), (id: "dark", name: "深色科技"), (id: "system", name: "简洁系统")]

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("新建项目").font(Labs.title).foregroundStyle(Labs.ink)
                    Text("给想法一个名字，再选择起手方向。 ").font(Labs.caption).foregroundStyle(Labs.muted)
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(Labs.font(12, .medium)).foregroundStyle(Labs.muted)
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }.buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("关闭新建项目")
            }.padding(.horizontal, 24).padding(.vertical, 20)
            Divider().overlay(Labs.hairline)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .top, spacing: 20) {
                        field("项目名称") {
                            LabsTextField(placeholder: "例如：品牌开放日", text: $name, symbol: "pencil")
                        }.frame(maxWidth: .infinity)
                        field("平台") {
                            LabsSegmented(items: platforms, label: { $0 }, selection: $platform)
                        }
                    }
                    field("风格方向") {
                        HStack(spacing: 12) {
                            ForEach(styles, id: \.id) { style in
                                Button { styleID = style.id } label: {
                                    HStack(spacing: 10) {
                                        LabsPreview(kind: style.id).frame(width: 58, height: 52).clipped()
                                            .clipShape(RoundedRectangle(cornerRadius: Labs.radiusXS))
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(style.name).font(Labs.font(12, .medium)).foregroundStyle(Labs.ink)
                                            Text("静态示意").font(Labs.font(10)).foregroundStyle(Labs.quiet)
                                        }
                                        Spacer(minLength: 0)
                                        if styleID == style.id { Image(systemName: "checkmark").font(Labs.font(11, .semibold)).foregroundStyle(Labs.ink) }
                                    }.padding(9).frame(maxWidth: .infinity, alignment: .leading)
                                        .background(styleID == style.id ? Labs.wash : Labs.paper, in: RoundedRectangle(cornerRadius: Labs.radiusM))
                                        .overlay(RoundedRectangle(cornerRadius: Labs.radiusM).strokeBorder(styleID == style.id ? Labs.ink : Labs.hairline, lineWidth: 1))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    field("需求简述") {
                        ZStack(alignment: .topLeading) {
                            if requirement.isEmpty {
                                Text("目标是什么？面向谁？有哪些必须呈现的信息？")
                                    .font(Labs.caption).foregroundStyle(Labs.quiet).padding(12)
                            }
                            TextEditor(text: $requirement).font(Labs.body).foregroundStyle(Labs.ink)
                                .scrollContentBackground(.hidden).padding(8).frame(height: 116)
                        }.background(Labs.paper, in: RoundedRectangle(cornerRadius: Labs.radiusS))
                            .overlay(RoundedRectangle(cornerRadius: Labs.radiusS).strokeBorder(Labs.hairline, lineWidth: 1))
                    }
                    field("起手模板") {
                        HStack(spacing: 8) {
                            ForEach(templates, id: \.self) { item in
                                LabsChip(text: item, selected: template == item) { template = item }
                            }
                            Spacer()
                            Text("仅记录演示选择").font(Labs.font(10)).foregroundStyle(Labs.quiet)
                        }
                    }
                    LabsHint(text: "演示模式：项目仅保存在本次内存中。不会调用 Agent，不会生成内容或写入磁盘。", symbol: "info.circle")
                }.padding(24)
            }
            Divider().overlay(Labs.hairline)
            HStack(spacing: 10) {
                Text("\(platform) · \(styles.first { $0.id == styleID }?.name ?? "编辑排版")")
                    .font(Labs.caption).foregroundStyle(Labs.quiet)
                Spacer()
                LabsButton(title: "取消") { dismiss() }
                LabsButton(title: "创建演示项目", kind: .primary) { createDemoProject() }
            }.padding(.horizontal, 24).padding(.vertical, 16).background(Labs.sidebar)
        }.frame(width: 760, height: 630).background(Labs.paper)
    }

    private func createDemoProject() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let project = Project(id: UUID().uuidString, name: trimmed.isEmpty ? "未命名项目" : trimmed,
                              brief: requirement, style: styleID, updatedAt: Date(), sectionCount: 0,
                              websiteVersion: 0, nodeCount: 0, edgeCount: 0, isSample: true)
        store.insert(project)
        dismiss()
        model.route = .project(project.id)
        model.show("已创建演示项目 · 仅本次有效，未调用 Agent")
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(label).font(Labs.font(12, .medium)).foregroundStyle(Labs.muted)
            content()
        }
    }
}

// MARK: - 页面私有图库构件

private var galleryColumns: [GridItem] {
    [GridItem(.adaptive(minimum: Labs.cardWidth, maximum: Labs.cardWidth), spacing: Labs.gridGap, alignment: .topLeading)]
}

private struct DemoGalleryItem: Identifiable {
    var id: String
    var title: String
    var detail: String
    var category: String
    var kind: String
    var symbol: String
}

private func filterGallery(_ items: [DemoGalleryItem], category: String, search: String) -> [DemoGalleryItem] {
    let key = search.trimmingCharacters(in: .whitespacesAndNewlines)
    return items.filter { item in
        (category == "全部" || item.category == category) &&
        (key.isEmpty || item.title.localizedCaseInsensitiveContains(key) || item.detail.localizedCaseInsensitiveContains(key) || item.category.localizedCaseInsensitiveContains(key))
    }
}

private struct DemoGalleryCard: View {
    var item: DemoGalleryItem

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LabsPreview(kind: item.kind).frame(height: Labs.coverHeight).clipped()
                .overlay(alignment: .topTrailing) {
                    Text(item.category).font(Labs.font(10, .medium)).foregroundStyle(Labs.muted)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Labs.paper.opacity(0.94), in: RoundedRectangle(cornerRadius: Labs.radiusXS)).padding(10)
                }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: item.symbol).font(Labs.font(11)).foregroundStyle(Labs.muted)
                    Text(item.title).font(Labs.font(13, .semibold)).foregroundStyle(Labs.ink).lineLimit(1)
                    Spacer(minLength: 0)
                }
                Text(item.detail).font(Labs.font(11)).foregroundStyle(Labs.muted).lineLimit(1)
                Text("原生静态示意 · 示例").font(Labs.font(10)).foregroundStyle(Labs.quiet)
            }.padding(14)
        }.frame(width: Labs.cardWidth, alignment: .leading).demoCard().labsCardInteraction()
    }
}

private extension View {
    func demoCard() -> some View {
        self.background(Labs.paper)
            .clipShape(RoundedRectangle(cornerRadius: Labs.radiusL))
            .overlay(RoundedRectangle(cornerRadius: Labs.radiusL).strokeBorder(Labs.hairline, lineWidth: 1))
    }
}
