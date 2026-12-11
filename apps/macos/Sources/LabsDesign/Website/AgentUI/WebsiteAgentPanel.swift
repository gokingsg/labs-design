import LabsWebsiteCore
import SwiftUI

private struct WebsiteAgentSessionKey: EnvironmentKey {
    static let defaultValue: WebsiteAgentSession? = nil
}

extension EnvironmentValues {
    fileprivate var websiteAgentSession: WebsiteAgentSession? {
        get { self[WebsiteAgentSessionKey.self] }
        set { self[WebsiteAgentSessionKey.self] = newValue }
    }
}

/// 非模态浮层：放在画布页而不是某个入口下，切换阶段或开始页消失也不丢请求。
@MainActor
struct WebsiteAgentPresentation: ViewModifier {
    @ObservedObject var model: WebsiteCanvasModel
    @State private var session = WebsiteAgentSession()

    func body(content: Content) -> some View {
        content
            .environment(\.websiteAgentSession, session)
            .overlay(alignment: .topTrailing) {
                if session.isPresented, session.project == model.project, model.project != nil {
                    WebsiteAgentPanel(model: model, session: session)
                        .padding(.top, Labs.toolbarHeight + Labs.listRowHeight + Labs.nodeInset)
                        .padding([.trailing, .bottom], Labs.nodeInset)
                }
            }
            .onChange(of: model.project) { session.resetPresentation() }
    }
}

@MainActor
struct WebsiteAgentEntryButton: View {
    @ObservedObject var model: WebsiteCanvasModel
    let entry: WebsiteAgentEntry
    @Environment(\.websiteAgentSession) private var session

    var body: some View {
        let reason = if let session { session.entryUnavailable(entry, in: model) }
                     else { WebsiteAgentSession.entryUnavailable(entry, in: model) }
        LabsButton(title: entry.title, symbol: "sparkles") { session?.open(entry, in: model) }
            .disabled(reason != nil || session == nil)
            .help(reason ?? entry.title)
            .accessibilityHint(reason ?? "打开 AI 助手表单")
    }
}

@MainActor
struct WebsiteAgentToolbarEntry: View {
    @ObservedObject var model: WebsiteCanvasModel
    @Environment(\.websiteAgentSession) private var session

    var body: some View {
        if let session, !session.isPresented, session.project == model.project, model.project != nil {
            if model.agentState != .idle || model.agentSuggestion != nil {
                LabsButton(title: resumeTitle, symbol: "sparkles") { session.resume(in: model) }
            } else {
                LabsButton(title: "", symbol: "sparkles", kind: .icon) { session.resume(in: model) }
                    .accessibilityLabel("返回 AI 助手").help("返回 AI 助手")
                stageEntry
            }
        } else if model.project != nil {
            stageEntry
        }
    }

    @ViewBuilder private var stageEntry: some View {
        switch model.stage {
        case .wireframe where !model.draft.blocks.isEmpty:
            WebsiteAgentEntryButton(model: model, entry: .wireframe)
        case .content:
            WebsiteAgentEntryButton(model: model, entry: .content)
        default: EmptyView()
        }
    }

    private var resumeTitle: String {
        if model.agentState.isRunning { return "查看 AI 进度" }
        if model.agentSuggestion != nil { return "查看 AI 建议" }
        return "返回 AI 助手"
    }
}

@MainActor
struct WebsiteAgentPanel: View {
    @ObservedObject var model: WebsiteCanvasModel
    @Bindable var session: WebsiteAgentSession
    @State private var modelExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LabsSectionHeader(session.mode.title, subtitle: "AI 助手 · 本机 Pi") {
                LabsButton(title: "", symbol: "xmark", kind: .icon, action: session.hide)
                    .accessibilityLabel("收起 AI 助手").help("收起浮层，不取消请求")
            }
            .padding(Labs.nodeInset)
            rule

