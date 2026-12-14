import SwiftUI
import LabsWebsiteCore

@MainActor
struct WebsiteArtboard: View {
    @ObservedObject var model: WebsiteCanvasModel
    var highlightedGap: Int? = nil
    @State private var autoFit = true
    @State private var scrollDriver = WebsiteBoardScrollDriver()
    private var session: WebsiteCanvasDragSession { model.canvasDrag }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                toolbar(available: geometry.size.width)
                GeometryReader { viewport in
                    ScrollViewReader { scroll in
                        ScrollView([.horizontal, .vertical]) {
                            WebsiteScaledBoard(width: CGFloat(model.viewport), zoom: model.zoom) {
                                page.scaleEffect(model.zoom, anchor: .topLeading)
                            }
                            .padding(Labs.pagePadding)
                            .frame(minWidth: viewport.size.width, minHeight: viewport.size.height, alignment: .top)
                            .background { WebsiteBoardScrollProbe(driver: scrollDriver).allowsHitTesting(false) }
                        }
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WebsiteCanvasDragSession.coordinateSpace)) } action: {
                            session.viewport = $0
                        }
                        .task(id: session.scrollDirection) {
                            let direction = session.scrollDirection
                            guard direction != 0 else { return }
                            while !Task.isCancelled, session.scrollDirection == direction {
                                // 几何回报在滚动后的布局周期更新，下一次循环重新计算静止指针下的落点。
                                session.refreshTarget(model: model)
                                scrollDriver.step(direction)
                                do { try await Task.sleep(for: .milliseconds(25)) } catch { return }
                            }
                        }
                        .onChange(of: model.selection.block) { _, id in
                            if let id { scroll.scrollTo(id) }
                        }
                    }
                    .background(Labs.wash)
                }
            }
            .onAppear { fit(geometry.size.width) }
            .onChange(of: geometry.size.width) { _, width in
                if autoFit { fit(width) }
            }
            .onChange(of: model.viewport) { _, _ in fit(geometry.size.width) }
            .onChange(of: model.stage) { _, _ in fit(geometry.size.width) }
            .onChange(of: model.project) { _, _ in fit(geometry.size.width) }
        }
        .onDisappear {
            session.viewport = .null
            session.blockFrames.removeAll()
        }
    }

    private func fit(_ available: CGFloat) {
        autoFit = true
        let width = available - 2 * Labs.pagePadding
        guard width.isFinite, width > 0, model.viewport > 0 else { return }
        let zoom = min(1, max(0.15, width / CGFloat(model.viewport)))
        if model.zoom != zoom { model.zoom = zoom }
    }

    private func zoomBy(_ delta: Double) {
        autoFit = false
        model.zoom = min(2, max(0.15, model.zoom + delta))
    }

    private func toolbar(available: CGFloat) -> some View {
        return ViewThatFits(in: .horizontal) {
            HStack { widths($model.viewport); Spacer(minLength: Labs.radiusM); zoomControls(available) }
            VStack(alignment: .leading, spacing: Labs.radiusXS) { widths($model.viewport); zoomControls(available) }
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
            LabsButton(title: "", symbol: "minus", kind: .icon) { zoomBy(-0.1) }
                .accessibilityLabel("缩小").help("缩小").disabled(model.zoom <= 0.15)
            Text(model.zoom.formatted(.percent.precision(.fractionLength(0)))).font(Labs.caption)
                .foregroundStyle(Labs.muted).monospacedDigit().fixedSize()
            LabsButton(title: "", symbol: "plus", kind: .icon) { zoomBy(0.1) }
                .accessibilityLabel("放大").help("放大").disabled(model.zoom >= 2)
            LabsButton(title: "适应窗口") { fit(available) }
        }.fixedSize()
    }

    private var page: some View {
        VStack(spacing: 0) {
            if model.draft.blocks.isEmpty {
                LabsEmpty(symbol: "square.grid.2x2", title: "画板还没有区块", detail: "拖入模板，或在检查器使用基础白模。")
            }
            gap(0)
            ForEach(Array(model.draft.blocks.enumerated()), id: \.element.id) { index, block in
                WebsiteBoardBlock(model: model, block: block)
                    .id(block.id)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WebsiteCanvasDragSession.coordinateSpace)) } action: {
                        session.blockFrames[block.id] = $0
                    }
                    .onDisappear { session.blockFrames.removeValue(forKey: block.id) }
                gap(index + 1)
            }
        }.frame(width: CGFloat(model.viewport))
    }

    private func gap(_ index: Int) -> some View {
        Rectangle().fill(Labs.clear)
            .frame(height: Labs.controlHeight / model.zoom / (model.draft.blocks.isEmpty ? 1 : 2))
            .contentShape(Rectangle())
            .onTapGesture { model.select(block: nil) }
            .overlay {
                if WebsiteCanvasDragSession.isEnabled(for: model), (session.insertionIndex ?? highlightedGap) == index {
                    WebsiteBoardInsertionIndicator(zoom: model.zoom)
                }
            }
            .zIndex(1)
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
    private var reorder: Bool { WebsiteCanvasDragSession.isEnabled(for: model) }

    var body: some View {
        blockContent
        .modifier(WebsiteBoardDrop(model: model, blockID: block.id,
                                   acceptsBlockMedia: !block.elements.contains { $0.kind == .image }, mediaTargeted: $targeted))
        .overlay {
            Rectangle().strokeBorder(selected || targeted ? Labs.link : hovering ? Labs.quiet : Labs.hairline,
                                     lineWidth: (selected || targeted ? 2 : 1) / model.zoom)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) { badge }
        .modifier(WebsiteCanvasDragSource(model: model, payload: .block(block.id),
                                          preview: .init(name: block.name, symbol: "line.3.horizontal")))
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
