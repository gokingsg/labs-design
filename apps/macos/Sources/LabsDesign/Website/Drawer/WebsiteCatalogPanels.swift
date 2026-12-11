import AppKit
import LabsWebsiteCore
import SwiftUI

@MainActor
struct WebsiteOutlinePanel: View {
    @ObservedObject var model: WebsiteCanvasModel

    var body: some View {
        WebsiteDrawerPanel(title: "大纲") {
            Text("\(model.draft.blocks.count) / \(WebsiteLimits.blocks) 个区块").font(Labs.caption).foregroundStyle(Labs.muted)
        } content: {
            if model.draft.blocks.isEmpty { LabsHint(text: "还没有区块。从「区块」添加或拖入模板。") }
            VStack(spacing: model.canEdit ? 0 : Labs.radiusXS) {
                ForEach(model.draft.blocks) { block in
                    if model.canEdit { insertion(before: block.id) }
                    row(block)
                }
                if model.canEdit { insertion(before: nil) }
            }
        }
    }

    @ViewBuilder private func row(_ block: WebsiteBlock) -> some View {
        let selected = model.selection.block == block.id
        let count = model.issues(forBlock: block.id).count
        let button = Button { model.select(block: block.id) } label: {
            HStack(spacing: Labs.radiusM) {
                Image(systemName: model.canEdit ? "line.3.horizontal" : "rectangle").foregroundStyle(Labs.quiet)
                VStack(alignment: .leading, spacing: Labs.radiusXS) {
                    Text(block.name).font(Labs.bodyMedium).foregroundStyle(Labs.ink).lineLimit(1)
                    Text(BlockPresets.preset(block.preset)?.name ?? "通用区块").font(Labs.caption).foregroundStyle(Labs.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                LabsBadge(text: "\(count) 项待补", tone: count > 0 ? .warning : .neutral)
            }
            .modifier(WebsiteDrawerRow(selected: selected))
        }
        .buttonStyle(LabsPlainPressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        if model.canEdit, let projectID = model.project?.id {
            button.onDrag { WebsiteDrawerDrag.provider("\(projectID)/\(block.id)", type: WebsiteDrawerDrag.outline) }
        } else { button }
    }

    private func insertion(before anchor: String?) -> some View {
        WebsiteOutlineInsertion(isLast: anchor == nil) { providers in
            let project = model.project
            guard model.canEdit, let provider = providers.first else { return false }
            let type = provider.hasItemConformingToTypeIdentifier(WebsiteDrawerDrag.preset.identifier)
                ? WebsiteDrawerDrag.preset : WebsiteDrawerDrag.outline
            WebsiteDrawerDrag.read(provider, type: type) { value in
                guard model.canEdit, model.project == project else { return }
                let blocks = model.draft.blocks
                let gap = anchor.flatMap { id in blocks.firstIndex { $0.id == id } }
                guard anchor == nil || gap != nil else { return }
                let index = gap ?? blocks.count
                if type == WebsiteDrawerDrag.preset, case .preset(let id) = WebsiteDragPayload(value) {
                    model.apply(.insertBlock(preset: id, at: index))
                } else if type == WebsiteDrawerDrag.outline, let projectID = project?.id,
                          let from = blocks.firstIndex(where: { "\(projectID)/\($0.id)" == value }) {
                    model.apply(.moveBlock(blocks[from].id, to: Self.moveIndex(from: from, gap: index)))
                }
            }
            return true
        }
    }

    static func moveIndex(from: Int, gap: Int) -> Int { gap > from ? gap - 1 : gap }
}

private struct WebsiteOutlineInsertion: View {
    let isLast: Bool
    let receive: ([NSItemProvider]) -> Bool
    @State private var targeted = false

    var body: some View {
        ZStack {
            Capsule().fill(targeted ? Labs.link : Labs.hairline)
                .frame(height: targeted ? Labs.hairlineWidth * 2 : Labs.hairlineWidth)
            if isLast { Image(systemName: "plus.circle.fill").font(Labs.caption).foregroundStyle(targeted ? Labs.link : Labs.quiet) }
        }
        .frame(height: Labs.radiusL)
        .contentShape(Rectangle())
        .onDrop(of: [WebsiteDrawerDrag.preset, WebsiteDrawerDrag.outline], isTargeted: $targeted, perform: receive)
        .accessibilityHidden(true)
    }
}

@MainActor
struct WebsiteBlocksPanel: View {
    @ObservedObject var model: WebsiteCanvasModel
    @State private var query = ""
    @State private var replace = false

    var body: some View {
        WebsiteDrawerPanel(title: "区块") {
            LabsTextField(placeholder: "搜索区块模板", text: $query)
                .accessibilityLabel("搜索区块模板")
            LabsButton(title: "使用基础白模") {
                if model.draft.blocks.isEmpty { basicWireframe() } else { replace = true }
            }
            .disabled(!model.canEdit)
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
        var ids = WebsiteIDGenerator.random
        model.apply(.replaceBlocks(BlockPresets.basicWireframe(ids: &ids)))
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
        .disabled(!model.canEdit)
        .onDrag { WebsiteDrawerDrag.provider(.preset(preset.id)) }
        .help("\(preset.summary) 拖到大纲图标可展开大纲，再拖入插入位。")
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
