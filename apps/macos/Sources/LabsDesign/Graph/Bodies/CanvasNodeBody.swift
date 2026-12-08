import AppKit
import LabsGraphCore
import SwiftUI
import UniformTypeIdentifiers

struct CanvasNodeBody: View {
    @ObservedObject var model: CanvasPageModel
    let id: String
    let definition: NodeDefinition
    /// 量高模式：不套滚动与紧凑态，按完整内容排版，供 `CanvasBodyHeights` 离屏测量节点自然高度。
    var measuring = false
    static let textKinds: Set<String> = ["io.brief", "io.config"]
    static var compactThreshold: CGFloat { Labs.controlHeight * 2 }
    @State private var expanded = false
    @State private var lightbox: CanvasBodyLightbox.Selection?

    var node: GraphNode? { model.document.nodes.first { $0.id == id } }
    var params: [String: JSONValue] { node?.data.params ?? [:] }
    var history: URL { model.runs.environment.historyDirectory }
    var output: NodeOutput? { model.runs.outputs[id] ?? CanvasBodyHistoryRestore.display(node) }
    var status: RunStatus { model.runs.statuses[id] ?? .idle }
    var active: Bool { model.runs.activity == .node(id) || (model.runs.activity == .simulate && [.running, .queued].contains(status)) }
    var canGenerate: Bool { if case .alpha = definition.executor { return true }; return definition.id == "design.palette" }
    var running: Bool { model.runs.isRunning }
    var editable: Bool { node?.data.bypass == false }
    var key: String { definition.id }

    var body: some View {
        if measuring { measuredContents } else { mountedContents }
    }

    @ViewBuilder private var measuredContents: some View {
        if key == "io.brief" || key == "io.config" { textBody(availableHeight: nil) }
        else { stack }
    }

    private func textBody(availableHeight: CGFloat?) -> some View {
        editor("value", definition.param?.label ?? "输入文本", placeholder: key == "io.brief"
               ? "例如：年会主视觉，主题「同行」，为活动标题留出空间。" : (definition.param?.placeholder ?? ""),
               rows: key == "io.brief" ? 3 : 4, availableHeight: availableHeight)
    }

    private var mountedContents: some View {
        GeometryReader { geometry in
            if key == "io.brief" || key == "io.config" {
                textBody(availableHeight: geometry.size.height)
            } else if geometry.size.height < Self.compactThreshold {
                compact
            } else {
                scrollContents
            }
        }
        .foregroundStyle(Labs.ink)
        .disabled(!editable)
        .sheet(item: $lightbox) { CanvasBodyLightbox(selection: $0, history: history) }
    }

    private var compact: some View {
        // 默认画布壳为 120 点；多端口节点有时仅余 12 点。紧凑态保留直接运行和展开入口。
        HStack(spacing: Labs.radiusS) {
            if canGenerate {
                Button(active ? "取消运行" : "生成本节点") { generateOrCancel() }
                    .buttonStyle(LabsPlainPressStyle()).foregroundStyle(Labs.link)
                    .disabled(!active && (running || !CanvasBodyPresentation.canRun(self)))
            }
            if let output = visibleOutput, let label = CanvasBodyResult.badge(output) {
                Text(label).foregroundStyle(output.mock ? Labs.warning : Labs.success)
            }
            Button(canGenerate ? "展开" : (key == "io.output" ? "查看结果" : "展开参数")) { expanded = true }
                .buttonStyle(LabsPlainPressStyle())
        }
        .font(Labs.micro).accessibilityElement(children: .contain)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .popover(isPresented: $expanded, arrowEdge: .trailing) {
            scrollContents.padding(Labs.gridGap)
                .frame(width: max(definition.defaultWidth, Labs.cardWidth), height: Labs.settingsHeight)
                .background(Labs.paper)
        }
    }

    private var scrollContents: some View {
        ScrollView { stack }
    }

