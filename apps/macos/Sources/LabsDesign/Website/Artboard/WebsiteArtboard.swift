import SwiftUI
import LabsWebsiteCore
import UniformTypeIdentifiers

@MainActor
struct WebsiteArtboard: View {
    @ObservedObject var model: WebsiteCanvasModel
    var highlightedGap: Int? = nil

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                toolbar(available: geometry.size.width)
                ScrollViewReader { scroll in
                    ScrollView([.horizontal, .vertical]) {
                        WebsiteScaledBoard(width: CGFloat(model.viewport), zoom: model.zoom) {
                            page.scaleEffect(model.zoom, anchor: .topLeading)
                        }
                        .padding(Labs.pagePadding)
                        .frame(minWidth: geometry.size.width, alignment: .top)
                    }
                    .onChange(of: model.selection.block) { _, id in
                        if let id { scroll.scrollTo(id) }
                    }
                }
                .background(Labs.wash)
            }
        }
    }

    private func fitting(_ available: CGFloat, viewport: Int) -> Double {
        min(1, max(0.15, (available - 2 * Labs.pagePadding) / CGFloat(viewport)))
    }

    private func toolbar(available: CGFloat) -> some View {
        let viewport = Binding(get: { model.viewport }, set: {
            model.viewport = $0
            model.zoom = fitting(available, viewport: $0)
        })
        return ViewThatFits(in: .horizontal) {
            HStack { widths(viewport); Spacer(minLength: Labs.radiusM); zoomControls(available) }
            VStack(alignment: .leading, spacing: Labs.radiusXS) { widths(viewport); zoomControls(available) }
        }
        .padding(.horizontal, Labs.nodeInset).padding(.vertical, Labs.radiusM)
        .frame(maxWidth: .infinity, minHeight: Labs.listRowHeight, alignment: .leading)
        .background(Labs.paper)
        .overlay(alignment: .bottom) { Labs.hairline.frame(height: Labs.hairlineWidth) }
    }

    private func widths(_ viewport: Binding<Int>) -> some View {
        LabsSegmented(items: WebsiteWidths.all, label: { $0 == WebsiteWidths.desktop ? "桌面 1440" : "移动 375" }, selection: viewport)
            .fixedSize().accessibilityLabel("画板宽度")
    }

    private func zoomControls(_ available: CGFloat) -> some View {
        HStack(spacing: Labs.radiusXS) {
            LabsButton(title: "", symbol: "minus", kind: .icon) { model.zoom = max(0.15, model.zoom - 0.1) }
                .accessibilityLabel("缩小").help("缩小").disabled(model.zoom <= 0.15)
            Text(model.zoom.formatted(.percent.precision(.fractionLength(0)))).font(Labs.caption)
                .foregroundStyle(Labs.muted).monospacedDigit().fixedSize()
            LabsButton(title: "", symbol: "plus", kind: .icon) { model.zoom = min(2, model.zoom + 0.1) }
                .accessibilityLabel("放大").help("放大").disabled(model.zoom >= 2)
            LabsButton(title: "适应窗口") { model.zoom = fitting(available, viewport: model.viewport) }
        }.fixedSize()
    }

    private var page: some View {
        VStack(spacing: 0) {
            if model.draft.blocks.isEmpty {
                LabsEmpty(symbol: "square.grid.2x2", title: "画板还没有区块", detail: "拖入模板，或在检查器使用基础白模。")
            }
            WebsiteBoardGap(model: model, index: 0, preview: highlightedGap == 0)
            ForEach(Array(model.draft.blocks.enumerated()), id: \.element.id) { index, block in
                WebsiteBoardBlock(model: model, block: block).id(block.id)
                WebsiteBoardGap(model: model, index: index + 1, preview: highlightedGap == index + 1)
            }
        }.frame(width: CGFloat(model.viewport))
    }
}

private struct WebsiteBoardGap: View {
    @ObservedObject var model: WebsiteCanvasModel
    let index: Int
    let preview: Bool
    @State private var targeted = false

