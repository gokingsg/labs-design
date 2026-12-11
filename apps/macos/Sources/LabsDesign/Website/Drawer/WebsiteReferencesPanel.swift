import LabsWebsiteCore
import SwiftUI

@MainActor
struct WebsiteReferencesPanel: View {
    @ObservedObject var model: WebsiteCanvasModel
    let viewAssets: (String) -> Void
    @State private var replacement: WebsiteSourceReplacement?
    @State private var deletion: Deletion?

    private struct Deletion {
        let source: WebsiteSourceRecord
        let project: WebsiteProject?
    }

    var body: some View {
        WebsiteDrawerPanel(title: "参考") {
            WebsiteSourceCaptureForm(model: model, mode: .reference)
        } content: {
            if model.sources.isEmpty, !model.sourceState.isRunning, model.project != nil {
                LabsHint(text: "还没有网页来源。采集后可在这里生成白模初稿，或查看网页素材。", symbol: "globe")
            }
            ForEach(model.sources, id: \.record.id) { source in
                card(source)
            }
        }
        .alert("生成白模初稿", isPresented: Binding(get: { replacement != nil }, set: { if !$0 { replacement = nil } }),
               presenting: replacement) { request in
            Button("取消", role: .cancel) {}
            Button("替换区块", role: .destructive) { request.confirm(in: model) }
        } message: { request in
            Text(request.message)
        }
        .alert("删除网页来源？", isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }),
               presenting: deletion) { request in
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                guard model.project == request.project, model.canEdit else { return }
                model.deleteSource(request.source.id)
            }
        } message: { request in
            Text("「\(request.source.displayTitle)」将移到废纸篓。已存入项目素材的图片不受影响。")
        }
    }

    private func card(_ source: WebsiteSource) -> some View {
        let record = source.record
        let counts = record.counts
        return VStack(alignment: .leading, spacing: Labs.radiusS) {
            WebsiteThumbnail(url: source.thumbnail, fingerprint: record.id, pixels: 400)
                .frame(height: Labs.canvasTileHeight)
                .clipShape(RoundedRectangle(cornerRadius: Labs.radiusS))
            Text(record.displayTitle).font(Labs.bodyMedium).foregroundStyle(Labs.ink).lineLimit(2)
            Text(record.host).lineLimit(1).truncationMode(.middle).help(record.finalURL.isEmpty ? record.url : record.finalURL)
            Text(record.capturedAt.formatted(.relative(presentation: .named, unitsStyle: .wide)
                .locale(Locale(identifier: "zh_CN"))))
            Text("文案 \(counts.texts) · 图标 \(counts.icons) · 图片 \(counts.images) · 配色 \(counts.colors)")
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(record.warnings.enumerated()), id: \.offset) { _, warning in
                Label(warning, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Labs.warning).fixedSize(horizontal: false, vertical: true)
            }
            LabsButton(title: "生成白模初稿", symbol: "rectangle.stack") {
                replacement = WebsiteSourceReplacement.request(record.id, in: model)
            }
            .disabled(!model.canInferWireframe)
            .help(model.canInferWireframe ? "按网页结构生成区块并填入文案。" :
                    WebsiteSourceFlow.editingUnavailable(model) ?? "白模初稿推断尚未接入。")
            WebsiteAgentEntryButton(model: model, entry: .reference(record.id))
            HStack(spacing: Labs.radiusS) {
                LabsButton(title: "查看素材") { viewAssets(record.id) }
                Spacer(minLength: 0)
                LabsButton(title: "删除", symbol: "trash") { deletion = .init(source: record, project: model.project) }
                    .disabled(!model.canEdit)
            }
        }
        .font(Labs.caption).foregroundStyle(Labs.muted)
        .modifier(WebsiteDrawerRow())
    }
}

extension WebsiteSourceRecord {
    var displayTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? host : title }
}

/// 确认只适用于打开弹窗时看到的项目和区块，避免覆盖之后的编辑。
@MainActor
struct WebsiteSourceReplacement {
    private let sourceID: String
    private let project: WebsiteProject?
    private let blocks: [WebsiteBlock]

    var message: String { "替换当前 \(blocks.count) 个区块？可以撤销。" }

    static func request(_ sourceID: String, in model: WebsiteCanvasModel) -> Self? {
        guard model.canInferWireframe, model.source(sourceID) != nil else { return nil }
        if model.draft.blocks.isEmpty {
            model.startFromSource(sourceID)
            return nil
        }
        return Self(sourceID: sourceID, project: model.project, blocks: model.draft.blocks)
    }

    @discardableResult
    func confirm(in model: WebsiteCanvasModel) -> Bool {
        guard model.project == project, model.draft.blocks == blocks, model.canInferWireframe,
              model.source(sourceID) != nil else { return false }
        return model.startFromSource(sourceID)
    }
}
