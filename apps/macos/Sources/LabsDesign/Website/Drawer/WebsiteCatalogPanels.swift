import AppKit
import LabsWebsiteCore
import SwiftUI

@MainActor
struct WebsiteBlocksPanel: View {
    @ObservedObject var model: WebsiteCanvasModel
    @State private var query = ""
    @State private var replace = false

    var body: some View {
        WebsiteDrawerPanel(title: "模块") {
            LabsTextField(placeholder: "搜索区块模板", text: $query)
                .accessibilityLabel("搜索区块模板")
            LabsButton(title: "使用基础白模") {
                if model.draft.blocks.isEmpty { basicWireframe() } else { replace = true }
            }
            .disabled(!WebsiteCanvasDragSession.isEnabled(for: model))
        } content: {
            let sections = WebsiteDrawerCatalog.presets(query)
            if sections.isEmpty { LabsHint(text: "没有匹配的模板。") }
            ForEach(sections) { section in
                WebsiteDrawerHeading(title: section.title)
                ForEach(section.entries, content: card)
            }
        }
        .alert("使用基础白模？", isPresented: $replace) {
            Button("取消", role: .cancel) {}
            Button("替换区块", role: .destructive, action: basicWireframe)
        } message: { Text("将替换当前页面的全部区块。此操作可以撤销。") }
    }

    private func basicWireframe() {
        WebsiteSourceFlow.useBasicWireframe(model)
    }

    private func card(_ preset: BlockPreset) -> some View {
        let symbol = NSImage(systemSymbolName: preset.symbol, accessibilityDescription: nil) == nil ? "rectangle" : preset.symbol
        return Button {
            let blocks = model.draft.blocks
            let index = blocks.firstIndex { $0.id == model.selection.block }.map { $0 + 1 } ?? blocks.count
            model.apply(.insertBlock(preset: preset.id, at: index))
        } label: {
            VStack(alignment: .leading, spacing: Labs.radiusXS) {
                WebsitePresetDiagram(preset: preset.id)
                Label(preset.name, systemImage: symbol).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                Text(preset.summary).font(Labs.caption).foregroundStyle(Labs.muted).lineLimit(1)
            }
            .modifier(WebsiteDrawerRow())
        }
        .buttonStyle(LabsPlainPressStyle())
        .disabled(!WebsiteCanvasDragSession.isEnabled(for: model))
        .modifier(WebsiteCanvasDragSource(model: model, payload: .preset(preset.id),
                                          preview: .init(name: preset.name, symbol: symbol), takesPriority: true))
        .help("\(preset.summary) 可拖到画板插入位。")
    }
}

private struct WebsitePresetDiagram: View {
    let preset: String
    var body: some View {
        HStack(spacing: Labs.radiusM) {
            if ["cards", "gallery", "metrics", "steps", "logos"].contains(preset) {
                ForEach(0..<3) { _ in lines }
            } else {
                lines
                if ["split", "hero-split"].contains(preset) {
                    RoundedRectangle(cornerRadius: Labs.radiusS).fill(Labs.active)
                }
            }
        }
        .padding(Labs.radiusM)
        .frame(height: Labs.canvasTileHeight / 2)
        .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusS))
        .accessibilityHidden(true)
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: Labs.radiusXS) {
            Capsule().fill(Labs.quiet).frame(width: Labs.radiusXL * 2, height: Labs.radiusXS)
            Capsule().fill(Labs.active).frame(height: Labs.radiusXS)
        }
    }
}

@MainActor
struct WebsiteStylesPanel: View {
    @ObservedObject var model: WebsiteCanvasModel
    @State private var query = ""

    var body: some View {
        WebsiteDrawerPanel(title: "风格") {
            LabsTextField(placeholder: "搜索风格", text: $query).accessibilityLabel("搜索风格")
            Button { model.apply(.setStyle(nil)) } label: {
                Label("跟随项目风格", systemImage: model.draft.style == nil ? "checkmark.circle.fill" : "circle")
                    .font(Labs.bodyMedium).foregroundStyle(model.draft.style == nil ? Labs.link : Labs.ink)
            }
            .buttonStyle(LabsPlainPressStyle())
            .disabled(!model.canEdit)
            .accessibilityAddTraits(model.draft.style == nil ? .isSelected : [])
        } content: {
            let sections = WebsiteDrawerCatalog.styles(query)
            if sections.isEmpty { LabsHint(text: "没有匹配的风格。") }
            ForEach(sections) { section in
                WebsiteDrawerHeading(title: section.title)
                ForEach(section.entries, content: card)
            }
        }
    }

    private func card(_ style: SiteStyle) -> some View {
        let selected = model.style?.id == style.id
        return Button { model.apply(.setStyle(style.id)) } label: {
            VStack(alignment: .leading, spacing: Labs.radiusXS) {
                HStack(spacing: Labs.radiusXS) {
                    ForEach(Array(style.colors.prefix(4).enumerated()), id: \.offset) { _, hex in
                        RoundedRectangle(cornerRadius: Labs.radiusXS)
                            .fill(UInt32(hex.dropFirst(), radix: 16).map { Color(hex: $0) } ?? Labs.wash)
                            .overlay { RoundedRectangle(cornerRadius: Labs.radiusXS).strokeBorder(Labs.hairline, lineWidth: Labs.hairlineWidth) }
                            .frame(height: Labs.radiusXL)
                    }
                }.accessibilityHidden(true)
                HStack {
                    Text(style.name).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                    Spacer(minLength: 0)
                    if selected { Image(systemName: "checkmark").font(Labs.caption).foregroundStyle(Labs.link) }
                }
                Text(WebsiteDrawerCatalog.font(style)).font(Labs.caption).foregroundStyle(Labs.muted).lineLimit(1)
                Text(style.description).font(Labs.caption).foregroundStyle(Labs.muted).lineLimit(1)
            }
            .modifier(WebsiteDrawerRow(selected: selected))
        }
        .buttonStyle(LabsPlainPressStyle())
        .disabled(!model.canEdit)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(style.description)
    }
}
