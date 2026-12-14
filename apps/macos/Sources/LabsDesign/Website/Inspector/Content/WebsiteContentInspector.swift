import LabsWebsiteCore
import SwiftUI

struct WebsiteContentInspector: View {
    @ObservedObject var model: WebsiteCanvasModel
    @ObservedObject private var edits: WebsiteContentEdits

    init(model: WebsiteCanvasModel) {
        self.model = model
        edits = model.contentEdits
    }
    @State private var imageTarget: WebsiteContentTarget?
    @State private var showIssues = false
    private enum ScrollAnchor: Hashable { case top }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let block = model.selectedBlock {
                            LabsSectionHeader("内容检查器", subtitle: block.name).id(ScrollAnchor.top)
                            if block.elements.isEmpty { LabsHint(text: "此区块没有元素，请在白模阶段添加。") }
                            DisclosureGroup("区块位置与布局") {
                                WebsiteLayoutControls(model: model, block: block)
                            }.disabled(!model.canEdit)
                            ForEach(block.elements) { element in
                                elementCard(element, block: block.id).id(element.id)
                            }
                        } else {
                            LabsSectionHeader("内容检查器", subtitle: "请在画板中选择区块。")
                        }
                    }.padding(12)
                }
                .onChange(of: model.selection, initial: true) { _, selection in
                    if let id = selection.item ?? selection.element { proxy.scrollTo(id) }
                    else { proxy.scrollTo(ScrollAnchor.top, anchor: .top) }
                }
            }
            Divider()
            LabsButton(title: "全页检查", symbol: "list.bullet", fullWidth: true) {
                edits.flush(model)
                showIssues = true
            }.padding(8)
        }
        .background(Labs.paper)
        .sheet(isPresented: $showIssues) {
            WebsiteIssuesSheet(model: model)
        }
        .sheet(isPresented: Binding(get: { imageTarget != nil }, set: { if !$0 { imageTarget = nil } })) {
            WebsiteProjectImagePicker(model: model) { image in
                if let imageTarget { edits.setImage(image.reference, at: imageTarget, model: model) }
            }
        }
        .onChange(of: model.project) { _, _ in edits.reset(); imageTarget = nil; showIssues = false }
        .onChange(of: model.selection.element) { _, _ in edits.flush(model) }
        .onChange(of: model.selection.block) { _, _ in edits.flush(model) }
        .onDisappear { edits.flush(model) }
    }

    private func elementCard(_ element: BlockElement, block: String) -> some View {
        let target = WebsiteContentTarget(block: block, element: element.id)
        let selected = model.selection.element == element.id
        return VStack(alignment: .leading, spacing: 8) {
            LabsSectionHeader(element.kind.title, subtitle: element.kind == .items ? (element.display ?? .cards).title : nil)
            if element.kind == .items || element.kind == .links {
                itemGroup(element, block: block)
            } else {
                ForEach(WebsiteContentField.element(element.kind)) { field in
                    fieldView(field, target: target, reference: element.asset)
                }
            }
        }
        .padding(10)
        .background(selected ? Labs.accentSoft : Labs.paper, in: RoundedRectangle(cornerRadius: Labs.radiusM))
        .overlay(RoundedRectangle(cornerRadius: Labs.radiusM).strokeBorder(selected ? Labs.link : Labs.hairline))
        .disabled(!model.canEdit)
    }

    private func itemGroup(_ element: BlockElement, block: String) -> some View {
        let links = element.kind == .links
        let limit = links ? WebsiteLimits.linksPerElement : WebsiteLimits.itemsPerElement
        let title = links ? "链接" : "条目"
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(element.items.count) / \(limit) 条").font(Labs.micro).foregroundStyle(Labs.muted)
            ForEach(Array(element.items.enumerated()), id: \.element.id) { index, item in
                let target = WebsiteContentTarget(block: block, element: element.id, item: item.id)
                LabsPanel(tinted: model.selection.item != item.id, padding: 8) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 0) {
                            Text("\(title) \(index + 1)").font(Labs.bodyMedium)
                            Spacer()
                            itemButton("上移", "arrow.up", edit: .moveItem(block: block, element: element.id, item: item.id, to: index - 1))
                                .disabled(index == 0)
                            itemButton("下移", "arrow.down", edit: .moveItem(block: block, element: element.id, item: item.id, to: index + 1))
                                .disabled(index == element.items.count - 1)
                            itemButton("移除", "trash", edit: .removeItem(block: block, element: element.id, item: item.id))
                        }
                        ForEach(WebsiteContentField.item(element.kind, display: element.display)) { field in
                            fieldView(field, target: target, reference: item.asset)
                            if field.id == .asset, element.display == nil || element.display == .cards || element.display == .list {
                                textField(WebsiteContentField.itemAlt, target: target)
                            }
                        }
                    }
                }.id(item.id)
            }
            LabsButton(title: "添加\(title)", symbol: "plus", kind: .quiet) {
                apply(.addItem(block: block, element: element.id, at: nil))
            }.disabled(element.items.count >= limit)
        }
    }

    private func itemButton(_ title: String, _ symbol: String, edit: WebsiteEdit) -> some View {
        LabsButton(title: "", symbol: symbol, kind: .icon) { apply(edit) }
            .help(title).accessibilityLabel(title)
    }

    private func apply(_ edit: WebsiteEdit) {
        edits.flush(model)
        model.apply(edit)
    }

    @ViewBuilder private func fieldView(_ field: WebsiteContentField, target: WebsiteContentTarget, reference: String?) -> some View {
        if field.id == .asset {
            imageField(reference, target: target)
        } else {
            textField(field, target: target)
            if field.id == .href {
                Menu("链接到本页区块") {
                    ForEach(Array(model.draft.blocks.enumerated()), id: \.element.id) { index, block in
                        Button("\(index + 1) · \(block.name)") {
                            edits.input("#" + block.id, field: field, at: target, model: model)
                            edits.flush(model)
                        }
                    }
                }.controlSize(.small)
            }
        }
    }

    private func textField(_ field: WebsiteContentField, target: WebsiteContentTarget) -> some View {
        let value = edits.value(field, at: target, model: model)
        let problem = field.problem(value)
        let binding = Binding(get: { edits.value(field, at: target, model: model) }, set: {
            edits.input($0, field: field, at: target, model: model)
        })
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(field.title).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                Spacer()
                Text("\(value.count) / \(field.limit) 字").font(Labs.micro).foregroundStyle(problem == nil ? Labs.muted : Labs.error)
            }
            Group {
                if field.multiline {
                    TextField(field.title, text: binding, axis: .vertical).lineLimit(3...6)
                } else {
                    TextField(field.title, text: binding).onSubmit { edits.flush(model) }
                }
            }
            .font(Labs.body).foregroundStyle(Labs.ink).textFieldStyle(.plain)
            .padding(8).frame(minHeight: Labs.controlHeight)
            .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusM))
            if let problem { Text(problem).font(Labs.micro).foregroundStyle(Labs.error).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func imageField(_ reference: String?, target: WebsiteContentTarget) -> some View {
        let image = model.image(for: reference)
        let project = model.project
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                WebsiteArtifactImage(url: image?.fileURL, maxPixels: 240, label: image?.record.name ?? "未选择图片", showsLabelWhenMissing: false)
                    .frame(width: Labs.canvasRailWidth, height: Labs.listRowHeight)
                    .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusS))
                VStack(alignment: .leading, spacing: 2) {
                    LabsButton(title: "从项目素材选择", symbol: "photo.on.rectangle") { imageTarget = target }
                    if reference != nil {
                        LabsButton(title: "移除图片", kind: .quiet) { edits.setImage(nil, at: target, model: model) }
                    }
                }
            }
            if image?.record.mock == true { LabsBadge(text: "模拟素材", tone: .warning) }
            Text("也可将抽屉中的图片拖到这里").font(Labs.micro).foregroundStyle(Labs.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dropDestination(for: String.self) { values, _ in
            guard model.canEdit, model.project == project,
                  let reference = values.lazy.compactMap({ WebsiteProjectImagePicker.dropReference($0, images: model.images) }).first else { return false }
            edits.setImage(reference, at: target, model: model)
            return true
        }
    }
}

