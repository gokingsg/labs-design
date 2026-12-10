import LabsProjectStore
import SwiftUI

extension Labs {
    // 项目表单：保留位置行与完整的新建字段；绑定只选择位置。
    static let projectCreationSheetHeight: CGFloat = 630
    static let projectBindingSheetHeight: CGFloat = 300
}

struct NewProjectSheet: View {
    let binding: Project?
    @EnvironmentObject private var library: ProjectLibrary
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.legacyMigrationSource) private var legacySource
    @StateObject private var form = ProjectFolderForm()
    @StateObject private var migration = LegacyMigrationModel()
    @State private var bound: ProjectManifest?
    @State private var bindingError: String?
    @State private var submitting = false
    @State private var name: String
    @State private var platform = "网页"
    @State private var styleID: String
    @State private var requirement: String
    @State private var template = "空白"
    private let platforms = ["网页", "PPT", "APP", "小程序"]
    private let templates = ["空白", "活动页", "落地页"]
    private let styles = [(id: "editorial", name: "编辑排版"), (id: "dark", name: "深色科技"), (id: "system", name: "简洁系统")]

    init(binding: Project? = nil, initialName: String = "") {
        self.binding = binding
        _name = State(initialValue: binding?.name ?? initialName)
        _styleID = State(initialValue: binding?.style ?? "editorial")
        _requirement = State(initialValue: binding?.brief ?? "")
    }

    private var location: ProjectFolderForm.Location { .init(name: ProjectFolderForm.projectName(name), parent: form.parent) }
    private var title: String { binding == nil ? "新建项目" : "绑定文件夹" }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Labs.radiusS) {
                    Text(title).font(Labs.title).foregroundStyle(Labs.ink)
                    Text(binding?.name ?? "给想法一个名字，再选择起手方向。")
                        .font(Labs.caption).foregroundStyle(Labs.muted)
                }
                Spacer()
                LabsButton(title: "", symbol: "xmark", kind: .icon) { finish() }
                    .keyboardShortcut(.cancelAction).accessibilityLabel("关闭\(title)").disabled(submitting)
            }.padding(.horizontal, 24).padding(.vertical, Labs.gridGap)
            Divider().overlay(Labs.hairline)
            ScrollView {
                VStack(alignment: .leading, spacing: Labs.radiusL) {
                    if let notice = migration.notice {
                        LegacyMigrationBanner(notice: notice)
                    } else {
                        if binding == nil { nameAndPlatform }
                        locationField
                        if binding == nil {
                            styleField
                            requirementField
                            templateField
                        }
                        LabsHint(text: binding == nil
                            ? "项目保存在所选文件夹里，可直接在访达中查看、备份和迁移。创建时不会调用 Agent，也不会生成内容。"
                            : "绑定后自动复制旧版画布、运行、产出与素材。原文件保留不动。", symbol: "info.circle")
                    }
                }.padding(.horizontal, 24).padding(.vertical, 16)
            }
            if let issue = bindingError ?? form.error ?? library.problem {
                Text(issue).font(Labs.caption).foregroundStyle(Labs.error)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.vertical, Labs.radiusM)
                    .textSelection(.enabled)
            }
            Divider().overlay(Labs.hairline)
            HStack(spacing: 10) {
                if binding == nil {
                    Text("\(platform) · \(styles.first { $0.id == styleID }?.name ?? "编辑排版")")
                        .font(Labs.caption).foregroundStyle(Labs.quiet)
                }
                Spacer()
                if bound != nil {
                    LabsButton(title: "查看", kind: .primary) { finish() }
                } else {
                    LabsButton(title: "取消") { dismiss() }.disabled(submitting)
                    LabsButton(title: binding == nil ? "创建项目" : "绑定文件夹", kind: .primary) { createProject() }
                        .disabled(submitting || !library.isAvailable || form.destination(for: location) == nil)
                }
            }.padding(.horizontal, 24).padding(.vertical, 16).background(Labs.sidebar)
        }
        .interactiveDismissDisabled(submitting)
        .frame(width: Labs.sheetWidth, height: binding == nil ? Labs.projectCreationSheetHeight : Labs.projectBindingSheetHeight)
        .background(Labs.paper)
        .task(id: location) { await form.updateLocation(location, library: library) }
    }

    private var nameAndPlatform: some View {
        HStack(alignment: .top, spacing: Labs.gridGap) {
            field("项目名称") {
                LabsTextField(placeholder: "例如：品牌开放日", text: $name, symbol: "pencil")
            }.frame(maxWidth: .infinity)
            field("平台") {
                LabsSegmented(items: platforms, label: { $0 }, selection: $platform)
            }
        }
    }

    private var locationField: some View {
        field("位置") {
            HStack {
                Text(form.destination(for: location)?.path ?? (library.isAvailable ? "尚未确定保存位置" : "项目存储不可用"))
                    .font(Labs.caption).foregroundStyle(Labs.ink).textSelection(.enabled)
                    .lineLimit(2).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                LabsButton(title: "更改") {
                    if let parent = ProjectDirectoryPanel.choose(title: "选择项目的上级目录",
                                                                 parent: form.parent ?? library.locations?.defaultParent, canCreate: true) {
                        form.parent = parent
                    }
                }.disabled(!library.isAvailable)
                if form.parent != nil {
                    LabsButton(title: "默认") { form.parent = nil }.help("恢复默认位置")
                }
            }
        }
    }

    private var styleField: some View {
        field("风格方向") {
            HStack(spacing: 12) {
                ForEach(styles, id: \.id) { style in
                    Button { styleID = style.id } label: {
                        HStack(spacing: 10) {
                            LabsPreview(kind: style.id).frame(width: 58, height: 52).clipped()
                                .clipShape(RoundedRectangle(cornerRadius: Labs.radiusXS))
                            VStack(alignment: .leading, spacing: Labs.radiusXS) {
                                Text(style.name).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                                Text("静态示意").font(Labs.micro).foregroundStyle(Labs.quiet)
                            }
                            Spacer(minLength: 0)
                            if styleID == style.id { Image(systemName: "checkmark").font(Labs.groupLabel).foregroundStyle(Labs.ink) }
                        }.padding(9).frame(maxWidth: .infinity, alignment: .leading)
                            .background(styleID == style.id ? Labs.wash : Labs.paper, in: RoundedRectangle(cornerRadius: Labs.radiusM))
                            .overlay(RoundedRectangle(cornerRadius: Labs.radiusM).strokeBorder(styleID == style.id ? Labs.ink : Labs.hairline, lineWidth: 1))
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private var requirementField: some View {
        field("需求简述") {
            ZStack(alignment: .topLeading) {
                if requirement.isEmpty {
                    Text("目标是什么？面向谁？有哪些必须呈现的信息？")
                        .font(Labs.caption).foregroundStyle(Labs.quiet).padding(12)
                }
                TextEditor(text: $requirement).font(Labs.body).foregroundStyle(Labs.ink)
                    .scrollContentBackground(.hidden).padding(8).frame(height: 88)
            }.background(Labs.paper, in: RoundedRectangle(cornerRadius: Labs.radiusS))
                .overlay(RoundedRectangle(cornerRadius: Labs.radiusS).strokeBorder(Labs.hairline, lineWidth: 1))
        }
    }

    private var templateField: some View {
        field("起手模板") {
            HStack(spacing: Labs.radiusM) {
                ForEach(templates, id: \.self) { item in
                    LabsChip(text: item, selected: template == item) { template = item }
                }
                Spacer()
                Text("仅为示意，不应用模板").font(Labs.micro).foregroundStyle(Labs.quiet)
            }
        }
    }

    private func createProject() {
        if let binding {
            guard !submitting, let target = form.destination(for: location) else { return }
            submitting = true
            bindingError = nil
            Task {
                defer { submitting = false }
                do {
                    bound = try await migration.bind(binding, at: target, library: library, source: legacySource)
                    if legacySource == nil { finish() }
                } catch { bindingError = error.localizedDescription }
            }
            return
        }
        guard let manifest = form.submit(location, brief: requirement, style: styleID, bindingID: nil, library: library) else { return }
        model.route = .project(manifest.id)
        model.show("已创建项目「\(manifest.name)」")
        dismiss()
    }

    private func finish() {
        if let bound { model.route = .project(bound.id) }
        dismiss()
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            Text(label).font(Labs.bodyMedium).foregroundStyle(Labs.muted)
            content()
        }
    }
}