    private var stack: some View {
            VStack(alignment: .leading, spacing: Labs.radiusM) {
                if canGenerate { runControl }
                inputs.disabled(active)
                if let result = visibleOutput { resultView(result) }
                else if key == "io.output" { hint("连接上游节点，结果将在这里显示。") }
                if key == "io.character" {
                    LabsButton(title: "接入参考图节点", symbol: "arrow.right", kind: .quiet) { model.deriveBodyNode(from: id) }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, Labs.radiusXS)
    }

    var generateTitle: String { key == "design.palette" ? "提取五色" : "生成本节点" }
    func generateOrCancel() {
        if active { model.runs.cancel() }
        else if !running { model.generateFromBody(id) }
    }

    private var runControl: some View {
        HStack(spacing: Labs.radiusS) {
            if active {
                ProgressView().controlSize(.small).accessibilityLabel("运行中")
                Text("运行中").font(Labs.caption)
                LabsButton(title: "取消", kind: .quiet, action: generateOrCancel)
            } else {
                LabsButton(title: generateTitle, symbol: "play.fill", kind: .primary, action: generateOrCancel)
                    .disabled(running || !CanvasBodyPresentation.canRun(self))
            }
        }
    }

    @ViewBuilder private var inputs: some View {
        switch key {
        case "M1":
            if let brief = upstreamText("brief") { hint(brief) }
            else { hint("将 Brief 文本接入 brief 后生成候选图。") }
        case "io.image":
            imageInput("images", "点击或拖入图片（可多选）", count: 6, legacy: true, wired: upstreamPictures("image"))
            CanvasBodyAssetButton(model: model, id: id)
        case "design.slideStyle", "design.slideStyleAuto", "design.presentation":
            CanvasBodyPresentation.inputs(self)
        case "io.m1lab":
            editor("brief", "活动 Brief", placeholder: "活动 Brief:主题、受众、风格、所需物料…", rows: 3)
            imageInput("images", "添加参考图", count: 6)
            picker("count", "候选方向", (1...3).map { (.number(Double($0)), "\($0) 个方向") }, fallback: .number(3))
        case "M2", "M2.finish", "io.m2lab": refineInputs
        case "image.fusion":
            hint("分别选择背景与前景，融合为一张新图像。")
            HStack(alignment: .top, spacing: Labs.radiusS) {
                imageSource("background", "背景", allowed: [.png, .jpeg, .webP])
                imageSource("foreground", "前景", allowed: [.png, .jpeg, .webP])
            }
            editor("instruction", "融合要求", placeholder: "融合要求（可选）：如将人物放在右侧，统一柔和光照…", rows: 3, limit: 2000)
        case "image.separate":
            hint("生成纯白底前景图与补全背景图。两个输出端口可分别连接后续节点。")
            imageSource("image", "原图", allowed: [.png, .jpeg, .webP])
            editor("subjects", "要保留的主体", placeholder: "主要主体、所有人物、标题文字", rows: 2, limit: 1000)
        case "image.vectorize":
            hint("把 PNG 插画转换为可编辑 SVG，保留原图尺寸。最多 400 万像素。")
            imageSource("image", "PNG 原图", allowed: [.png])
        case "design.palette":
            hint("本地提取，不消耗模型额度。固定五色，默认建议两种主色、三种辅助色。")
            hint("本机取色目前需要连接上游图片；请在参考图节点选图后连入。")
            let pictures = upstreamPictures("image")
            if !pictures.isEmpty { pictureGrid(pictures, label: "取色来源", mockLabel: nil) }
        case "design.rationale":
            hint("用易懂的英文介绍设计，让非专业读者也能理解。")
            // 执行器的 ImageSupport 接受 data URL 字符串，不接受网页版 {kind: data, url} 包装。
            imageSource("image", "设计说明图片", allowed: [.png, .jpeg, .webP])
            editor("context", "补充背景", placeholder: "补充背景（可选）：例如用途、希望传达的信息", rows: 3, limit: 2000)
        case "prompt.creative":
            picker("designMode", "设计类型", [("general", "通用设计"), ("logo", "标志设计")], fallback: "general")
            hint(params["designMode"] == "logo" ? "整理标志设计需求；输出提示词，不是成品。" : "优化需求表达与创意意图，具体画面交给 M1。")
            if let brief = upstreamText("brief") { hint(brief.isEmpty ? "请填写上游 Brief" : brief) }
            else { editor("brief", "创意原始需求", placeholder: "填写原始需求，或连接 Brief 文本节点", rows: 4, limit: 2800) }
            let wired = upstreamPictures("refs")
            imageInput("images", "添加参考图片", count: 6, wired: wired)
            hint("本地与连线参考图合计最多 6 张。")
        case "io.style", "io.character":
            CanvasBodyReferenceForm(bodyModel: self)
        case "io.output": EmptyView()
        default:
            if let spec = definition.param { paramControl(spec) }
        }
    }

    @ViewBuilder private var refineInputs: some View {
        if key == "io.m2lab" {
            imageInput("source", "上传底图")
        } else {
            let base = upstreamPictures("image")
            let hasReferences = !incoming("style").isEmpty || !base.isEmpty && base.count > 1 || incoming("image").contains { $0.source.data.defId == "io.character" }
            if key == "M2", hasReferences {
                picker("referenceBehavior", "参考用途", [("create", "参考创作新画面"), ("refine", "保留原图进行精修")], fallback: "create")
            }
            if base.isEmpty { hint("请连接上游底图。") }
            else { pictureGrid(base, label: "底图", mockLabel: nil) }
        }
        if key == "M2.finish" { hint("使用预设修改指令：修复细节错误，强化质感风格。") }
        else if let wired = upstreamText("instruction"), !wired.isEmpty { hint("使用连线指令：\(wired)") }
        else {
            editor("instruction", "修改指令", placeholder: "说明要修改的区域、添加的文字，或要删除的元素…", rows: key == "M2" ? 2 : 3, limit: 2000)
            if key == "io.m2lab" {
                HStack(spacing: Labs.radiusXS) {
                    snippet("局部修改", "把背景改成")
                    snippet("添加文字", "顶部居中添加标题「…」,白色粗体")
                    snippet("删除元素", "删除右下角的…")
                }
            }
        }
    }

    private func snippet(_ title: String, _ text: String) -> some View {
        LabsButton(title: title, kind: .quiet) {
            model.bodyEdits.flush()
            let old = (params["instruction"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ";。")))
            model.updateParams(id, patch: ["instruction": .string(old.isEmpty ? text : "\(old);\(text)")])
        }
    }

