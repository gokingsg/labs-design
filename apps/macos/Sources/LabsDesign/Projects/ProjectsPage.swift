import LabsProjectStore
import SwiftUI

// MARK: - 我的项目

struct ProjectsPage: View {
    @EnvironmentObject private var store: WorkspaceStore
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: ProjectLibrary
    @Environment(\.legacyMigrationSource) private var legacySource
    @StateObject private var actions = ProjectActions()
    @StateObject private var migration = LegacyMigrationModel()
    var chooseMigrationParent: ((URL?) -> URL?)? = nil

    private var unbound: [Project] {
        store.isSample ? [] : store.projects.filter { $0.folderStatus == .unbound }
    }

    private var filtered: [Project] {
        let key = model.search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return store.projects }
        return store.projects.filter { $0.name.localizedCaseInsensitiveContains(key) || $0.brief.localizedCaseInsensitiveContains(key) }
    }

    var body: some View {
        PageContainer {
            LabsToolbar(title: "我的项目", subtitle: "\(store.projects.count) 个项目 · \(store.sourceLabel)") {
                LabsTextField(placeholder: "搜索项目", text: $model.search).frame(width: Labs.searchWidth)
                if unbound.count > 1, let source = legacySource {
                    LabsButton(title: "迁入", symbol: "folder.badge.plus") {
                        let projects = unbound
                        let suggested = library.locations?.defaultParent
                        let parent = if let chooseMigrationParent { chooseMigrationParent(suggested) }
                        else { ProjectDirectoryPanel.choose(title: "选择全部项目的上级目录", parent: suggested, canCreate: true) }
                        guard let parent else { return }
                        Task { await migration.migrateAll(projects, under: parent, library: library, source: source) }
                    }.disabled(migration.busy || !library.isAvailable)
                }
                LabsButton(title: "打开", symbol: "folder") { actions.chooseProject(library: library, model: model) }.help("打开已有的项目文件夹")
                    .disabled(!library.isAvailable)
                LabsButton(title: "新建", symbol: "plus", kind: .primary) { model.showNewProject = true }.help("新建项目")
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if let notice = migration.notice {
                        LegacyMigrationBanner(notice: notice, dismiss: migration.clear)
                    }
                    if let problem = library.problem { LabsHint(text: problem) }
                    if store.isSample {
                        LabsHint(text: "当前为示例项目，仅用于界面演示。", symbol: "info.circle")
                    }
                    if filtered.isEmpty {
                        LabsEmpty(symbol: "folder", title: "没有匹配的项目", detail: "换个关键词，或新建一个项目。", actionTitle: "新建") { model.showNewProject = true }
                    } else {
                        LazyVGrid(columns: projectColumns, alignment: .leading, spacing: Labs.gridGap) {
                            ForEach(Array(filtered.enumerated()), id: \.element.id) { index, project in
                                ProjectCard(project: project, actions: actions) { model.route = .project(project.id) }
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
        }.modifier(ProjectActionDialogs(actions: actions))
    }

    private var templatesSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            LabsSectionHeader("从一个想法开始", subtitle: "三种起手方向 · 静态示意，非生成结果")
            LazyVGrid(columns: projectColumns, alignment: .leading, spacing: Labs.gridGap) {
                ForEach(Array(templates.enumerated()), id: \.element.name) { index, template in
                    Button { model.showNewProject = true } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            LabsPreview(kind: template.kind).frame(height: 104).clipped()
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(template.name).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                                    Spacer()
                                    Image(systemName: "arrow.up.right").font(Labs.micro).foregroundStyle(Labs.quiet)
                                }
                                Text(template.detail).font(Labs.caption).foregroundStyle(Labs.muted)
                            }.padding(14)
                        }
                        .frame(width: Labs.cardWidth, alignment: .leading)
                        .projectCardSurface()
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
    let project: Project
    let actions: ProjectActions
    let action: () -> Void
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: action) { summary }.buttonStyle(.plain)
            VStack(alignment: .leading, spacing: Labs.radiusS) {
                if project.status == .readOnly, let explanation = project.status.explanation {
                    Text(explanation).font(Labs.caption).foregroundStyle(Labs.muted)
                }
                ProjectFolderActions(project: project, actions: actions)
            }.padding(.horizontal, 14).padding(.bottom, Labs.radiusM)
        }
        .frame(width: Labs.cardWidth, alignment: .leading)
        .projectCardSurface()
        .labsCardInteraction()
        .contextMenu {
            if project.status == .available, let folder = project.folder {
                Button("访达") { ProjectActions.reveal(folder) }
            }
            Button("画布") { model.openCanvas(.project(project.id)) }
            if project.status != .unbound {
                Button("移除", role: .destructive) { actions.pendingRemoval = project }
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 0) {
            LabsPreview(kind: project.style)
                .frame(height: Labs.coverHeight)
                .clipped()
                .overlay(alignment: .bottomTrailing) {
                    LabsBadge(text: "设计示意").padding(10)
                }
            VStack(alignment: .leading, spacing: Labs.radiusM) {
                HStack {
                    Text(project.name).font(Labs.bodyMedium).foregroundStyle(Labs.ink).lineLimit(1)
                    Spacer(minLength: 0)
                    if project.isSample { LabsBadge(text: "示例", tone: .warning) }
                }
                Text(project.brief.isEmpty ? "尚未填写项目简介" : project.brief)
                    .font(Labs.caption).foregroundStyle(Labs.muted).lineLimit(2)
                    .frame(height: 34, alignment: .topLeading)
                HStack {
                    if project.folderStatus != nil {
                        LabsBadge(text: project.status.rawValue, tone: project.status == .available ? .neutral : .warning)
                    }
                    Spacer(minLength: 0)
                    Text(ProjectDates.short(project.updatedAt)).font(Labs.micro).foregroundStyle(Labs.muted)
                }
            }.padding(14)
        }
        .contentShape(Rectangle())
    }
}

private var projectColumns: [GridItem] {
    [GridItem(.adaptive(minimum: Labs.cardWidth, maximum: Labs.cardWidth), spacing: Labs.gridGap, alignment: .topLeading)]
}

extension View {
    func projectCardSurface() -> some View {
        background(Labs.paper)
            .clipShape(RoundedRectangle(cornerRadius: Labs.radiusL))
            .overlay(RoundedRectangle(cornerRadius: Labs.radiusL).strokeBorder(Labs.hairline, lineWidth: 1))
    }
}