            ScrollView {
                VStack(alignment: .leading, spacing: Labs.nodeInset) {
                    if case .running(let task) = model.agentState {
                        progress(task)
                    } else if let result = model.agentSuggestion {
                        replacementHint
                        if let reason = session.adoptionUnavailable(in: model) {
                            LabsHint(text: reason, symbol: "exclamationmark.triangle")
                        }
                        if !session.canRepeat(in: model), model.canEdit {
                            LabsHint(text: "原请求的区块或参考网页已不可用，无法按原参数重新生成。")
                        }
                        WebsiteAgentPreview(result: result)
                    } else if case .failed(let reason) = model.agentState {
                        failure(reason)
                    } else {
                        form
                    }
                }
                .padding(Labs.nodeInset)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            rule
            actions.padding(Labs.nodeInset)
        }
        .task { if model.agentModels.isEmpty { await model.loadAgentModels() } }
        .frame(maxWidth: Labs.sheetWidth * 0.68, maxHeight: Labs.settingsHeight)
        .background(Labs.paper, in: RoundedRectangle(cornerRadius: Labs.radiusL))
        .overlay { RoundedRectangle(cornerRadius: Labs.radiusL).strokeBorder(Labs.hairline, lineWidth: Labs.hairlineWidth).allowsHitTesting(false) }
        .shadow(color: Labs.black.opacity(0.09), radius: Labs.radiusL, y: Labs.radiusXS)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("AI 助手")
    }

    private var rule: some View { Labs.hairline.frame(height: Labs.hairlineWidth) }

    @ViewBuilder private var replacementHint: some View {
        if session.mode == .generate, !model.draft.blocks.isEmpty {
            LabsHint(text: "采用后将替换当前全部区块，可撤销。", symbol: "exclamationmark.triangle")
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: Labs.nodeInset) {
            if session.mode == .generate {
                WebsiteAgentTextArea(title: "网站简述", text: $session.brief, limit: WebsiteAgentLimits.brief, minimumLines: 4)
                replacementHint
            } else {
                VStack(alignment: .leading, spacing: Labs.radiusS) {
                    LabsSectionHeader("填写范围")
                    Picker("填写范围", selection: $session.scope) {
                        ForEach(WebsiteAgentSession.Scope.allCases, id: \.self) { scope in
                            Text(scope.title).tag(scope)
                        }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    if session.scope == .selected {
                        LabsHint(text: model.selectedBlock.map { "所选区块：\($0.name)" } ?? "请在画板上选中要填写的区块。")
                    }
                }
            }
            sources
            WebsiteAgentTextArea(title: "补充要求（可选）", text: $session.instructions,
                                 limit: WebsiteAgentLimits.instructions, minimumLines: 2)
            DisclosureGroup(isExpanded: $modelExpanded) {
                if !model.agentModels.isEmpty {
                    Picker("模型", selection: $model.agentModel) {
                        Text("pi 默认模型").tag("")
                        if !model.agentModel.isEmpty, !model.agentModels.contains(model.agentModel) {
                            Text(model.agentModel).tag(model.agentModel)
                        }
                        ForEach(model.agentModels, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .accessibilityLabel("选择模型")
                    .padding(.top, Labs.radiusS)
                }
                LabsTextField(placeholder: "留空使用 pi 默认模型", text: $model.agentModel, symbol: nil)
                    .accessibilityLabel("模型名称")
                    .padding(.top, Labs.radiusS)
                LabsHint(text: "默认模型不可用（例如登录已失效）时，请在这里改选一个可用模型；选择会被记住。")
                let name = model.agentModel.trimmingCharacters(in: .whitespacesAndNewlines)
                if !WebsiteAgentSession.validModelName(name) {
                    LabsHint(text: "模型名最多 \(WebsiteAgentLimits.model) 字，只允许英文字母、数字和 _ . : / -。",
                             symbol: "exclamationmark.circle")
                }
            } label: {
                Text("模型").font(Labs.bodyMedium).foregroundStyle(Labs.ink)
            }
        }
        .disabled(!model.canEdit || session.isSubmitting || model.agentState.isRunning)
    }

    private var sources: some View {
        let label = session.mode == .generate ? "参考网页（可选）" : "从采集的网页提取内容（可选）"
        return VStack(alignment: .leading, spacing: Labs.radiusS) {
            LabsSectionHeader(label)
            Picker(label, selection: $session.sourceID) {
                Text("不使用网页来源").tag(nil as String?)
                if let id = session.sourceID, !model.sources.contains(where: { $0.record.id == id }) {
                    Text("原参考网页已删除").tag(Optional(id))
                }
                ForEach(model.sources, id: \.record.id) { source in
                    Text(source.record.displayTitle).tag(Optional(source.record.id))
                }
            }
            .labelsHidden().font(Labs.caption)
            if model.sources.isEmpty, !session.allowsCapture {
                LabsHint(text: "还没有网页来源，可先在「参考」面板采集。")
            }
            if session.allowsCapture {
                DisclosureGroup {
                    WebsiteSourceCaptureForm(model: model, mode: .reference).padding(.top, Labs.radiusS)
                } label: {
                    Text("采集参考网页").font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                }
            }
        }
    }

    private func progress(_ task: WebsiteAgentTask) -> some View {
        let title: String = if case .generate = task { "Pi 正在生成…" } else { "Pi 正在填写…" }
        return LabsPanel(tinted: true, padding: Labs.nodeInset) {
            HStack(alignment: .top, spacing: Labs.radiusM) {
                ProgressView().controlSize(.small).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Labs.radiusS) {
                    Text(title).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        let seconds = session.startedAt.map { max(0, $0.duration(to: .now).components.seconds) } ?? 0
                        Text("已用 \(seconds) 秒").font(Labs.caption).monospacedDigit().foregroundStyle(Labs.muted)
                    }
                    LabsHint(text: "可继续编辑画布，结果不会自动写入草稿。")
                }
            }
        }
    }

    private func failure(_ reason: String) -> some View {
        LabsPanel(tinted: true, padding: Labs.nodeInset) {
            LabsSectionHeader("请求未完成")
            Text(reason).font(Labs.body).foregroundStyle(Labs.error).padding(.top, Labs.radiusS)
                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            if let guidance = WebsiteAgentSession.failureGuidance(for: reason) { LabsHint(text: guidance) }
            if !model.agentModels.isEmpty {
                VStack(alignment: .leading, spacing: Labs.radiusS) {
                    Text("改用其他模型后重试").font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                    Picker("模型", selection: $model.agentModel) {
                        Text("pi 默认模型").tag("")
                        if !model.agentModel.isEmpty, !model.agentModels.contains(model.agentModel) {
                            Text(model.agentModel).tag(model.agentModel)
                        }
                        ForEach(model.agentModels, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .accessibilityLabel("改用模型")
                }
                .padding(.top, Labs.radiusS)
            }
            if !session.canRepeat(in: model) {
                LabsHint(text: "无法重试原请求，可返回表单调整参数。")
            }
        }
    }

    private var actions: some View {
        HStack(spacing: Labs.radiusM) {
            if model.agentState.isRunning {
                LabsButton(title: "收起", kind: .quiet, action: session.hide)
                Spacer()
                LabsButton(title: session.mode.action, kind: .primary) {}.disabled(true)
                LabsButton(title: "取消") { session.cancel(in: model) }
            } else if model.agentSuggestion != nil {
                LabsButton(title: "放弃", kind: .quiet) { session.discard(in: model) }
                Spacer()
                LabsButton(title: "重新生成") { Task { await session.repeatRequest(in: model) } }
                    .disabled(!session.canRepeat(in: model))
                LabsButton(title: "采用", kind: .primary) { session.adopt(in: model) }
                    .disabled(session.adoptionUnavailable(in: model) != nil)
                    .help(session.adoptionUnavailable(in: model) ?? "应用建议，可撤销。")
            } else if case .failed = model.agentState {
                LabsButton(title: "返回表单", kind: .quiet) { session.editAfterFailure(in: model) }
                Spacer()
                LabsButton(title: "重试", kind: .primary) { Task { await session.repeatRequest(in: model) } }
                    .disabled(!session.canRepeat(in: model))
            } else {
                Spacer()
                LabsButton(title: session.mode.action, kind: .primary) { Task { await session.submit(in: model) } }
                    .disabled(session.submission(in: model) == nil)
            }
        }
    }
}

private struct WebsiteAgentTextArea: View {
    let title: String
    @Binding var text: String
    let limit: Int
    let minimumLines: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.radiusS) {
            LabsSectionHeader(title) {
                Text("\(text.count) / \(limit) 字").font(Labs.caption).monospacedDigit().foregroundStyle(Labs.muted)
            }
            TextEditor(text: Binding(get: { text }, set: { text = String($0.prefix(limit)) }))
                .font(Labs.body).foregroundStyle(Labs.ink).scrollContentBackground(.hidden)
                .padding(Labs.radiusXS)
                .frame(height: Labs.editorLineHeight * minimumLines + Labs.radiusM)
                .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusM))
                .accessibilityLabel(title)
        }
    }
}