    func imageInput(_ key: String, _ title: String, count: Int = 1, legacy: Bool = false,
                    allowed: [UTType] = [.image], wired: [CanvasBodyPicture] = []) -> some View {
        CanvasBodyImageInput(model: model, id: id, key: key, title: title, maxCount: count,
                             clearLegacy: legacy, allowed: allowed, wired: wired)
    }

    private func imageSource(_ port: String, _ label: String, allowed: [UTType]) -> some View {
        let doc = model.document
        let current = doc.edges.first { $0.target == id && $0.targetHandle == port }
        let choices = doc.nodes.filter { $0.id != id && !$0.data.bypass }.flatMap { source -> [ImageSourceChoice] in
            guard let def = NodeCatalog.standard.definition(source.data.defId), def.executor != .unavailable else { return [] }
            return def.outputs.filter { $0.type == .image }.map { output in
                ImageSourceChoice(id: "\(source.id)::\(output.name)", title: "\(def.title) · \(output.name) · \(source.id.suffix(4))",
                                  nodeID: source.id, port: output.name)
            }
        }
        let activeID = current.map { "\($0.source)::\($0.sourceHandle ?? "")" } ?? ""
        return VStack(alignment: .leading, spacing: Labs.radiusXS) {
            CanvasBodyImageInput(model: model, id: id, key: port, title: "选择\(label)", allowed: allowed,
                                 wired: upstreamPictures(port), replaceConnection: true)
            Picker("\(label)来源", selection: Binding(get: { activeID }, set: { option in
                let edge = choices.first { $0.id == option }.map {
                    GraphEdge(id: GraphIDGenerator.shared.nextId("e"), source: $0.nodeID, sourceHandle: $0.port,
                              target: id, targetHandle: port, extra: ["type": "default"])
                }
                model.setBodyImageSource(id, port: port, value: .null, from: edge)
            })) {
                Text("本地上传").tag("")
                if !activeID.isEmpty, !choices.contains(where: { $0.id == activeID }) { Text("已连接上游").tag(activeID) }
                ForEach(choices) { Text($0.title).tag($0.id) }
            }.font(Labs.caption).controlSize(.small)
            if current != nil {
                LabsButton(title: "清除连线", kind: .quiet) { model.setBodyImageSource(id, port: port, value: .null) }
            }
        }
    }

    private struct ImageSourceChoice: Identifiable { let id: String; let title: String; let nodeID: String; let port: String }

    func hint(_ text: String) -> some View {
        Text(text).font(Labs.caption).foregroundStyle(Labs.muted).fixedSize(horizontal: false, vertical: true)
    }

