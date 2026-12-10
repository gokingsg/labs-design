import LabsGraphCore
import SwiftUI
import UniformTypeIdentifiers

struct CanvasInspector: View {
    @ObservedObject var model: CanvasPageModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                LabsSectionHeader("节点属性")
                if model.selection.count > 1 {
                    Text("已选 \(model.selection.count) 个节点").font(Labs.title)
                    deleteButton("删除")
                } else if let id = model.selection.first, let node = model.document.nodes.first(where: { $0.id == id }) {
                    if let definition = NodeCatalog.standard.definition(node.data.defId) {
                        details(node, definition: definition).id(node.id)
                    } else {
                        LabsHint(text: "未找到节点定义：\(node.data.defId)")
                        deleteButton("删除")
                    }
                } else {
                    LabsEmpty(symbol: "cursorarrow", title: "未选中节点", detail: "在画布上选择节点，查看端口并编辑参数。")
                }
            }
            .foregroundStyle(Labs.ink)
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        }.background(Labs.paper)
    }

    private func details(_ node: GraphNode, definition: NodeDefinition) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(definition.title).font(Labs.title)
            executor(definition.executor)
            if case .alpha(let role) = definition.executor {
                AlphaRoleAccessHint(role: role)
            }
            if !definition.summary.isEmpty {
                Text(definition.summary).font(Labs.body).foregroundStyle(Labs.muted)
            }
            if let boundary = definition.boundary, !boundary.isEmpty {
                Text(boundary).font(Labs.caption).foregroundStyle(Labs.warning)
                    .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Labs.warningSoft, in: RoundedRectangle(cornerRadius: Labs.radiusS))
            }
            Divider()
            if let spec = definition.param {
                CanvasParamField(model: model, node: node, spec: spec)
                    .disabled(node.data.bypass || definition.executor == .unavailable)
            }
            if definition.executor == .unavailable {
                LabsHint(text: CanvasLibrary.unavailableReason)
            } else {
                Toggle("跳过", isOn: Binding(get: { node.data.bypass }, set: { model.setBypass(node.id, enabled: $0) }))
                    .font(Labs.body).toggleStyle(.switch).controlSize(.small).tint(Labs.link)
                if node.data.bypass { LabsHint(text: "执行时跳过此节点；参数保留，恢复后可继续编辑。") }
            }
            CanvasRunSection(model: model, node: node, definition: definition)
            ports("输入端口", NodeCatalog.standard.definition(for: node, edges: model.document.edges)?.inputs ?? definition.inputs)
            ports("输出端口", definition.outputs)
            Divider()
            deleteButton("删除")
        }
    }

    private func executor(_ executor: Executor) -> some View {
        HStack {
            Text("执行方").font(Labs.caption).foregroundStyle(Labs.muted)
            switch executor {
            case .alpha: LabsBadge(text: "Alpha", tone: .accent)
            case .local: LabsBadge(text: "本地", tone: .success)
            case .unavailable: LabsBadge(text: "未接入")
            }
        }
    }

    private func ports(_ title: String, _ specs: [PortSpec]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(Labs.bodyMedium).accessibilityAddTraits(.isHeader)
            if specs.isEmpty { Text("无").font(Labs.caption).foregroundStyle(Labs.muted) }
            ForEach(specs, id: \.name) { port in
                let name = Self.portNames[port.name] ?? ExtraPorts.index(port.name).map { "附加 \($0)" } ?? port.name
                ViewThatFits(in: .horizontal) {
                    HStack { Text(name); Spacer(); portDetail(port) }
                    VStack(alignment: .leading) { Text(name); portDetail(port) }
                }.font(Labs.caption).accessibilityElement(children: .combine)
            }
        }
    }

    private func portDetail(_ port: PortSpec) -> some View {
        Text("\(Self.portTypes[port.type] ?? port.type.rawValue) · \(port.optional ? "可选" : "必填")\(port.multi ? " · 多路" : "")")
            .foregroundStyle(Labs.muted).fixedSize(horizontal: true, vertical: false)
    }

    private func deleteButton(_ title: String) -> some View {
        Button(action: model.deleteSelection) {
            Label(title, systemImage: "trash").font(Labs.bodyMedium).foregroundStyle(Labs.error)
                .frame(minHeight: Labs.controlHeight)
        }.buttonStyle(LabsPlainPressStyle())
    }

    private static let portTypes: [PortType: String] = [
        .brief: "需求", .text: "文本", .image: "图像", .layers: "图层", .mask: "遮罩", .regions: "区域",
        .report: "报告", .assets: "素材", .config: "配置", .file: "文件", .any: "任意", .palette: "色板",
        .presentation: "演示文稿", .slideStyle: "演示风格", .extra: "文字或图片"
    ]
    private static let portNames: [String: String] = [
        "brief": "需求", "refs": "参考图", "text": "文本", "prompt": "提示词", "candidates": "候选图", "style": "风格",
        "image": "图像", "instruction": "修改指令", "result": "结果", "description": "设计说明", "file": "文件", "config": "配置",
        "palette": "色板", "foreground": "前景图", "background": "背景图", "presentation": "演示文稿", "attachments": "附件",
        "logo": "品牌标识", "report": "报告", "materials": "物料", "query": "问题", "draft": "草案", "assets": "素材",
        "evidence": "证据", "asset": "素材", "variants": "变体", "target": "待检查内容", "answer": "答案"
    ]
}

