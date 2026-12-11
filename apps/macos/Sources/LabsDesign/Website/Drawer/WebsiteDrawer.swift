import SwiftUI

/// 在画板区域的左上角用 overlay 挂载；下方画板仅为固定图标栏预留宽度。
@MainActor
struct WebsiteDrawer: View {
    @ObservedObject var model: WebsiteCanvasModel
    @StateObject private var archiveActions = WebsiteArchiveActions()
    @State private var sourceID: String?
    @State private var assetPage: WebsiteAssetsPanel.Page = .text
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if !model.drawerPanels.isEmpty { drawer }
        }
        .onChange(of: model.project) { sourceID = nil; assetPage = .text }
        .onChange(of: model.sources.map(\.record.id)) { _, ids in
            if let sourceID, !ids.contains(sourceID) { self.sourceID = nil }
        }
    }

    private var drawer: some View {
        HStack(spacing: 0) {
            rail
            Rectangle().fill(Labs.hairline).frame(width: Labs.hairlineWidth)
            if let panel = model.drawer, model.drawerPanels.contains(panel) {
                panelBody(panel)
                    .id(model.project?.root)
                    .frame(width: Labs.canvasPanelWidth)
                    .background(Labs.paper)
                    .overlay(alignment: .trailing) { Rectangle().fill(Labs.hairline).frame(width: Labs.hairlineWidth) }
                    .onExitCommand { toggle(nil) }
                    .transition(.move(edge: .leading))
            }
        }
        .clipped()
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WebsiteCanvasDragSession.coordinateSpace)) } action: {
            model.canvasDrag.drawer = $0
        }
        .onDisappear { model.canvasDrag.drawer = .null }
    }

    // 样式沿用专业画布 Graph/Panels/CanvasSidebar.swift 的图标栏。
    private var rail: some View {
        VStack(spacing: Labs.radiusXS) {
            ForEach(model.drawerPanels) { panel in railItem(panel) }
            Spacer(minLength: 0)
        }
        .padding(.vertical, Labs.radiusM)
        .frame(width: Labs.canvasRailWidth)
        .frame(maxHeight: .infinity)
        .background(Labs.sidebar)
        .zIndex(1)
    }

    private func railItem(_ panel: WebsiteCanvasModel.DrawerPanel) -> some View {
        let selected = model.drawer == panel
        let highlighted = selected
        return Button { toggle(selected ? nil : panel) } label: {
            VStack(spacing: Labs.radiusXS) {
                Image(systemName: panel.symbol).font(Labs.canvasRailIcon).foregroundStyle(highlighted ? Labs.link : Labs.ink)
                Text(panel.title).font(Labs.micro).foregroundStyle(highlighted ? Labs.link : Labs.muted)
            }
            .frame(width: Labs.canvasRailItemWidth).padding(.vertical, Labs.radiusS)
            .background(highlighted ? Labs.accentSoft : Labs.clear, in: RoundedRectangle(cornerRadius: Labs.radiusM))
            .contentShape(Rectangle())
        }
        .buttonStyle(LabsPlainPressStyle())
        .help(selected ? "收起\(panel.title)" : panel.title)
        .accessibilityLabel(panel.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func toggle(_ panel: WebsiteCanvasModel.DrawerPanel?) {
        guard (model.drawer == nil) != (panel == nil), !reduceMotion else { model.drawer = panel; return }
        withAnimation(.easeOut(duration: Labs.canvasPanelSlide)) { model.drawer = panel }
    }

    @ViewBuilder private func panelBody(_ panel: WebsiteCanvasModel.DrawerPanel) -> some View {
        switch panel {
        case .blocks: WebsiteBlocksPanel(model: model)
        case .assets: WebsiteAssetsPanel(model: model, actions: archiveActions, sourceID: $sourceID, page: $assetPage)
        case .references:
            WebsiteReferencesPanel(model: model) { id in
                sourceID = id
                WebsiteSourceFlow.showAssets(model)
            }
        case .styles: WebsiteStylesPanel(model: model)
        }
    }
}

struct WebsiteDrawerPanel<Header: View, Content: View>: View {
    let title: String
    @ViewBuilder var header: () -> Header
    @ViewBuilder var content: () -> Content
    private let inset = Labs.radiusL + Labs.radiusXS

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Labs.radiusM) {
                Text(title).font(Labs.title).foregroundStyle(Labs.ink).accessibilityAddTraits(.isHeader)
                header()
            }
            .padding(inset)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Labs.radiusM) { content() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, inset).padding(.bottom, Labs.gridGap)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct WebsiteDrawerHeading: View {
    let title: String
    var body: some View {
        Text(title).font(Labs.groupLabel).foregroundStyle(Labs.muted)
            .padding(.top, Labs.radiusS).accessibilityAddTraits(.isHeader)
    }
}

struct WebsiteDrawerRow: ViewModifier {
    var selected = false
    func body(content: Content) -> some View {
        content.padding(Labs.radiusM)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Labs.accentSoft : Labs.subtle, in: RoundedRectangle(cornerRadius: Labs.radiusM))
            .overlay { RoundedRectangle(cornerRadius: Labs.radiusM).strokeBorder(selected ? Labs.link : Labs.hairline, lineWidth: Labs.hairlineWidth) }
            .contentShape(Rectangle())
    }
}