    func editor(_ key: String, _ title: String, placeholder: String, rows: Int, limit: Int? = nil,
                availableHeight: CGFloat? = nil) -> some View {
        CanvasBodyText(edits: model.bodyEdits, field: .init(id: id, key: key), stored: params[key]?.stringValue ?? "",
                       label: title, placeholder: placeholder, rows: rows, limit: limit, availableHeight: availableHeight).id(key)
    }

    func picker(_ key: String, _ title: String, _ options: [(JSONValue, String)], fallback: JSONValue,
                patch: ((JSONValue) -> Void)? = nil) -> some View {
        let value = params[key] ?? fallback
        return Picker(title, selection: Binding(get: { value }, set: { new in
            if let patch { patch(new) } else { model.updateParams(id, patch: [key: new]) }
        })) {
            if !options.contains(where: { $0.0 == value }) { Text("请选择").tag(value) }
            ForEach(options, id: \.0) { option in Text(option.1).tag(option.0) }
        }.font(Labs.body).controlSize(.small)
    }

    @ViewBuilder private func paramControl(_ spec: ParamSpec) -> some View {
        switch spec.kind {
        case "textarea": editor("value", spec.label, placeholder: spec.placeholder ?? "", rows: 3)
        case "file": imageInput("value", spec.label, allowed: spec.accept == "image/*" ? [.image] : [.item])
        case "text", "string": editor(spec.key, spec.label, placeholder: spec.placeholder ?? spec.label, rows: 1)
        case "select", "enum":
            let options = (spec.extra["options"]?.arrayValue ?? []).compactMap { option -> (JSONValue, String)? in
                if let label = option.stringValue { return (option, label) }
                guard let value = option["value"], let label = option["label"]?.stringValue ?? value.stringValue else { return nil }
                return (value, label)
            }
            picker(spec.key, spec.label, options, fallback: .null)
        default:
            CanvasParamField(model: model, node: node ?? GraphNode(id: id, position: .zero, data: NodeData(defId: key)), spec: spec)
        }
    }

    struct Connection { let source: GraphNode; let port: String? }
    func incoming(_ port: String) -> [Connection] {
        let document = model.document
        return document.edges.filter { $0.target == id && $0.targetHandle == port }.compactMap { edge in
            guard let node = document.nodes.first(where: { $0.id == edge.source }), !node.data.bypass else { return nil }
            return Connection(source: node, port: edge.sourceHandle)
        }
    }

    func upstreamText(_ port: String) -> String? {
        guard let source = incoming(port).first else { return nil }
        return value(from: source)?.stringValue ?? ""
    }

    func value(from connection: Connection) -> JSONValue? {
        if ["io.brief", "io.config", "io.file"].contains(connection.source.data.defId) {
            return connection.source.data.params["value"]
        }
        let upstream = model.runs.outputs[connection.source.id]
        if let port = connection.port, let value = upstream?.ports[port] { return value }
        if let upstream { return upstream.result }
        let params = connection.source.data.params
        switch connection.source.data.defId {
        case "io.image": return params["images"] ?? params["value"]
        default: return nil // 旧序列化结果未带可靠的 mock 标记，不将其冒充本次输出。
        }
    }

    func upstreamPictures(_ port: String) -> [CanvasBodyPicture] {
        incoming(port).flatMap { connection -> [CanvasBodyPicture] in
            guard let value = value(from: connection) else { return [] }
            let result = CanvasBodyResult(value)
            if !result.candidates.isEmpty {
                let count = Double(result.candidates.count)
                let selection = connection.source.data.params["selectedCand"]?.doubleValue ?? 0
                let index = selection >= 0 && selection < count ? Int(selection) : 0
                return [result.candidates[index]]
            }
            return result.images
        }
    }

    var visibleOutput: NodeOutput? {
        if let output, key != "io.output" || output.status == .error { return output }
        guard key == "io.output" else { return output }
        guard let source = incoming("result").first else { return output }
        if let upstream = model.runs.outputs[source.source.id] {
            var result = upstream
            result.result = value(from: source)
            return result
        }
        if let output, output.result?["archiveMockKnown"] != nil { return output }
        if let value = value(from: source), value != .null {
            return NodeOutput(status: .done, notes: "来自上游输入。", mock: false, result: value)
        }
        return output
    }

