import LabsWebsiteCore
import SwiftUI

struct WebsiteDesignComparison: View {
    @ObservedObject var model: WebsiteCanvasModel
    let project: WebsiteProject
    let original: WebsiteDraft
    @State var width: Int
    @Environment(\.dismiss) private var dismiss
    @State private var candidate = "local-0"
    @State private var options: [WebsiteDesignOption] = []
    @State private var request: Task<Void, Never>?
    @State private var instructions = ""
    @State private var local = false
    @State private var error: String?
    @State private var modelName: String?

    private var choices: [WebsiteDesignOption] { WebsiteDesignOption.builtins(original) + options }
    private var version: WebsiteVersionRecord? { model.versions.first { $0.id == candidate } }
    private var blockID: String? { local ? model.selection.block : nil }
    private var changed: Bool {
        model.project != project || model.draft.blocks.map(\.id) != original.blocks.map(\.id) ||
            model.draft.blocks.map(\.layout) != original.blocks.map(\.layout) ||
            model.draft.style != original.style || model.draft.appearance != original.appearance
    }

    private var comparisonBase: WebsiteDraft { changed ? original : model.draft }

    private var proposal: WebsiteDraft? {
        guard let value = choices.first(where: { $0.id == candidate })?.draft else { return nil }
        var mixed = comparisonBase
        guard mixed.blocks.map(\.id) == value.blocks.map(\.id) else { return nil }
        if blockID == nil {
            mixed.style = value.style
            mixed.appearance = value.appearance
        }
        for i in mixed.blocks.indices where blockID == nil || mixed.blocks[i].id == blockID {
            mixed.blocks[i].layout = value.blocks[i].layout
        }
        return mixed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.nodeInset) {
            LabsSectionHeader("方案对比", subtitle: "左侧为当前稿，右侧仅供比较。采用后可一步撤销。") {
                LabsButton(title: "关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack {
                LabsSegmented(items: [1440, 768, 375], label: { "\($0)" }, selection: $width)
                Spacer()
                if let block = model.selectedBlock {
                    Toggle("只调整「\(block.name)」", isOn: $local).disabled(version != nil || request != nil)
                }
                Picker("对比", selection: $candidate) {
                    ForEach(choices) { Text($0.title).tag($0.id) }
                    if WebsiteWidths.all.contains(width) {
                        ForEach(model.versions) { Text("历史版本 v\($0.version)").tag($0.id) }
                    }
                }.fixedSize()
            }
            HStack(spacing: Labs.nodeInset) {
                WebsiteLivePreview(input: .init(project: project, draft: comparisonBase), width: width, focus: blockID)
                Divider()
                if let proposal {
                    WebsiteLivePreview(input: .init(project: project, draft: proposal), width: width, focus: blockID)
                } else if let version {
                    ScrollView {
                        WebsiteArtifactImage(url: WebsiteVersionFiles(project: project, version: version).screenshotURL(width),
                                             maxPixels: 0, label: "历史版本截图").frame(maxWidth: CGFloat(width))
                    }.frame(maxWidth: .infinity)
                }
            }.frame(maxHeight: .infinity)
            if let error { LabsHint(text: error) }
            if changed { LabsHint(text: "当前稿已变更，请关闭后重新对比。") }
            HStack {
                LabsTextField(placeholder: "设计要求，例如突出首屏图片和展览日期", text: $instructions, symbol: nil)
                if request != nil {
                    ProgressView().controlSize(.small)
                    LabsButton(title: "取消生成") { request?.cancel() }
                } else {
                    LabsButton(title: "AI 生成三套版式", symbol: "sparkles") { ask() }
                        .disabled(!model.canUseAgent || model.agentState.isRunning || model.project != project || !model.canEdit)
                }
                if let proposal {
                    LabsButton(title: local ? "采用区块布局" : "采用整页方案", kind: .primary) {
                        if model.applyDesign(proposal, only: blockID) { dismiss() }
                    }.disabled(!model.canEdit || request != nil || changed)
                } else { Text("历史版本仅供对照").font(Labs.caption) }
            }
            if !model.agentModels.isEmpty {
                Picker("AI 模型", selection: $model.agentModel) {
                    Text("本机默认模型").tag("")
                    if !model.agentModel.isEmpty, !model.agentModels.contains(model.agentModel) {
                        Text(model.agentModel).tag(model.agentModel)
                    }
                    ForEach(model.agentModels, id: \.self) { Text($0).tag($0) }
                }.disabled(request != nil).controlSize(.small)
            }
            LabsHint(text: "本机 pi · \(modelName ?? (model.agentModel.isEmpty ? "默认模型" : model.agentModel)) · 发送设计要求、区块结构与字数。历史截图仅支持 1440 和 375。")
        }.font(Labs.body).padding(Labs.pagePadding).frame(minWidth: 800, idealWidth: 1080, minHeight: 560, idealHeight: 720)
        .background(Labs.paper)
        .onChange(of: width) { _, value in if value == 768 && version != nil { candidate = "local-0" } }
        .onChange(of: local) { _, _ in options = []; candidate = "local-0"; modelName = nil }
        .task { if model.agentModels.isEmpty { await model.loadAgentModels() } }
        .onDisappear { request?.cancel() }
    }

    private func ask() {
        let scope = blockID
        error = nil
        request = Task {
            defer { request = nil }
            do {
                let prompt = try WebsiteDesignOption.prompt(comparisonBase, instructions: instructions, selected: scope)
                let reply = try await model.designReply(prompt)
                try Task.checkCancellation()
                let proposals = try WebsiteDesignOption.parse(reply.text, draft: original, selected: scope)
                options = proposals
                modelName = reply.model
                candidate = proposals[0].id
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
}
