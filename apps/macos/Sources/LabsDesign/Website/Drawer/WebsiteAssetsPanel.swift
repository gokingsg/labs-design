import AppKit
import LabsWebsiteCore
import SwiftUI

@MainActor
struct WebsiteAssetsPanel: View {
    enum Page: String, CaseIterable {
        case text = "文案", icon = "图标", image = "图片", color = "配色"
    }

    @ObservedObject var model: WebsiteCanvasModel
    @ObservedObject var actions: WebsiteArchiveActions
    @Binding var sourceID: String?
    @Binding var page: Page
    @State private var query = ""
    @State private var notice: String?

    var body: some View {
        let materials = WebsiteSourceMaterials(model.sources, sourceID: sourceID)
        WebsiteDrawerPanel(title: "素材") {
            LabsSegmented(items: Page.allCases, label: \.rawValue, selection: $page)
            Picker("来源筛选", selection: $sourceID) {
                Text("全部来源").tag(nil as String?)
                ForEach(model.sources.sorted { $0.record.displayTitle.localizedStandardCompare($1.record.displayTitle) == .orderedAscending },
                        id: \.record.id) { source in
                    Text(source.record.displayTitle).tag(Optional(source.record.id))
                }
            }
            .labelsHidden().font(Labs.caption).accessibilityLabel("来源筛选")
            .disabled(model.sources.isEmpty)
            if page == .text {
                LabsTextField(placeholder: "搜索文案", text: $query).accessibilityLabel("搜索文案")
                    .disabled(model.sources.isEmpty)
            }
            if let notice { LabsHint(text: notice, symbol: "checkmark.circle") }
        } content: {
            if materials.sources.isEmpty {
                LabsHint(text: "还没有网页来源。采集后可在这里浏览和使用网页素材。")
                LabsButton(title: "去采集", symbol: "globe") { WebsiteSourceFlow.showReferences(model) }
            }
            switch page {
            case .text: texts(materials)
            case .icon: icons(materials)
            case .image: images(materials)
            case .color: palettes(materials)
            }
        }
        .onChange(of: sourceID) { notice = nil }
        .onChange(of: page) { notice = nil }
    }

    @ViewBuilder private func texts(_ materials: WebsiteSourceMaterials) -> some View {
        let sections = materials.texts(query)
        if sections.isEmpty, !materials.sources.isEmpty { LabsHint(text: "没有匹配的文案。") }
        ForEach(sections) { section in
            WebsiteDrawerHeading(title: section.title)
            ForEach(section.entries) { entry in
                Text(entry.item.text).font(Labs.body).foregroundStyle(Labs.ink).lineLimit(2)
                    .modifier(WebsiteDrawerRow())
                    .help("\(entry.source.record.displayTitle)：\(entry.item.text)")
                    .onDrag { WebsiteDrawerDrag.provider(.source(sourceID: entry.source.record.id, kind: .text, item: entry.item.id)) }
                    .contextMenu {
                        Button("复制文字") { copyWebsiteText(entry.item.text) }
                    }
            }
        }
    }

    @ViewBuilder private func icons(_ materials: WebsiteSourceMaterials) -> some View {
        if materials.icons.isEmpty, !materials.sources.isEmpty { LabsHint(text: "所选来源没有图标。") }
        LazyVGrid(columns: columns, spacing: Labs.radiusM) {
            ForEach(materials.icons) { entry in
                tile(source: entry.source, file: entry.item.file, item: entry.item.id, kind: .icon,
                     title: entry.item.label.isEmpty ? "图标" : entry.item.label, svg: entry.item.mime == "image/svg+xml")
            }
        }
    }

    @ViewBuilder private func images(_ materials: WebsiteSourceMaterials) -> some View {
        if !materials.sources.isEmpty {
            WebsiteDrawerHeading(title: "来源图片")
            if materials.images.isEmpty { LabsHint(text: "所选来源没有图片。") }
            LazyVGrid(columns: columns, spacing: Labs.radiusM) {
                ForEach(materials.images) { entry in
                    tile(source: entry.source, file: entry.item.file, item: entry.item.id, kind: .image,
                         title: entry.item.alt.isEmpty ? "图片" : entry.item.alt)
                }
            }
            Divider()
        }
        WebsiteProjectImagesPanel(model: model, actions: actions)
    }