struct CanvasParamField: View {
    let model: CanvasPageModel
    let node: GraphNode
    let spec: ParamSpec

    private var key: String { Self.storageKey(for: spec) }
    private var value: JSONValue? { node.data.params[key] }

    static func storageKey(for spec: ParamSpec) -> String {
        // 网页 Inspector 对 textarea/file 通过 onParamChange 写 value，key 只是定义标签。
        ["textarea", "file"].contains(spec.kind) ? "value" : spec.key
    }

    private var text: Binding<String> {
        Binding(get: { value?.stringValue ?? "" }, set: { write(.string($0)) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(spec.label).font(Labs.bodyMedium)
            control.accessibilityLabel(spec.label)
        }
    }

    @ViewBuilder private var control: some View {
        switch spec.kind {
        case "textarea":
            ZStack(alignment: .topLeading) {
                TextEditor(text: text).scrollContentBackground(.hidden)
                    .frame(minHeight: Labs.controlHeight * 3)
                if text.wrappedValue.isEmpty, let placeholder = spec.placeholder {
                    Text(placeholder).foregroundStyle(Labs.muted).padding(5)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }.font(Labs.body).padding(4).background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusS))
        case "text", "string":
            TextField(spec.placeholder ?? "", text: text).font(Labs.body).textFieldStyle(.roundedBorder)
        case "number", "integer":
            TextField(spec.placeholder ?? "", value: Binding(get: { value?.doubleValue ?? 0 }, set: { number in
                guard number.isFinite else { return }
                write(.number(spec.kind == "integer" ? number.rounded(.towardZero) : number))
            }), format: .number).font(Labs.body).textFieldStyle(.roundedBorder)
        case "bool", "boolean", "toggle", "checkbox":
            Toggle(spec.label, isOn: Binding(get: { value?.boolValue ?? false }, set: { write(.bool($0)) }))
                .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(Labs.link)
        case "select", "enum":
            let options = (spec.extra["options"]?.arrayValue ?? []).compactMap { option -> (JSONValue, String)? in
                if let label = option.stringValue { return (option, label) }
                guard let value = option["value"], let label = option["label"]?.stringValue ?? value.stringValue else { return nil }
                return (value, label)
            }
            if options.isEmpty { LabsHint(text: "没有可用选项") }
            else {
                Picker(spec.label, selection: Binding(get: { value ?? .null }, set: write)) {
                    if !options.contains(where: { $0.0 == value }) { Text("请选择").tag(value ?? .null) }
                    ForEach(options, id: \.0) { option in Text(option.1).tag(option.0) }
                }.labelsHidden().font(Labs.body)
            }
        case "file":
            CanvasFileParam(model: model, node: node, spec: spec)
        default:
            LabsHint(text: "此参数类型待接入：\(spec.kind)")
        }
    }

    private func write(_ value: JSONValue) { model.updateParams(node.id, patch: [key: value]) }
}