private struct WebsiteIssueRow: View {
    let issue: WebsiteIssue
    var blockName: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.circle").foregroundStyle(issue.severity == .error ? Labs.error : Labs.warning)
                VStack(alignment: .leading, spacing: 3) {
                    if let blockName { Text(blockName).font(Labs.bodyMedium).foregroundStyle(Labs.ink) }
                    Text(issue.message).font(Labs.caption).foregroundStyle(Labs.ink).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.right").foregroundStyle(Labs.muted)
            }
            .font(Labs.caption).padding(8)
            .background(issue.severity == .error ? Labs.errorSoft : Labs.warningSoft, in: RoundedRectangle(cornerRadius: Labs.radiusM))
        }.buttonStyle(.plain)
    }
}

struct WebsiteIssuesSheet: View {
    @ObservedObject var model: WebsiteCanvasModel
    var onFocus: () -> Void = {}
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabsSectionHeader("全页问题", subtitle: "\(model.issues.count) 项 · 选择问题以定位内容") {
                LabsButton(title: "关闭") { dismiss() }
            }
            if model.issues.isEmpty { LabsHint(text: "当前草稿没有内容问题。") }
            else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(model.issues) { issue in
                            WebsiteIssueRow(issue: issue, blockName: model.block(issue.block)?.name ?? "页面") {
                                model.focus(issue)
                                onFocus()
                                dismiss()
                            }
                        }
                    }
                }
            }
        }.padding(Labs.pagePadding).frame(width: 500, height: 360, alignment: .topLeading).background(Labs.paper)
    }
}
