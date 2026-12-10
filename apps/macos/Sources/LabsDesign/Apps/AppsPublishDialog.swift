import AppKit
import LabsGraphRunner
import LabsGraphCore
import SwiftUI
import UniformTypeIdentifiers

struct AppsPublishDialog: View {
    let graph: PublishedGraph
    let selectedID: String?
    @ObservedObject var library: AppsLibraryModel
    let openLibrary: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = "我的主视觉功能"
    @State private var description = ""
    @State private var target = ""
    @State private var selectedOnly: Bool
    @State private var issue: String?
    @State private var publishing = false
    @State private var published: PublishedVersion?

    init(graph: PublishedGraph, selectedID: String?, library: AppsLibraryModel, openLibrary: @escaping () -> Void = {}) {
        self.graph = graph; self.selectedID = selectedID; self.library = library; self.openLibrary = openLibrary
        _selectedOnly = State(initialValue: selectedID != nil)
    }

    private var chosen: PublishedGraph { selectedOnly ? selectedID.map(graph.only) ?? graph : graph }
    private var check: Result<CompiledGraph, Error> { Result { try GraphCompiler.compileGraph(chosen.document) } }

    var body: some View {
        AppsDialogFrame(title: "封装为应用", subtitle: "发布到这台电脑上的应用库", close: { dismiss() }) {
            VStack(alignment: .leading, spacing: Labs.gridGap) {
                if let published {
                    LabsBadge(text: "版本 \(published.version) 已发布", tone: .success)
                    LabsHint(text: "已出现在 Labs「应用库」的可用功能中。")
                    fields(published.definition)
                    LabsButton(title: "打开", symbol: "arrow.right", kind: .primary) { dismiss(); openLibrary() }.help("在应用库中打开")
                } else {
                    LabsHint(text: "支持主视觉生成、精修、融合、分离、PNG 转 SVG 等图像功能。")
                    VStack(alignment: .leading, spacing: Labs.radiusS) {
                        Text("功能名称").font(Labs.caption).foregroundStyle(Labs.ink)
                        LabsTextField(placeholder: "功能名称", text: $name, symbol: "square.grid.2x2")
                        Text("说明（选填）").font(Labs.caption).foregroundStyle(Labs.ink)
                        AppsTextBox(label: "说明", text: $description)
                    }
                    Picker("发布到", selection: $target) {
                        Text("创建新功能").tag("")
                        ForEach(library.workflows.filter { !$0.id.hasPrefix("visual-") }) { workflow in
                            Text(workflow.name + "（新增版本）").tag(workflow.id)
                        }
                    }.font(Labs.caption).fixedSize()
                    if selectedID != nil {
                        Picker("发布范围", selection: $selectedOnly) {
                            Text("选中的模块（缺少的输入自动变成表单）").tag(true)
                            Text("整个画布（按连线顺序执行）").tag(false)
                        }.font(Labs.caption).fixedSize()
                    }
                    switch check {
                    case .success(let definition): fields(definition)
                    case .failure(let error): AppsError(text: error.localizedDescription)
                    }
                    if let issue = issue ?? library.issue { AppsError(text: issue) }
                    LabsHint(text: "发布版本独立保存。整条链使用节点配置的候选序号，默认第一张；需要中途选图时，将生成与精修分别发布。")
                    LabsButton(title: publishing ? "正在发布…" : "发布到本机应用库", kind: .primary) { Task { await publish() } }
                        .disabled(publishing || (try? check.get()) == nil)
                }
            }.disabled(publishing)
        }.task { await library.refresh() }
    }

