import LabsProjectStore
import SwiftUI

enum ProjectDetailSection: String, CaseIterable, Sendable {
    case overview = "概览"
    case workflows = "工作流"
    case outputs = "产出"
    case assets = "素材"
}

enum ProjectDates {
    static func short(_ date: Date?) -> String { formatted(date, as: "M月d日 HH:mm") }
    static func full(_ date: Date?) -> String { formatted(date, as: "yyyy年M月d日 HH:mm") }

    private static func formatted(_ date: Date?, as format: String) -> String {
        guard let date else { return "未记录" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}

struct ProjectDetailPage: View {
    let projectID: String
    @EnvironmentObject private var store: WorkspaceStore
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: ProjectLibrary
    @Environment(\.legacyMigrationSource) private var legacySource
    @StateObject private var actions = ProjectActions()
    @State private var section: ProjectDetailSection
    @State private var loaded: (LoadKey, Result<ProjectDetailData.Content?, Error>)?
    @State private var canvasStats: ProjectCanvasStats?

    private struct LoadKey: Equatable {
        let project: Project
        let section: ProjectDetailSection
        let assetRevision: Int
    }

    init(projectID: String, initialSection: ProjectDetailSection = .overview) {
        self.projectID = projectID
        _section = State(initialValue: initialSection)
    }

    private var project: Project? { store.projects.first { $0.id == projectID } }

    var body: some View {
        PageContainer {
            LabsToolbar(title: project?.name ?? "项目", subtitle: "项目详情") {
                LabsButton(title: "返回", symbol: "chevron.left") { model.route = .projects }
                LabsButton(title: "文档", symbol: "doc.text") { model.route = .documents }
                if let project, let url = project.folder, project.status != .missing {
                    LabsButton(title: "访达", symbol: "folder") { ProjectActions.reveal(url) }.help("在访达中显示")
                }
                LabsButton(title: "画布", symbol: "point.3.connected.trianglepath.dotted", kind: .primary) {
                    model.openCanvas(.project(projectID))
                }.disabled(project == nil)
            }
        } content: {
            if let project {
                let key = LoadKey(project: project, section: section, assetRevision: section == .assets ? library.assetRevision : 0)
                VStack(alignment: .leading, spacing: 0) {
                    LabsSegmented(items: ProjectDetailSection.allCases, label: { $0.rawValue }, selection: $section)
                        .padding(.horizontal, Labs.pagePadding).padding(.vertical, Labs.radiusM)
                    ScrollView {
                        sectionContent(project, section: key.section, result: loaded?.0 == key ? loaded?.1 : nil,
                                       actions: actions, assetRevision: key.assetRevision, legacySource: legacySource)
                            .frame(maxWidth: Labs.contentMaxWidth, alignment: .leading)
                            .padding(.horizontal, Labs.pagePadding).padding(.vertical, Labs.gridGap)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.id(section)
                }
                .task(id: key) { await load(key) }
            } else {
                LabsEmpty(symbol: "questionmark.folder", title: "项目不存在", detail: "它可能已从列表移除。", actionTitle: "返回") { model.route = .projects }
            }
        }.modifier(ProjectActionDialogs(actions: actions))
    }

    private func load(_ key: LoadKey) async {
        guard key.section != .overview, key.project.folder != nil, key.project.status != .missing else { return }
        let result: Result<ProjectDetailData.Content?, Error>
        do {
            let folder = try library.folder(key.project.id)
            result = await Task.detached(priority: .utility) { Result { try ProjectDetailData.load(key.section, folder: folder) } }.value
        } catch { result = .failure(error) }
        if !Task.isCancelled { loaded = (key, result) }
    }

    @ViewBuilder func sectionContent(_ project: Project, section: ProjectDetailSection, result: Result<ProjectDetailData.Content?, Error>?,
                                     actions: ProjectActions, assetRevision: Int = 0, legacySource: LegacyMigrationSource? = nil) -> some View {
        if section == .overview {
            overview(project, actions: actions, legacySource: legacySource)
        } else if project.status == .unbound || project.status == .missing {
            LabsPanel {
                LabsSectionHeader(section.rawValue, subtitle: project.status.rawValue)
                statusActions(project, actions: actions)
            }
        } else if let result {
            switch result {
            case .success(.workflows(let entries)):
                workflows(entries, projectID: project.id)
            case .success(.outputs(let outputs)):
                if let root = project.folder { outputGroups(outputs, root: root) }
            case .success(.assets(let assets)):
                assetSection(assets, project: project, assetRevision: assetRevision)
            case .success(nil): EmptyView()
            case .failure(let error): LabsHint(text: error.localizedDescription)
            }
        } else { LabsHint(text: "正在读取\(section.rawValue)…") }
    }

    @ViewBuilder private func statusActions(_ project: Project, actions: ProjectActions) -> some View {
        if let text = project.status.explanation {
            LabsHint(text: text).padding(.top, Labs.radiusM)
            if project.status == .missing || project.folderStatus == .unbound {
                ProjectFolderActions(project: project, actions: actions).padding(.top, Labs.radiusM)
            }
        }
    }

    private func overview(_ project: Project, actions: ProjectActions, legacySource: LegacyMigrationSource?) -> some View {
        VStack(alignment: .leading, spacing: Labs.gridGap) {
            HStack(alignment: .top, spacing: Labs.gridGap) {
                LabsPreview(kind: project.style).frame(width: Labs.cardWidth, height: Labs.coverHeight)
                    .overlay(alignment: .bottomTrailing) { LabsBadge(text: "设计示意").padding(Labs.radiusM) }
                    .projectCardSurface()
                VStack(alignment: .leading, spacing: 12) {
                    Text(project.name).font(Labs.pageTitle).foregroundStyle(Labs.ink)
                    Text(project.brief.isEmpty ? "尚未填写需求。先整理项目资料，再进入画布。" : project.brief)
                        .font(Labs.body).foregroundStyle(Labs.muted)
                    HStack(spacing: Labs.radiusM) {
                        LabsBadge(text: project.status.rawValue, tone: project.status == .available ? .success : .warning)
                        if project.isSample { LabsBadge(text: "示例", tone: .warning) }
                    }
                }.padding(.vertical, 10)
                Spacer(minLength: 0)
            }
            LabsPanel {
                LabsSectionHeader("项目资料")
                VStack(spacing: 12) {
                    keyValue("风格方向", styleLabel(project.style))
                    keyValue("数据来源", project.status == .unbound ? (project.isSample ? "示例数据" : "旧工作区") : "项目文件夹")
                    keyValue("项目 ID", project.id)
                    keyValue("项目文件夹", project.folder?.path ?? "未记录路径")
                    keyValue("状态", project.status.rawValue)
                    keyValue("创建时间", ProjectDates.full(project.createdAt))
                    keyValue("更新时间", ProjectDates.full(project.updatedAt))
                }.padding(.top, Labs.radiusL)
                statusActions(project, actions: actions)
                if let legacySource, project.folder != nil, project.status == .available || project.status == .readOnly {
                    LegacyProjectMigrationRow(project: project, source: legacySource)
                        .id(project.id)
                }
            }
            HStack(alignment: .top, spacing: Labs.gridGap) {
                LabsPanel {
                    LabsSectionHeader("画布统计", subtitle: "本项目全部工作流")
                    HStack(spacing: 32) {
                        metric("工作流", canvasStats?.workflows ?? 0)
                        metric("节点", canvasStats?.nodes ?? 0)
                        metric("连线", canvasStats?.edges ?? 0)
                        metric("运行次数", canvasStats?.runs ?? 0)
                        Spacer(minLength: 0)
                    }.padding(.top, 18)
                    Text(canvasStats?.lastRun.map { "最近运行 \(ProjectDates.full($0))" } ?? "尚无运行记录")
                        .font(Labs.caption).foregroundStyle(Labs.muted).padding(.top, 16)
                }
                .task(id: project) { await loadCanvasStats(project) }
                LabsPanel {
                    LabsSectionHeader("网站交付", subtitle: project.websiteVersion > 0 ? "历史版本 v\(project.websiteVersion)" : "尚未生成")
                    Text("1440 / 375 双宽检查通过后才允许导出。当前原生版本暂未接入。")
                        .font(Labs.caption).foregroundStyle(Labs.muted).padding(.top, 18)
                    LabsButton(title: "打开", symbol: "arrow.up.right") { model.route = .website }.help("打开网站画布").padding(.top, 16)
                }
            }
            HStack(spacing: Labs.radiusM) {
                LabsButton(title: "素材", symbol: "photo") { section = .assets }
                LabsButton(title: "风格", symbol: "paintpalette") { model.route = .styles }
                LabsButton(title: "记录", symbol: "clock") { model.route = .tasks }
            }
        }
    }

    private func workflows(_ entries: [WorkflowEntry], projectID: String) -> some View {
        LabsPanel {
            LabsSectionHeader("项目工作流", subtitle: "\(entries.count) 张画布") {
                LabsButton(title: "新建", symbol: "plus") { model.openCanvas(.newWorkflow(projectID)) }.help("新建工作流")
            }
            if entries.isEmpty {
                LabsHint(text: "还没有工作流。新建后，画布保存在项目的「工作流」文件夹中。").padding(.top, Labs.radiusL)
            } else {
                ForEach(entries, id: \.name) { entry in
                    Divider().overlay(Labs.hairline).padding(.vertical, Labs.radiusM)
                    HStack(spacing: Labs.gridGap) {
                        Text(entry.name).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                        Spacer()
                        Text("修改于 \(ProjectDates.full(entry.modifiedAt))").font(Labs.caption).foregroundStyle(Labs.muted)
                        LabsButton(title: "打开", symbol: "arrow.up.right") {
                            model.openCanvas(.workflow(project: projectID, name: entry.name))
                        }.accessibilityLabel("打开工作流 \(entry.name)")
                    }
                }
            }
        }
    }

    private func outputGroups(_ outputs: [ProjectDetailData.Output], root: URL) -> some View {
        VStack(alignment: .leading, spacing: Labs.gridGap) {
            LabsSectionHeader("运行产出", subtitle: "按运行目录浏览，仅供查看")
            if outputs.isEmpty {
                LabsHint(text: "运行专业画布后，结果会按次保存在这里（即将接入）")
            } else {
                ForEach(outputs) { output in
                    ProjectOutputGroup(output: output, root: root, expanded: output.id == outputs.first?.id)
                }
            }
        }
    }

    private func assetSection(_ assets: ProjectDetailData.Assets, project: Project, assetRevision: Int) -> some View {
        VStack(alignment: .leading, spacing: Labs.gridGap) {
            HStack {
                LabsSectionHeader("项目素材", subtitle: "\(assets.records.count) 项素材 · 只读预览")
                Spacer()
                if project.status == .available {
                    LabsButton(title: "管理", symbol: "photo.on.rectangle") {
                        model.assetScope = .project(project.id)
                        model.route = .assets
                    }
                }
            }
            if assets.records.isEmpty {
                LabsHint(text: "暂无项目素材。")
            } else { ProjectAssetGrid(assets: assets).id(assetRevision) }
        }
    }

    private func styleLabel(_ style: String) -> String {
        switch style { case "dark": "深色科技"; case "system": "简洁系统"; case "editorial": "编辑排版"; default: style }
    }

    private func keyValue(_ key: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(key).font(Labs.caption).foregroundStyle(Labs.muted).frame(width: 80, alignment: .leading)
            Text(value).font(Labs.body).foregroundStyle(Labs.ink).textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }

    private func loadCanvasStats(_ project: Project) async {
        let id = project.id
        let folder = project.folder == nil ? nil : try? library.folder(id)
        let root = CanvasDataDirectory.live
        var stats = await Task.detached(priority: .utility) {
            ProjectCanvasStats.load(project: id, folder: folder, dataRoot: root)
        }.value
        stats.addRuns(project: id, jobs: .appDefault())
        canvasStats = stats
    }

    private func metric(_ label: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: Labs.radiusXS) {
            Text("\(value)").font(Labs.pageTitle).foregroundStyle(Labs.ink)
            Text(label).font(Labs.caption).foregroundStyle(Labs.muted)
        }
    }
}