    private var columns: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: Labs.radiusS), count: 3) }

    private func tile(source: WebsiteSource, file: String, item: String, kind: WebsiteDragPayload.SourceItemKind,
                      title: String, svg: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: Labs.radiusXS) {
            Group {
                if svg { WebsiteSVGPreview(url: source.fileURL(file)) }
                else { WebsiteThumbnail(url: source.fileURL(file), fingerprint: item) }
            }
            .frame(height: Labs.canvasTileHeight - Labs.radiusXL)
            .clipShape(RoundedRectangle(cornerRadius: Labs.radiusS))
            Text(title).font(Labs.micro).foregroundStyle(Labs.muted).lineLimit(1)
        }
        .contentShape(Rectangle())
        .help("\(source.record.displayTitle)：\(title)")
        .onDrag { WebsiteDrawerDrag.provider(.source(sourceID: source.record.id, kind: kind, item: item)) }
        .contextMenu {
            Button("存入项目素材") {
                guard !actions.busy, model.canEdit else { return }
                notice = nil
                if model.importSourceImage(source: source.record.id, item: item) != nil { notice = "已存入项目素材。" }
            }
            .disabled(!model.canEdit || actions.busy)
        }
    }

    @ViewBuilder private func palettes(_ materials: WebsiteSourceMaterials) -> some View {
        if materials.palettes.isEmpty, !materials.sources.isEmpty { LabsHint(text: "所选来源没有配色。") }
        ForEach(materials.palettes, id: \.record.id) { source in
            WebsiteDrawerHeading(title: source.record.displayTitle)
            ForEach(source.kit.colors) { color in WebsiteSourceColorRow(color: color) }
            if model.stage == .design {
                let matches = WebsitePaletteMatch.nearest(to: source.kit.colors)
                if !matches.isEmpty {
                    WebsiteDrawerHeading(title: "最接近的风格")
                    Text("按占比加权的 RGB 色差排序").font(Labs.micro).foregroundStyle(Labs.muted)
                    ForEach(matches) { style in styleRow(style) }
                }
            }
        }
    }

    private func styleRow(_ style: SiteStyle) -> some View {
        let selected = model.style?.id == style.id
        return Button { model.apply(.setStyle(style.id)) } label: {
            HStack(spacing: Labs.radiusXS) {
                ForEach(Array(style.colors.prefix(4).enumerated()), id: \.offset) { _, hex in
                    websiteSwatch(hex).frame(width: Labs.radiusL, height: Labs.radiusL)
                }
                Text(style.name).font(Labs.caption).foregroundStyle(Labs.ink).lineLimit(1)
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark").font(Labs.micro).foregroundStyle(Labs.link) }
            }
            .modifier(WebsiteDrawerRow(selected: selected))
        }
        .buttonStyle(LabsPlainPressStyle())
        .disabled(!model.canEdit)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(style.name)
    }
}

private struct WebsiteSVGPreview: View {
    let url: URL
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Labs.wash
            if let image { Image(nsImage: image).resizable().scaledToFit().padding(Labs.radiusM) }
            else { Image(systemName: "photo").font(Labs.title).foregroundStyle(Labs.quiet) }
        }
        .accessibilityHidden(true)
        .task(id: url) { image = NSImage(contentsOf: url) }
    }
}

private struct WebsiteSourceColorRow: View {
    let color: SourceColor
    @State private var copied: UUID?

    var body: some View {
        Button {
            copyWebsiteText(color.hex)
            copied = UUID()
        } label: {
            HStack(spacing: Labs.radiusM) {
                websiteSwatch(color.hex).frame(width: Labs.controlHeight, height: Labs.controlHeight)
                VStack(alignment: .leading, spacing: Labs.radiusXS) {
                    Text(color.hex).font(Labs.bodyMedium.monospacedDigit()).foregroundStyle(Labs.ink)
                    Text("\(color.role.title) · \(color.share.formatted(.percent.precision(.fractionLength(0...1))))")
                        .font(Labs.caption).foregroundStyle(Labs.muted)
                }
                Spacer(minLength: 0)
                if copied != nil { Text("已复制").font(Labs.micro).foregroundStyle(Labs.success) }
                else { Image(systemName: "doc.on.doc").font(Labs.micro).foregroundStyle(Labs.quiet) }
            }
            .modifier(WebsiteDrawerRow())
        }
        .buttonStyle(LabsPlainPressStyle())
        .help("复制 \(color.hex)")
        .task(id: copied) {
            guard copied != nil else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            copied = nil
        }
    }
}

private func websiteSwatch(_ hex: String) -> some View {
    RoundedRectangle(cornerRadius: Labs.radiusXS)
        .fill(WebsitePaletteMatch.rgb(hex).map { Color(hex: $0) } ?? Labs.wash)
        .overlay { RoundedRectangle(cornerRadius: Labs.radiusXS).strokeBorder(Labs.hairline, lineWidth: Labs.hairlineWidth) }
        .accessibilityHidden(true)
}

@MainActor
private func copyWebsiteText(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}
