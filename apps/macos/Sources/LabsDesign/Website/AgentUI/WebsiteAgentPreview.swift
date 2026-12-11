import LabsWebsiteCore
import SwiftUI

struct WebsiteAgentPreview: View {
    let result: WebsiteAgentResult

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.nodeInset) {
            LabsSectionHeader("建议预览", subtitle: "采用前不会修改草稿。")
            Text("模型 · \(result.model)").font(Labs.caption).foregroundStyle(Labs.muted)
                .textSelection(.enabled)
            switch result.task {
            case .generate:
                ForEach(Array(result.blocks.enumerated()), id: \.element.id) { index, block in
                    generatedBlock(block, number: index + 1)
                }
            case .fill:
                let groups = Dictionary(grouping: result.changes, by: \.block)
                if result.changes.isEmpty { LabsHint(text: "没有文字改动。") }
                ForEach(result.blocks.filter { groups[$0.id] != nil }) { block in
                    changeGroup(block, changes: groups[block.id] ?? [])
                }
            }
            if !result.notes.isEmpty {
                VStack(alignment: .leading, spacing: Labs.radiusS) {
                    LabsSectionHeader("说明")
                    ForEach(Array(result.notes.enumerated()), id: \.offset) { _, note in
                        LabsHint(text: note).textSelection(.enabled)
                    }
                }
            }
        }
    }

    private func generatedBlock(_ block: WebsiteBlock, number: Int) -> some View {
        let heading = block.elements.first { $0.kind == .heading && !$0.text.isEmpty }?.text ?? "无标题文字"
        let template = BlockPresets.preset(block.preset)?.name ?? "未知模板"
        let count = Self.imageCount(in: block, pending: result.pendingImages)
        return LabsPanel(tinted: true, padding: Labs.nodeInset) {
            VStack(alignment: .leading, spacing: Labs.radiusS) {
                LabsSectionHeader("\(number). \(block.name)", subtitle: "模板：\(template) · 图片 \(count) 张")
                Text(heading).font(Labs.body).foregroundStyle(Labs.ink).lineLimit(2)
            }
        }
    }

    static func imageCount(in block: WebsiteBlock, pending: [String: String]) -> Int {
        block.elements.reduce(0) { count, element in
            let path = "\(block.id)/\(element.id)"
            let elementCount = element.kind == .image && (element.asset != nil || pending[path] != nil) ? 1 : 0
            let itemCount = element.items.filter { $0.asset != nil || pending["\(path)/\($0.id)"] != nil }.count
            return count + elementCount + itemCount
        }
    }

    private func changeGroup(_ block: WebsiteBlock, changes: [WebsiteAgentChange]) -> some View {
        LabsPanel(tinted: true, padding: Labs.nodeInset) {
            VStack(alignment: .leading, spacing: Labs.radiusM) {
                LabsSectionHeader(block.name, subtitle: "\(changes.count) 项改动")
                ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                    Labs.hairline.frame(height: Labs.hairlineWidth)
                    WebsiteAgentChangeRow(change: change, field: Self.fieldLabel(change, in: block))
                }
            }
        }
    }

    static func fieldLabel(_ change: WebsiteAgentChange, in block: WebsiteBlock) -> String {
        let field: String = switch change.field {
        case "text": "文字"
        case "href": "链接"
        case "title": "标题"
        case "meta": "附注"
        case "alt": "替代文字"
        case "name": "区块名称"
        default: "内容"
        }
        guard let index = block.elements.firstIndex(where: { $0.id == change.element }) else { return field }
        let element = block.elements[index]
        let prefix = "第 \(index + 1) 个元素 · \(element.kind.title)"
        if let item = element.items.firstIndex(where: { $0.id == change.item }) {
            return "\(prefix) · 第 \(item + 1) 项 · \(field)"
        }
        return "\(prefix) · \(field)"
    }
}

private struct WebsiteAgentChangeRow: View {
    let change: WebsiteAgentChange
    let field: String
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.radiusS) {
            Text(field).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
            value(change.before, prefix: "原文", color: Labs.muted)
            value(change.after, prefix: "→ 新文", color: Labs.ink)
            if needsExpansion(change.before) || needsExpansion(change.after) {
                LabsButton(title: expanded ? "收起全文" : "展开全文", kind: .quiet) { expanded.toggle() }
                    .accessibilityHint(field)
            }
        }
        .textSelection(.enabled)
    }

    private func needsExpansion(_ text: String) -> Bool {
        text.count > 72 || text.contains(where: \.isNewline)
    }

    private func value(_ text: String, prefix: String, color: Color) -> some View {
        let collapsed = String(text.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(72))
        return HStack(alignment: .firstTextBaseline, spacing: Labs.radiusS) {
            Text(prefix).font(Labs.caption).foregroundStyle(Labs.muted)
                .frame(width: Labs.listRowHeight, alignment: .leading)
            Text(text.isEmpty ? "（空）" : expanded || !needsExpansion(text) ? text : collapsed + "…")
                .font(Labs.body).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
        }
    }
}