    var body: some View {
        let active = targeted || preview
        let height = Labs.controlHeight / model.zoom
        if model.stage == .wireframe {
            ZStack {
                Rectangle().fill(active ? Labs.accentSoft : Labs.clear)
                if active {
                    Capsule().fill(Labs.link).frame(height: 2 / model.zoom)
                    Text("松开插入到这里").font(Labs.caption).foregroundStyle(Labs.link)
                        .padding(.horizontal, Labs.radiusM).padding(.vertical, Labs.radiusXS)
                        .background(Labs.paper, in: Capsule()).scaleEffect(1 / model.zoom)
                }
            }
            .frame(height: active || model.draft.blocks.isEmpty ? height : height / 2)
            .contentShape(Rectangle())
            .onTapGesture { model.select(block: nil) }
            .onDrop(of: [WebsiteCanvasDrag.block, .plainText],
                    delegate: WebsiteGapDrop(model: model, index: index, targeted: $targeted))
        } else {
            Labs.clear.frame(height: height / 2).contentShape(Rectangle()).onTapGesture { model.select(block: nil) }
        }
    }
}

private struct WebsiteGapDrop: DropDelegate {
    let model: WebsiteCanvasModel
    let index: Int
    @Binding var targeted: Bool

    func validateDrop(info: DropInfo) -> Bool { model.canEdit && model.stage == .wireframe }
    func dropEntered(info: DropInfo) { targeted = validateDrop(info: info) }
    func dropExited(info: DropInfo) { targeted = false }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: info.hasItemsConforming(to: [WebsiteCanvasDrag.block]) ? .move : .copy)
    }
    func performDrop(info: DropInfo) -> Bool {
        targeted = false
        guard validateDrop(info: info) else { return false }
        let type = info.hasItemsConforming(to: [WebsiteCanvasDrag.block]) ? WebsiteCanvasDrag.block : .plainText
        return WebsiteCanvasDrag.receive(info.itemProviders(for: [type]), type: type, model: model) { value in
            if type == WebsiteCanvasDrag.block { WebsiteCanvasDrop.moveBlock(value, toGap: index, model: model) }
            else { WebsiteCanvasDrop.apply(value, to: .gap(index), model: model) }
        }
    }
}

@MainActor
struct WebsiteBoardBlock: View {
    @ObservedObject var model: WebsiteCanvasModel
    let block: WebsiteBlock
    @State private var hovering = false
    @State private var targeted = false

    private var geometry: WebsiteBoardLayout { .init(layout: block.layout, viewport: model.viewport, style: model.style) }
    private var selected: Bool { model.selection.block == block.id }
    private var reorder: Bool { model.stage == .wireframe && model.canEdit }

    var body: some View {
        let issues = model.issues(forBlock: block.id).count
        Group {
            if model.canEdit && !block.elements.contains(where: { $0.kind == .image }) {
                blockContent.onDrop(of: [.plainText], isTargeted: $targeted) { providers in
                    let model = model
                    return WebsiteCanvasDrag.receive(providers, type: .plainText, model: model) {
                        WebsiteCanvasDrop.apply($0, to: .block(block.id), model: model)
                    }
                }
            } else { blockContent }
        }
        .overlay {
            Rectangle().strokeBorder(selected || targeted ? Labs.link : hovering ? Labs.quiet : Labs.hairline,
                                     lineWidth: (selected || targeted ? 2 : 1) / model.zoom)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) { badge }
        .overlay(alignment: .topTrailing) {
            if issues > 0 {
                LabsBadge(text: "\(issues) 项待补", tone: .warning)
                    .padding(Labs.radiusS).scaleEffect(1 / model.zoom, anchor: .topTrailing)
                    .allowsHitTesting(false)
            }
        }
        .onHover { hovering = $0 }
    }

    private var blockContent: some View {
        layoutBody
            .frame(width: geometry.contentWidth)
            .padding(.vertical, geometry.padding)
            .frame(width: CGFloat(model.viewport))
            .background(geometry.surface)
            .contentShape(Rectangle())
            .onTapGesture { model.select(block: block.id) }
            .accessibilityElement(children: .contain).accessibilityLabel(block.name)
    }

