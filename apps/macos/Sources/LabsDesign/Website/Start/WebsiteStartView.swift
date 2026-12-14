import LabsWebsiteCore
import SwiftUI

/// 集成方挂在空草稿的画板区域；有区块时不覆盖画板。
@MainActor
struct WebsiteStartView: View {
    @ObservedObject var model: WebsiteCanvasModel
    @State private var dropHover: WebsiteBoardDropRegion.Hover?

    static func isVisible(for model: WebsiteCanvasModel) -> Bool {
        model.project != nil && model.stage == .wireframe && model.draft.blocks.isEmpty
    }

    var body: some View {
        if Self.isVisible(for: model) {
            ViewThatFits(in: .vertical) {
                card
                ScrollView { card }.defaultScrollAnchor(.top)
            }
            .padding(Labs.gridGap)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .modifier(WebsiteBoardDrop(model: model, region: .end, hover: $dropHover))
            .overlay(alignment: .top) {
                if dropHover != nil, model.canEdit {
                    WebsiteBoardInsertionIndicator(zoom: 1).padding(Labs.pagePadding)
                }
            }
            .onChange(of: model.project) { dropHover = nil }
            .onChange(of: model.canEdit) { dropHover = nil }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: Labs.gridGap) {
            VStack(alignment: .leading, spacing: Labs.radiusS) {
                Label("开始搭建网站", systemImage: "rectangle.dashed")
                    .font(Labs.pageTitle).foregroundStyle(Labs.ink).accessibilityAddTraits(.isHeader)
                Text("选择一个起点。之后仍可在画板上调整区块与内容。")
                    .font(Labs.caption).foregroundStyle(Labs.muted).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: Labs.radiusS) {
                Label("从网页开始", systemImage: "globe").font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                Text(model.canInferWireframe ? "采集网页的结构和素材，生成并填好文案的白模初稿。" :
                        "采集网页素材；白模推断不可用时，网页会先保存到「参考」。")
                    .font(Labs.caption).foregroundStyle(Labs.muted).fixedSize(horizontal: false, vertical: true)
                WebsiteSourceCaptureForm(model: model, mode: .start)
            }
            .modifier(WebsiteDrawerRow())
            HStack(spacing: Labs.radiusM) {
                Text(model.canUseAgent ? "用一句简述生成白模和网站文案。" : "AI 助手未接入")
                    .font(Labs.caption).foregroundStyle(Labs.muted)
                Spacer(minLength: 0)
                WebsiteAgentEntryButton(model: model, entry: .start).fixedSize()
            }
            .modifier(WebsiteDrawerRow())
            VStack(alignment: .leading, spacing: Labs.radiusL) {
                entry("使用基础白模", detail: "添加导航、首屏等常用区块。", symbol: "rectangle.stack") {
                    WebsiteSourceFlow.startBasic(model)
                }
                entry("活动报名页", detail: "活动介绍、议程、问答与报名入口。", symbol: "calendar") { start(.event) }
                entry("作品展示页", detail: "精选作品、创作过程与联系入口。", symbol: "photo.on.rectangle") { start(.portfolio) }
                entry("从空白开始", detail: "在模块抽屉中挑选第一个区块。", symbol: "square.grid.2x2") {
                    WebsiteSourceFlow.startBlank(model)
                }
            }
            .disabled(!model.canEdit || model.sourceState.isRunning)
        }
        .padding(Labs.pagePadding)
        .frame(maxWidth: Labs.canvasPanelWidth + Labs.canvasRailWidth * 2, alignment: .leading)
        .background(Labs.paper, in: RoundedRectangle(cornerRadius: Labs.radiusL))
        .overlay { RoundedRectangle(cornerRadius: Labs.radiusL).strokeBorder(Labs.hairline, lineWidth: Labs.hairlineWidth) }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func start(_ starter: WebsiteStarter) {
        guard Self.isVisible(for: model), model.canEdit, !model.sourceState.isRunning else { return }
        var ids = WebsiteIDGenerator.random
        model.apply(.replaceBlocks(starter.blocks(ids: &ids)))
    }

    private func entry(_ title: String, detail: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Labs.radiusM) {
                Image(systemName: symbol).font(Labs.body).foregroundStyle(Labs.muted)
                VStack(alignment: .leading, spacing: Labs.radiusXS) {
                    Text(title).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                    Text(detail).font(Labs.caption).foregroundStyle(Labs.muted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.right").font(Labs.caption).foregroundStyle(Labs.muted)
            }
            .modifier(WebsiteDrawerRow())
        }
        .buttonStyle(LabsPlainPressStyle())
        .accessibilityLabel(title)
        .accessibilityHint(detail)
    }
}
