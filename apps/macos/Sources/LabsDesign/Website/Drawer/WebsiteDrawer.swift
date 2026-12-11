import SwiftUI

/// 在画板区域的左上角用 overlay 挂载；下方画板仅为固定图标栏预留宽度。
@MainActor
struct WebsiteDrawer: View {
    @ObservedObject var model: WebsiteCanvasModel
    @StateObject private var archiveActions = WebsiteArchiveActions()
    @State private var outlineHover = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            rail
            Rectangle().fill(Labs.hairline).frame(width: Labs.hairlineWidth)
            if let panel = model.drawer {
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
    }

    // 样式沿用专业画布 Graph/Panels/CanvasSidebar.swift 的图标栏。
    private var rail: some View {
        VStack(spacing: Labs.radiusXS) {
            ForEach(WebsiteCanvasModel.DrawerPanel.allCases) { panel in
                if panel == .outline, model.canEdit {
                    railItem(panel)
                        .onDrop(of: [WebsiteDrawerDrag.preset], isTargeted: $outlineHover) { _ in false }
                        .task(id: outlineHover) {
                            // 模板从同一抽屉拖出时，停在大纲图标即可展开，再移到具体插入位。
                            guard outlineHover, model.drawer != .outline else { return }
                            try? await Task.sleep(for: .milliseconds(350))
                            guard !Task.isCancelled, outlineHover, model.canEdit else { return }
                            toggle(.outline)
                        }
                } else { railItem(panel) }
            }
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
        let highlighted = selected || (panel == .outline && outlineHover)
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
        case .outline: WebsiteOutlinePanel(model: model)
        case .blocks: WebsiteBlocksPanel(model: model)
        case .assets: WebsiteAssetsPanel(model: model, actions: archiveActions)
        case .references: WebsiteReferencesPanel(model: model, actions: archiveActions)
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