    private var badge: some View {
        HStack(spacing: Labs.radiusXS) {
            if reorder { Image(systemName: "line.3.horizontal").accessibilityHidden(true) }
            Text(block.name).lineLimit(1)
        }
        .font(Labs.caption).foregroundStyle(selected ? Labs.paper : Labs.muted)
        .padding(.horizontal, Labs.radiusM).padding(.vertical, Labs.radiusXS)
        .background(selected ? Labs.link : Labs.subtle, in: RoundedRectangle(cornerRadius: Labs.radiusS))
        .contentShape(Rectangle())
        .onTapGesture { model.select(block: block.id) }
        .modifier(WebsiteBoardBlockHandle(active: reorder, id: block.id))
        .padding(Labs.radiusS).scaleEffect(1 / model.zoom, anchor: .topLeading)
    }

    @ViewBuilder private var layoutBody: some View {
        let width = geometry.contentWidth
        if block.elements.isEmpty {
            Text("空区块").font(Labs.caption).foregroundStyle(geometry.secondary).frame(width: width)
        } else {
            switch block.layout.arrangement {
            case .stack: stack(block.elements, width: width)
            case .bar: bar(width: width)
            case .split:
                let media = block.elements.filter { $0.kind == .image }
                let text = block.elements.filter { $0.kind != .image }
                if media.isEmpty || text.isEmpty { stack(block.elements, width: width) }
                else if geometry.mobile {
                    VStack(spacing: geometry.mediaGap) { stack(media, width: width); stack(text, width: width) }
                } else {
                    let split = geometry.splitWidth
                    HStack(alignment: .center, spacing: geometry.mediaGap) {
                        if block.layout.mediaSide == .start { stack(media, width: split) }
                        stack(text, width: split)
                        if block.layout.mediaSide == .end { stack(media, width: split) }
                    }
                }
            }
        }
    }

    private struct GroupedElement: Identifiable {
        var elements: [BlockElement]
        var id: String { elements[0].id }
    }

    private func grouped(_ elements: [BlockElement]) -> [GroupedElement] {
        var groups: [GroupedElement] = []
        for element in elements {
            if element.kind == .button, groups.last?.elements.first?.kind == .button {
                groups[groups.count - 1].elements.append(element)
            } else { groups.append(GroupedElement(elements: [element])) }
        }
        return groups
    }

    private func stack(_ elements: [BlockElement], width: CGFloat) -> some View {
        VStack(spacing: geometry.gap) {
            ForEach(grouped(elements)) { group in
                if group.elements[0].kind == .button {
                    WebsiteBoardFlow(gap: 8, rowGap: 8, align: block.layout.align) {
                        ForEach(group.elements) { element($0, width: width) }
                    }
                } else { element(group.elements[0], width: width).frame(maxWidth: .infinity, alignment: geometry.alignment) }
            }
        }.frame(width: width)
    }

    private func bar(width: CGFloat) -> some View {
        let narrow = geometry.mobile
        let row = narrow ? block.elements.filter { $0.kind != .links } : block.elements
        return VStack(spacing: geometry.gap) {
            if !row.isEmpty {
                WebsiteBoardFlow(gap: geometry.gap, rowGap: geometry.gap, align: block.layout.align) {
                    ForEach(grouped(row)) { group in
                        if group.elements[0].kind == .button {
                            WebsiteBoardFlow(gap: 8, rowGap: 8, align: block.layout.align) {
                                ForEach(group.elements) { element($0, width: width) }
                            }
                        } else {
                            let entry = group.elements[0]
                            element(entry, width: width).layoutValue(key: WebsiteFlowLink.self, value: entry.kind == .links)
                        }
                    }
                }
            }
            if narrow {
                ForEach(block.elements.filter { $0.kind == .links }) { element($0, width: width).frame(width: width) }
            }
        }.frame(width: width)
    }

    private func element(_ element: BlockElement, width: CGFloat) -> some View {
        WebsiteBoardElement(model: model, blockID: block.id, element: element, geometry: geometry, width: width)
    }
}

private struct WebsiteBoardBlockHandle: ViewModifier {
    var active: Bool
    var id: String
    func body(content: Content) -> some View {
        if active { content.onDrag { WebsiteCanvasDrag.provider(id, type: WebsiteCanvasDrag.block) }.help("拖动区块排序") }
        else { content }
    }
}