    @ViewBuilder private func resultView(_ output: NodeOutput) -> some View {
        let result = CanvasBodyResult(output.result)
        let badge = output.result?["archiveMockKnown"] == false ? "来源未标注" : CanvasBodyResult.badge(output)
        HStack(spacing: Labs.radiusS) {
            let status = active ? RunStatus.running : output.status
            LabsBadge(text: CanvasRunSection.label(status), tone: CanvasRunSection.tone(status))
            if let badge { LabsBadge(text: badge, tone: output.mock || badge == "来源未标注" ? .warning : .success) }
        }
        if let notes = output.notes, !notes.isEmpty {
            Text(notes).font(Labs.caption).foregroundStyle(output.status == .error ? Labs.error : Labs.muted)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
        if let presentation = output.result, presentation["type"] == "slideStyle" || presentation["type"] == "deck" {
            CanvasBodyPresentationResults(bodyModel: self, output: output, result: presentation)
        } else if !result.candidates.isEmpty {
            Text("候选 \(result.candidates.count) 张").font(Labs.caption).foregroundStyle(Labs.muted)
            pictureGrid(result.candidates, label: "候选图", mockLabel: badge, selectable: !["io.output", "image.separate"].contains(key),
                        canDerive: ["M1", "io.m1lab"].contains(key), plan: result.text, before: beforePicture, allowExport: true)
            if ["M2", "io.m2lab", "image.fusion"].contains(key) {
                LabsButton(title: "继续精修", symbol: "plus", kind: .quiet) { model.deriveBodyNode(from: id) }.disabled(running)
            }
        } else if !result.images.isEmpty {
            pictureGrid(result.images, label: "参考图", mockLabel: badge, plan: result.text)
        }
        if let text = result.text {
            Text(text).font(Labs.body).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            if key == "design.rationale" {
                LabsButton(title: "复制英文说明", symbol: "doc.on.doc", kind: .quiet) {
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
                }
            }
        }
        if !result.colors.isEmpty { CanvasBodySwatches(colors: result.colors) }
        if let colors = output.result?["report"]?["colors_used"]?.doubleValue, colors.isFinite {
            hint("SVG 用色：\(colors.formatted()) 色")
        }
    }

    private var beforePicture: CanvasBodyPicture? {
        switch key {
        case "M2", "M2.finish": return upstreamPictures("image").first
        case "io.m2lab": return params["source"]?.stringValue.map { CanvasBodyPicture($0, title: "精修前") }
        default: return nil
        }
    }

    func pictureGrid(_ pictures: [CanvasBodyPicture], label: String, mockLabel: String?, selectable: Bool = false,
                     canDerive: Bool = false, plan: String? = nil, before: CanvasBodyPicture? = nil, allowExport: Bool = false) -> some View {
        let images = before.map { [$0] } ?? []
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: canDerive ? Labs.listRowHeight + Labs.gridGap : Labs.listRowHeight), spacing: Labs.radiusS)],
                         alignment: .leading, spacing: Labs.radiusS) {
            ForEach(pictures.indices, id: \.self) { index in
                let selected = params["selectedCand"] == .number(Double(index))
                VStack(alignment: .leading, spacing: Labs.radiusXS) {
                    Button {
                        lightbox = .init(images: images + pictures, index: index + images.count, label: mockLabel, plan: plan)
                    } label: {
                        VStack(spacing: Labs.radiusXS) {
                            CanvasBodyThumbnail(picture: pictures[index], history: history, height: Labs.listRowHeight)
                            Text(pictures[index].title).font(Labs.micro).lineLimit(1)
                        }
                    }.buttonStyle(LabsPlainPressStyle()).accessibilityLabel("放大\(label) \(index + 1)")
                    if selectable && pictures.count > 1 {
                        LabsButton(title: selected ? "已选用" : "选用", kind: .quiet) {
                            model.selectBodyCandidate(id, index: selected ? nil : index)
                        }.disabled(running)
                    }
                    if allowExport, case let .reference(reference) = pictures[index].source,
                       let parts = CanvasBodyArchiveFile.parts(reference) {
                        CanvasBodyCandidateExport(history: history, id: parts.id, filename: parts.name) { model.showNotice($0) }
                    }
                    if canDerive {
                        LabsButton(title: "派生 M2", kind: .quiet) { model.deriveBodyNode(from: id, candidate: index) }.disabled(running)
                    }
                }
                .background(selected ? Labs.accentSoft : Labs.clear, in: RoundedRectangle(cornerRadius: Labs.radiusS))
            }
        }
    }
}
