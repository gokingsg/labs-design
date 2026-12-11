import LabsWebsiteCore
import SwiftUI

/// 入口只决定初始表单；单个画布窗口共享同一个会话。
enum WebsiteAgentEntry: Equatable {
    case start, wireframe, content, reference(String)

    var title: String {
        switch self {
        case .start: "用 AI 生成"
        case .wireframe: "AI 生成白模"
        case .content: "AI 填写内容"
        case .reference: "用 AI 提取内容"
        }
    }
}

@MainActor @Observable
final class WebsiteAgentSession {
    enum Mode: Equatable {
        case generate, fill
        var title: String { self == .generate ? "生成白模与内容" : "填写内容" }
        var action: String { self == .generate ? "生成" : "填写" }
    }
    enum Scope: String, CaseIterable {
        case all, selected
        var title: String { self == .all ? "全部区块" : "当前所选区块" }
    }
    struct Submission: Equatable {
        let task: WebsiteAgentTask
        let instructions: String
        let sourceID: String?
        var modelName: String
    }

    private(set) var project: WebsiteProject?
    private(set) var mode: Mode = .generate
    private(set) var allowsCapture = false
    private(set) var isPresented = false
    private(set) var startedAt: ContinuousClock.Instant?
    private(set) var lastSubmission: Submission?
    private var submittedBlocks: [WebsiteBlock] = []
    var brief = ""
    var instructions = ""
    var scope: Scope = .all
    var sourceID: String?

    static func entryUnavailable(_ entry: WebsiteAgentEntry, in model: WebsiteCanvasModel) -> String? {
        if !model.canUseAgent { return "AI 助手未接入" }
        if let reason = WebsiteSourceFlow.editingUnavailable(model) { return reason }
        if model.agentState.isRunning { return "已有请求正在运行，可在页头查看进度。" }
        if model.agentSuggestion != nil { return "请先在页头查看并处理当前建议。" }
        if entry == .content, model.draft.blocks.isEmpty { return "请先添加区块。" }
        if case .reference(let id) = entry, !model.sources.contains(where: { $0.record.id == id }) {
            return "找不到这个参考网页。"
        }
        return nil
    }

    func entryUnavailable(_ entry: WebsiteAgentEntry, in model: WebsiteCanvasModel) -> String? {
        if let reason = Self.entryUnavailable(entry, in: model) { return reason }
        return isSubmitting ? "正在结束上一个 AI 请求，请稍候。" : nil
    }

    @discardableResult
    func open(_ entry: WebsiteAgentEntry, in model: WebsiteCanvasModel) -> Bool {
        guard entryUnavailable(entry, in: model) == nil else { return false }
        resetPresentation()
        project = model.project
        mode = .generate
        allowsCapture = entry == .start
        switch entry {
        case .content: mode = .fill
        case .reference(let id):
            mode = model.draft.blocks.isEmpty ? .generate : .fill
            sourceID = id
        case .start, .wireframe: break
        }
        model.clearAgentFailure()
        isPresented = true
        return true
    }

    func hide() { isPresented = false }

    /// 换项目时收起旧表单，但等旧请求结束后才允许发起新请求。
    func resetPresentation() {
        hide()
        project = nil
        brief = ""; instructions = ""; scope = .all; sourceID = nil
        lastSubmission = nil; submittedBlocks = []
    }

    func resume(in model: WebsiteCanvasModel) {
        if project != nil, project == model.project { isPresented = true }
    }

    func submission(in model: WebsiteCanvasModel) -> Submission? {
        guard canRequest(in: model), model.agentSuggestion == nil else { return nil }
        let task: WebsiteAgentTask
        switch mode {
        case .generate:
            let text = brief.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, brief.count <= WebsiteAgentLimits.brief else { return nil }
            task = .generate(brief: text)
        case .fill:
            guard !model.draft.blocks.isEmpty else { return nil }
            if scope == .selected {
                guard let selected = model.selectedBlock else { return nil }
                task = .fill(blocks: [selected.id])
            } else { task = .fill(blocks: []) }
        }
        let name = model.agentModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.validModelName(name), instructions.count <= WebsiteAgentLimits.instructions, hasSource(sourceID, in: model) else {
            return nil
        }
        return Submission(task: task, instructions: instructions.trimmingCharacters(in: .whitespacesAndNewlines),
                          sourceID: sourceID, modelName: name)
    }

