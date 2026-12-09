import SwiftUI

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
