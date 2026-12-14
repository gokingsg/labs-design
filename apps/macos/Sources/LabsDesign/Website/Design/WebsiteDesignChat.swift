import Foundation
import LabsWebsiteCore
import SwiftUI

@MainActor final class WebsiteDesignChat: ObservableObject {
    struct Message: Identifiable {
        let id = UUID()
        let user: Bool
        let text: String
        var note: String = ""
    }
    struct Removal: Identifiable {
        let id = UUID()
        let base: WebsiteDraft
        let next: WebsiteDraft
        let names: [String]
        let answer: String
    }

    @Published var input = ""
    @Published var local = false
    @Published private(set) var messages: [Message] = []
    @Published private(set) var running = false
    @Published private(set) var failure: String?
    @Published private(set) var pending: Removal?
    private var task: Task<Void, Never>?
    private var token = UUID()
    private var last: WebsiteDraft?
    private var lastQuestion = ""
    private var lastScope: String?

    func send(_ model: WebsiteCanvasModel) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !running, pending == nil, model.canEdit, model.stage == .design,
              let project = model.project else { return }
        guard model.agentSuggestion == nil else { failure = "请先采用或放弃当前 AI 助手的建议。"; return }
        guard text.count <= 4000 else { failure = "请将要求精简到 4000 字以内。"; return }
        let scope = local ? model.selectedBlock?.id : nil
        guard !local || scope != nil else { failure = "请先在预览中点选区块。"; return }
        let base = model.draft
        let history = messages.suffix(10).map { ($0.user ? "用户：" : "Pi：") + String($0.text.prefix(800)) }
        let request = UUID()
        token = request
        model.beginChatEdit()
        input = ""
        lastQuestion = text
        lastScope = scope
        failure = nil
        running = true
        messages.append(.init(user: true, text: text, note: local ? model.selectedBlock?.name ?? "" : "整页"))
        task = Task { [weak self, weak model] in
            guard let self, let model else { return }
            defer { if token == request { running = false; task = nil } }
            do {
                let prompt = try await Task.detached(priority: .userInitiated) {
                    try WebsiteChatEdit.prompt(draft: base, project: project, scope: scope, history: history, instruction: text)
                }.value
                try Task.checkCancellation()
                let reply = try await model.designReply(prompt)
                try Task.checkCancellation()
                let (answer, next) = try await Task.detached(priority: .userInitiated) {
                    let edit = try WebsiteChatEdit.decode(reply.text)
                    return (edit.message, try edit.applying(to: base, scope: scope))
                }.value
                guard !Task.isCancelled, token == request, model.project == project, model.stage == .design else { return }
                guard base == model.draft, model.canEdit else { throw Self.stale }
                let removed = base.blocks.filter { block in !next.blocks.contains { $0.id == block.id } }.map(\.name)
                if !removed.isEmpty {
                    pending = Removal(base: base, next: next, names: removed, answer: answer)
                } else if next == base {
                    messages.append(.init(user: false, text: answer, note: "页面未改动"))
                } else {
                    try adopt(next, from: base, answer: answer, model: model)
                }
            } catch {
                if token == request && !Task.isCancelled { failure = error.localizedDescription }
            }
        }
    }

    private static let stale = WebsiteError("页面已变化或正在保存。请按最新页面重试。")

    private func adopt(_ next: WebsiteDraft, from base: WebsiteDraft, answer: String, model: WebsiteCanvasModel) throws {
        guard !model.contentEdits.conflicts(with: next) else {
            throw WebsiteError("这次修改涉及正在编辑的字段，已保留你的输入。")
        }
        guard model.commitChatEdit(next, from: base) else { throw Self.stale }
        last = model.draft
        var changes: [String] = []
        if base.style != next.style { changes.append("风格") }
        let old = base.appearance, new = next.appearance
        if old?.titleSize != new?.titleSize, let size = new?.titleSize { changes.append("主标题 \(size) px") }
        if old?.bodySize != new?.bodySize, let size = new?.bodySize { changes.append("正文 \(size) px") }
        if old?.accent != new?.accent, let color = new?.accent { changes.append("强调色 \(color)") }
        if old?.spacing != new?.spacing { changes.append("间距") }
        if old?.serif != new?.serif { changes.append("字体") }
        if base.blocks.map(\.id) != next.blocks.map(\.id) { changes.append("区块结构") }
        if next.blocks.contains(where: { block in base.blocks.contains { $0.id == block.id && $0.layout != block.layout } }) {
            changes.append("布局")
        }
        if next.blocks.contains(where: { block in base.blocks.contains { $0.id == block.id && $0.elements != block.elements } }) {
            changes.append("内容")
        }
        messages.append(.init(user: false, text: answer, note: (["已更新"] + changes).joined(separator: " · ")))
    }

    func confirm(_ model: WebsiteCanvasModel) {
        guard let pending else { return }
        self.pending = nil
        do { try adopt(pending.next, from: pending.base, answer: pending.answer, model: model) }
        catch { failure = error.localizedDescription }
    }

    func canUndo(_ model: WebsiteCanvasModel) -> Bool {
        !running && pending == nil && model.canEdit && model.canUndo && last == model.draft
    }

    func undo(_ model: WebsiteCanvasModel) {
        guard canUndo(model) else { return }
        model.undo()
        last = nil
        messages.append(.init(user: false, text: "已撤销上一次对话修改。"))
    }

    func retry(_ model: WebsiteCanvasModel) {
        guard input.isEmpty, !lastQuestion.isEmpty else { return }
        input = lastQuestion
        guard local == (lastScope != nil), !local || model.selectedBlock?.id == lastScope else {
            failure = "修改范围已变化，请确认后重新发送。"
            return
        }
        send(model)
    }

    func cancel() {
        token = UUID()
        task?.cancel()
        task = nil
        if running || pending != nil { messages.append(.init(user: false, text: "已取消，页面未改动。")) }
        running = false
        pending = nil
    }

    func reset() {
        cancel()
        messages = []
        last = nil
        failure = nil
        input = ""
        lastQuestion = ""
        local = false
    }
}