    var isSubmitting: Bool { startedAt != nil }

    private func canRequest(in model: WebsiteCanvasModel) -> Bool {
        project != nil && project == model.project && model.canUseAgent && model.canEdit && !isSubmitting && !model.agentState.isRunning
    }

    func canRepeat(in model: WebsiteCanvasModel) -> Bool {
        guard canRequest(in: model), let lastSubmission, hasSource(lastSubmission.sourceID, in: model) else { return false }
        if case .fill(let ids) = lastSubmission.task {
            return !model.draft.blocks.isEmpty && ids.allSatisfy { model.block($0) != nil }
        }
        return true
    }

    func submit(in model: WebsiteCanvasModel) async {
        guard let input = submission(in: model) else { return }
        await run(input, in: model)
    }

    func repeatRequest(in model: WebsiteCanvasModel) async {
        guard canRepeat(in: model), var input = lastSubmission else { return }
        // 失败后用户可能改选了模型（例如默认模型登录失效），重试时用当前所选模型。
        let name = model.agentModel.trimmingCharacters(in: .whitespacesAndNewlines)
        if Self.validModelName(name) { input.modelName = name }
        await run(input, in: model)
    }

    private func run(_ input: Submission, in model: WebsiteCanvasModel) async {
        startedAt = .now
        defer { startedAt = nil }
        lastSubmission = input
        submittedBlocks = model.draft.blocks
        model.clearAgentFailure()
        model.discardAgentSuggestion()
        model.agentModel = input.modelName
        await model.askAgent(input.task, instructions: input.instructions, sourceID: input.sourceID)
    }

    func cancel(in model: WebsiteCanvasModel) {
        if project == model.project, model.agentState.isRunning { model.cancelAgent() }
    }

    func editAfterFailure(in model: WebsiteCanvasModel) {
        if project == model.project { model.clearAgentFailure() }
    }

    func adoptionUnavailable(in model: WebsiteCanvasModel) -> String? {
        guard project == model.project, let result = model.agentSuggestion else { return "没有可采用的建议。" }
        if let reason = WebsiteSourceFlow.editingUnavailable(model) { return reason }
        if case .fill = result.task, model.draft.blocks != submittedBlocks {
            return "运行后区块已有改动。请重新生成建议，避免覆盖编辑。"
        }
        if !result.pendingImages.isEmpty, !hasSource(lastSubmission?.sourceID, in: model) {
            return "参考网页已删除，无法采用其中的图片。请放弃建议并重新选择来源。"
        }
        return nil
    }

    @discardableResult
    func adopt(in model: WebsiteCanvasModel) -> Bool {
        guard adoptionUnavailable(in: model) == nil, let result = model.agentSuggestion,
              model.applyAgentSuggestion() else { return false }
        if case .fill = result.task { model.stage = .content }
        resetPresentation()
        return true
    }

    func discard(in model: WebsiteCanvasModel) {
        if project == model.project { model.discardAgentSuggestion() }
    }

    private func hasSource(_ id: String?, in model: WebsiteCanvasModel) -> Bool {
        id == nil || model.sources.contains { $0.record.id == id }
    }

    static func validModelName(_ text: String) -> Bool {
        text.count <= WebsiteAgentLimits.model && text.utf8.allSatisfy { byte in
            (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte) || [45, 46, 47, 58, 95].contains(byte)
        }
    }

    /// 当前契约只暴露中文原因；限定到 Pi 相关的安装/登录错误，不误报「找不到参考网页」。
    static func failureGuidance(for reason: String) -> String? {
        let normalized = reason.lowercased()
        let piSetupSignals = ["找不到", "未找到", "没有找到", "安装", "未登录", "请先登录", "需要登录",
                              "登录已失效", "登录失效", "登录过期", "没有可用模型", "无可用模型"]
        guard normalized.contains("pi"), piSetupSignals.contains(where: normalized.contains) else { return nil }
        return "请在终端安装并登录 pi 后重试"
    }
}