    private func fields(_ definition: CompiledGraph) -> some View {
        LabsPanel {
            VStack(alignment: .leading, spacing: Labs.radiusM) {
                Text("运行表单预览").font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                if definition.fields.isEmpty { Text("无需额外输入").font(Labs.caption).foregroundStyle(Labs.muted) }
                ForEach(definition.fields, id: \.key) { field in
                    HStack {
                        Text(field.label).font(Labs.body).foregroundStyle(Labs.ink)
                        Spacer()
                        LabsBadge(text: field.type == .image ? "图片" : "文字", tone: .neutral)
                        LabsBadge(text: field.required ? "必填" : "选填", tone: field.required ? .accent : .neutral)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func publish() async {
        publishing = true; issue = nil
        defer { publishing = false }
        do { published = try await library.publish(id: target.isEmpty ? nil : target, name: name, description: description, graph: chosen) }
        catch { issue = error.localizedDescription }
    }
}

struct AppsAlphaDraftDialog: View {
    let graph: PublishedGraph
    let selectedID: String?
    let project: AlphaPublishDraft.Project
    @Environment(\.dismiss) private var dismiss
    @State private var scope: AlphaPublishDraft.Scope
    @State private var name: String
    @State private var requirements = ""
    @State private var issue: String?
    @State private var saved = false

    init(graph: PublishedGraph, selectedID: String?, project: AlphaPublishDraft.Project) {
        self.graph = graph; self.selectedID = selectedID; self.project = project
        _scope = State(initialValue: selectedID == nil ? .all : .connected)
        _name = State(initialValue: graph.nodes.contains(where: { $0.defId == "design.presentation" }) ? "我的 PPT 在线工作台" : "我的在线功能")
    }

    private var kit: Result<JSONValue, Error> {
        Result { try AlphaPublishDraft.prepare(graph, name: name, requirements: requirements, project: project, scope: scope, selectedID: selectedID) }
    }

    var body: some View {
        AppsDialogFrame(title: "导出 alphamate 草案", subtitle: "仅导出功能框架，不调用平台", close: { dismiss() }) {
            VStack(alignment: .leading, spacing: Labs.gridGap) {
                LabsBadge(text: "Alpha 项目 · \(project.name) · \(project.id)", tone: .neutral)
                LabsTextField(placeholder: "功能名称", text: $name, symbol: "square.grid.2x2")
                Picker("交接范围", selection: $scope) {
                    ForEach(AlphaPublishDraft.Scope.allCases, id: \.self) { option in
                        Text(option.label).tag(option)
                    }
                }.font(Labs.caption).fixedSize()
                Text("页面要求（选填）").font(Labs.caption).foregroundStyle(Labs.ink)
                AppsTextBox(label: "页面要求", text: $requirements)
                LabsHint(text: "只保留节点、端口、连线与运行设置，不携带需求正文、图片、生成结果或资源文件。")
                switch kit {
                case .success(let value):
                    let manifest = value["manifest"]
                    LabsBadge(text: "\(manifest?["nodes"]?.arrayValue?.count ?? 0) 个节点 · \(manifest?["edges"]?.arrayValue?.count ?? 0) 条连线 · \(manifest?["workflows"]?.arrayValue?.count ?? 0) 个工作流", tone: .accent)
                    LabsButton(title: "保存", symbol: "arrow.down.doc", kind: .primary) { save(value) }.help("保存框架 JSON")
                case .failure(let error): AppsError(text: error.localizedDescription)
                }
                if let issue { AppsError(text: issue) }
                if saved { LabsBadge(text: "已导出草案，未发布到平台", tone: .success) }
            }
        }
    }

    private func save(_ value: JSONValue) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = AlphaPublishDraft.filename
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
                try encoder.encode(value).write(to: url, options: .atomic)
                issue = nil; saved = true
            } catch { issue = "保存草案失败：\(error.localizedDescription)" }
        }
    }
}

private struct AppsDialogFrame<Content: View>: View {
    let title: String
    let subtitle: String
    let close: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            LabsToolbar(title: title, subtitle: subtitle) { LabsButton(title: "关闭", action: close) }
            ScrollView {
                content.padding(Labs.pagePadding).frame(maxWidth: .infinity, alignment: .leading)
            }
        }.frame(width: Labs.sheetWidth, height: Labs.sheetHeight).background(Labs.paper)
    }
}
