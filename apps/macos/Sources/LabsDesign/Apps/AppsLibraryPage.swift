import AppKit
import LabsGraphCore
import LabsGraphRunner
import SwiftUI
import UniformTypeIdentifiers

struct AppsLibraryPage: View {
    @EnvironmentObject private var workspace: WorkspaceStore
    @StateObject private var library: AppsLibraryModel
    @State private var labsProject: String?
    private let projectsOverride: [Project]?

    init(projectID: String? = nil, library: AppsLibraryModel? = nil, projects: [Project]? = nil) {
        _library = StateObject(wrappedValue: library ?? AppsLibraryModel.appDefault())
        _labsProject = State(initialValue: projectID)
        projectsOverride = projects
    }

    var body: some View {
        PageScaffold {
            LabsToolbar(title: "应用库", subtitle: "选择已发布的版本，填写表单并运行") {
                if !library.workflows.isEmpty { LabsBadge(text: "\(released.count) 个应用", tone: .neutral) }
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: Labs.gridGap) {
                    HStack {
                        Picker("归属项目", selection: $labsProject) {
                            Text("未归属项目").tag(nil as String?)
                            ForEach(projectsOverride ?? workspace.projects) { project in
                                Text(project.name + (project.isSample ? "（示例）" : "")).tag(Optional(project.id))
                            }
                        }.fixedSize()
                        Spacer()
                        Text("Alpha 项目 · \(AlphaAccessRoles.projectName(for: library.projectID))")
                            .font(Labs.caption).foregroundStyle(Labs.muted)
                    }.font(Labs.caption)
                    if let issue = library.issue { AppsError(text: issue) }
                    if released.isEmpty {
                        LabsEmpty(symbol: "square.grid.2x2", title: library.loading ? "正在读取应用" : "没有已发布的应用",
                                  detail: "在专业画布使用「封装为应用」发布工作流。")
                    } else {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .top, spacing: Labs.gridGap) {
                                list.frame(width: Labs.cardWidth)
                                detail.frame(minWidth: Labs.cardWidth)
                            }
                            VStack(alignment: .leading, spacing: Labs.gridGap) { list; detail }
                        }
                    }
                }.frame(maxWidth: Labs.contentMaxWidth, alignment: .leading)
                    .padding(Labs.pagePadding).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.task { await library.refresh() }
    }

    private var released: [PublishedWorkflow] { library.workflows.filter { !$0.versions.isEmpty } }

    private var list: some View {
        VStack(alignment: .leading, spacing: Labs.radiusS) {
            LabsSectionHeader("已发布应用", subtitle: "选择应用查看版本与表单")
            LabsPanel(padding: Labs.radiusXS) {
                VStack(alignment: .leading, spacing: Labs.radiusXS) {
                    ForEach(released) { workflow in
                        Button { library.select(workflow) } label: {
                            HStack(alignment: .top, spacing: Labs.radiusM) {
                                Image(systemName: "square.grid.2x2").font(Labs.caption).foregroundStyle(Labs.muted)
                                VStack(alignment: .leading, spacing: Labs.radiusXS) {
                                    Text(workflow.name).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                                    if let latest = workflow.versions.last {
                                        Text("v\(latest.version) · \(AppsDates.display(latest.publishedAt))")
                                            .font(Labs.micro).foregroundStyle(Labs.muted)
                                    }
                                }
                                Spacer(minLength: Labs.radiusS)
                                if workflow.id == library.workflowID { Image(systemName: "checkmark").font(Labs.caption).foregroundStyle(Labs.link) }
                            }.padding(Labs.radiusL).frame(maxWidth: .infinity, alignment: .leading)
                                .background(workflow.id == library.workflowID ? Labs.subtle : Labs.clear,
                                            in: RoundedRectangle(cornerRadius: Labs.radiusM))
                                .contentShape(Rectangle())
                        }.buttonStyle(LabsPlainPressStyle())
                            .accessibilityAddTraits(workflow.id == library.workflowID ? .isSelected : [])
                    }
                }
            }
        }
    }

    @ViewBuilder private var detail: some View {
        if let workflow = library.selected, let release = library.version {
            VStack(alignment: .leading, spacing: Labs.gridGap) {
                LabsSectionHeader(workflow.name, subtitle: workflow.description.flatMap { $0.isEmpty ? nil : $0 } ?? "填写当前版本的运行表单") {
                    Picker("版本", selection: Binding(get: { release.version }, set: { library.select(workflow, version: $0) })) {
                        ForEach(workflow.versions.reversed()) { version in
                            Text("v\(version.version) · \(AppsDates.display(version.publishedAt))").tag(version.version)
                        }
                    }.fixedSize().font(Labs.caption)
                }
                LabsPanel {
                    VStack(alignment: .leading, spacing: Labs.radiusL) {
                        Text("运行表单").font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                        if release.definition.fields.isEmpty { LabsHint(text: "此版本无需额外输入。") }
                        ForEach(release.definition.fields, id: \.key) { field in
                            AppsInputField(field: field, value: Binding(get: { library.inputs[field.key] }, set: { library.inputs[field.key] = $0 }),
                                           history: library.history, report: { library.issue = $0 })
                        }
                        LabsButton(title: library.submitting ? "正在提交…" : "运行", symbol: "play", kind: .primary) {
                            Task { await library.run(labsProject: labsProject) }
                        }.disabled(library.submitting)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                        .id("\(workflow.id):\(release.version)")
                }
                if let job = library.job { AppsRunResult(job: job, definition: release.definition, history: library.history) }
                recent(for: workflow.id)
            }.frame(maxWidth: .infinity, alignment: .leading)
        } else {
            LabsEmpty(symbol: "square.grid.2x2", title: "请选择一个应用", detail: "可以选择旧版本并查看以往运行。")
        }
    }

    @ViewBuilder private func recent(for id: String) -> some View {
        let recent = library.jobs.filter { $0.workflowId == id && ($0.projectId ?? "4076") == library.projectID }
        if !recent.isEmpty {
            LabsPanel {
                VStack(alignment: .leading, spacing: Labs.radiusS) {
                    Text("运行记录").font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                    ForEach(recent.prefix(20)) { job in
                        LabsButton(title: "v\(job.version) · \(AppsDates.display(job.createdAt)) · \(job.status.label)",
                                   symbol: job.id == library.jobID ? "checkmark" : "clock", kind: .quiet) { library.open(job) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct AppsInputField: View {
    let field: CompiledGraph.Field
    @Binding var value: JSONValue?
    let history: URL
    let report: (String) -> Void
    @State private var filename: String?
    @State private var reading = false

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.radiusS) {
            Text(field.label + (field.required ? "（必填）" : "（选填）")).font(Labs.caption).foregroundStyle(Labs.ink)
            if field.type == .image {
                if let filename { Text(filename).font(Labs.caption).foregroundStyle(Labs.muted) }
                else if let picture = (value ?? field.defaultValue).flatMap({ CanvasBodyPicture(value: $0, title: field.label) }) {
                    CanvasBodyThumbnail(picture: picture, history: history, height: Labs.coverHeight, width: Labs.cardWidth)
                }
                HStack {
                    LabsButton(title: reading ? "正在读取…" : "上传图片", symbol: "photo") { choose() }.disabled(reading)
                    if filename != nil || ((value ?? field.defaultValue).map { $0 != "" } ?? false) {
                        LabsButton(title: "清除图片", kind: .quiet) { value = ""; filename = nil }
                    }
                }
            } else {
                AppsTextBox(label: field.label, text: Binding(get: { (value ?? field.defaultValue)?.stringValue ?? "" },
                                                               set: { value = .string($0) }))
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = AppsImageFile.types
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            reading = true
            Task {
                defer { reading = false }
                do {
                    let encoded = try await Task.detached { try AppsImageFile.dataURL(url) }.value
                    value = .string(encoded); filename = url.lastPathComponent
                } catch { report(error.localizedDescription) }
            }
        }
    }
}

private enum AppsImageFile {
    static let types: [UTType] = [.png, .jpeg, .webP, .gif]
    static func dataURL(_ url: URL) throws -> String {
        let info = try url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey, .isRegularFileKey])
        let limit = 10_000_000
        guard info.isRegularFile == true, let size = info.fileSize, (1...limit).contains(size),
              let type = info.contentType, let mime = types.first(where: { type.conforms(to: $0) })?.preferredMIMEType else {
            throw GraphRuleError("参考图需为 PNG、JPEG、WebP 或 GIF，单张不超过 10 MB。")
        }
        let data = try Data(contentsOf: url)
        guard !data.isEmpty, data.count <= limit else { throw GraphRuleError("单张参考图不超过 10 MB。") }
        return "data:\(mime);base64,\(data.base64EncodedString())"
    }
}

struct AppsTextBox: View {
    let label: String
    @Binding var text: String
    var body: some View {
        TextEditor(text: $text).font(Labs.body).foregroundStyle(Labs.ink)
            .scrollContentBackground(.hidden).padding(Labs.radiusS)
            .frame(minHeight: Labs.toolbarHeight)
            .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusM))
            .accessibilityLabel(label)
    }
}

struct AppsError: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.circle").font(Labs.caption).foregroundStyle(Labs.error)
            .fixedSize(horizontal: false, vertical: true)
    }
}

enum AppsDates {
    static func display(_ value: String) -> String {
        let date = (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value))
            ?? (try? Date.ISO8601FormatStyle().parse(value))
        return date?.formatted(.dateTime.year().month().day().hour(.twoDigits(amPM: .omitted)).minute().locale(Locale(identifier: "zh_CN"))) ?? value
    }
}
