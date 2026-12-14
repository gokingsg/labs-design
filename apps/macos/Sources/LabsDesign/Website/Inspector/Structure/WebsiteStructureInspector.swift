import SwiftUI
import LabsWebsiteCore

@MainActor
struct WebsiteStructureInspector: View {
    @ObservedObject var model: WebsiteCanvasModel
    @State private var confirmReplace = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Labs.gridGap) {
                if let block = model.selectedBlock {
                    WebsiteBlockStructure(model: model, block: block).id(block.id)
                } else { overview }
            }.padding(Labs.nodeInset).frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Labs.sidebar)
        .alert("替换为基础白模？", isPresented: $confirmReplace) {
            Button("取消", role: .cancel) {}
            Button("替换", role: .destructive) { replace() }
        } message: {
            Text("现有区块及其内容将被替换。可以撤销此操作。").font(Labs.body)
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: Labs.nodeInset) {
            LabsSectionHeader("页面概要", subtitle: "单页网站 · \(model.draft.blocks.count) / \(WebsiteLimits.blocks) 个区块") {}
            LabsHint(text: "点选画板上的区块可调整布局、对齐与元素。")
            LabsButton(title: "使用基础白模", symbol: "square.stack", kind: .primary, fullWidth: true) {
                if model.draft.blocks.isEmpty { replace() } else { confirmReplace = true }
            }.disabled(!model.canEdit)
            Divider()
            Text("快捷插入").font(Labs.bodyMedium).foregroundStyle(Labs.ink)
            VStack(spacing: Labs.radiusXS) {
                ForEach(["hero-split", "text", "cards", "faq", "cta"].compactMap(BlockPresets.preset)) { preset in
                    LabsButton(title: preset.name, symbol: preset.symbol, fullWidth: true) {
                        model.apply(.insertBlock(preset: preset.id, at: model.draft.blocks.count))
                    }
                    .help(preset.summary)
                }
            }.disabled(!model.canEdit || model.draft.blocks.count >= WebsiteLimits.blocks)
        }
    }

    private func replace() {
        var ids = WebsiteIDGenerator.random
        model.apply(.replaceBlocks(BlockPresets.basicWireframe(ids: &ids)))
    }
}

@MainActor
private struct WebsiteBlockStructure: View {
    @ObservedObject var model: WebsiteCanvasModel
    let block: WebsiteBlock

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.nodeInset) {
            LabsSectionHeader("区块结构", subtitle: "布局与元素") {
                LabsButton(title: "", symbol: "xmark", kind: .icon) { model.select(block: nil) }
                    .accessibilityLabel("返回页面概要").help("返回页面概要")
            }
            WebsiteBlockName(model: model, block: block).disabled(!model.canEdit)
            Divider()
            WebsiteLayoutControls(model: model, block: block).disabled(!model.canEdit)
            Divider()
            elements
            if let selected = model.selectedElement {
                WebsiteElementStructure(model: model, blockID: block.id, element: selected)
                    .disabled(!model.canEdit)
            }
            Divider()
            blockActions.disabled(!model.canEdit)
        }
    }

    private var elements: some View {
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            HStack {
                Text("元素 · \(block.elements.count)").font(Labs.title).foregroundStyle(Labs.ink)
                Spacer()
                Menu("添加元素") {
                    ForEach(LabsWebsiteCore.ElementKind.allCases, id: \.self) { kind in
                        Button { add(kind) } label: { Label(kind.title, systemImage: kind.websiteSymbol) }
                    }
                }.fixedSize().controlSize(.small).disabled(!canAdd)
            }
            if block.elements.isEmpty {
                LabsHint(text: "此区块尚无元素。使用「添加元素」开始。")
            } else {
                VStack(spacing: 0) {
                    gap(0)
                    ForEach(Array(block.elements.enumerated()), id: \.element.id) { index, element in
                        elementRow(element)
                        gap(index + 1)
                    }
                }
            }
            LabsButton(title: "添加按钮", symbol: "plus", fullWidth: true) { add(.button) }.disabled(!canAdd)
        }
    }

    private func gap(_ index: Int) -> some View {
        WebsiteElementGap(model: model, block: block.id, index: index)
    }

    private var canAdd: Bool { model.canEdit && block.elements.count < WebsiteLimits.elementsPerBlock }

    private func add(_ kind: LabsWebsiteCore.ElementKind) {
        let after = block.elements.firstIndex { $0.id == model.selection.element }.map { $0 + 1 }
        model.apply(.addElement(block: block.id, kind: kind, at: after))
    }

    private func elementRow(_ element: BlockElement) -> some View {
        let active = model.selection.element == element.id
        return HStack(spacing: Labs.radiusXS) {
            if model.canEdit {
                Image(systemName: "line.3.horizontal").font(Labs.caption).foregroundStyle(Labs.quiet)
                    .frame(width: Labs.controlHeight, height: Labs.rowHeight).contentShape(Rectangle())
                    .onDrag { WebsiteCanvasDrag.provider(element.id, type: WebsiteCanvasDrag.element) }
                    .help("拖动排列\(element.kind.title)")
            }
            Button { model.select(block: block.id, element: element.id) } label: {
                Label(element.kind.title, systemImage: element.kind.websiteSymbol).font(Labs.body)
                    .foregroundStyle(Labs.ink).frame(maxWidth: .infinity, minHeight: Labs.rowHeight, alignment: .leading)
                    .contentShape(Rectangle())
            }.buttonStyle(LabsPlainPressStyle()).accessibilityAddTraits(active ? .isSelected : [])
            LabsButton(title: "", symbol: "xmark", kind: .icon) {
                model.apply(.removeElement(block: block.id, element: element.id))
            }.disabled(!model.canEdit).accessibilityLabel("移除\(element.kind.title)").help("移除\(element.kind.title)")
        }.background(active ? Labs.active : Labs.subtle, in: RoundedRectangle(cornerRadius: Labs.radiusM))
    }

    private var blockActions: some View {
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            Text("区块操作").font(Labs.bodyMedium).foregroundStyle(Labs.ink)
            HStack(spacing: Labs.radiusM) {
                LabsButton(title: "复制", symbol: "plus.square.on.square", fullWidth: true) { model.apply(.duplicateBlock(block.id)) }
                    .disabled(model.draft.blocks.count >= WebsiteLimits.blocks)
                LabsButton(title: "移除", symbol: "trash", fullWidth: true) {
                    model.requestRemoval(block)
                }
            }
        }
    }
}

private struct WebsiteBlockName: View {
    @ObservedObject var model: WebsiteCanvasModel
    let block: WebsiteBlock
    @FocusState private var focused: Bool
    @State private var text: String

    init(model: WebsiteCanvasModel, block: WebsiteBlock) {
        self.model = model; self.block = block
        _text = State(initialValue: block.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.radiusXS) {
            Text("区块名称").font(Labs.caption).foregroundStyle(Labs.muted)
            TextField("区块名称", text: $text).textFieldStyle(.plain).font(Labs.body)
                .padding(.horizontal, Labs.radiusM).frame(height: Labs.controlHeight)
                .background(Labs.paper, in: RoundedRectangle(cornerRadius: Labs.radiusM))
                .overlay { RoundedRectangle(cornerRadius: Labs.radiusM).strokeBorder(focused ? Labs.link : Labs.hairline) }
                .focused($focused).accessibilityLabel("区块名称")
                .onSubmit { commit(); focused = false }
                .onExitCommand { text = block.name; focused = false }
                .onChange(of: focused) { _, active in if !active { commit() } }
                .onChange(of: block.name) { _, name in if !focused { text = name } }
        }
    }

    private func commit() {
        guard model.canEdit, let current = model.block(block.id), current.name != text else { return }
        if !model.apply(.renameBlock(block.id, name: text)) { text = current.name }
    }
}

private struct WebsiteElementGap: View {
    @ObservedObject var model: WebsiteCanvasModel
    let block: String
    let index: Int
    @State private var over = false

    var body: some View {
        Rectangle().fill(over ? Labs.link : Labs.clear).frame(height: Labs.radiusM)
            .contentShape(Rectangle())
            .onDrop(of: model.canEdit ? [WebsiteCanvasDrag.element] : [], isTargeted: $over) { providers in
                let model = model
                return WebsiteCanvasDrag.receive(providers, type: WebsiteCanvasDrag.element, model: model) {
                    WebsiteCanvasDrop.moveElement($0, block: block, toGap: index, model: model)
                }
            }
    }
}

private struct WebsiteElementStructure: View {
    @ObservedObject var model: WebsiteCanvasModel
    let blockID: String
    let element: BlockElement

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            if !element.kind.variants.isEmpty {
                Picker("\(element.kind.title)样式", selection: binding(\.variant)) {
                    ForEach(element.kind.variants, id: \.self) { variant in Text(LabsWebsiteCore.ElementKind.variantTitle(variant)).tag(variant) }
                }
            }
            if element.kind == .items {
                LabsHint(text: "切换后只显示适用字段，隐藏内容会在切回时恢复。")
                Picker("展示方式", selection: Binding(get: { element.display ?? .cards }, set: { binding(\.display).wrappedValue = $0 })) {
                    ForEach(ItemsDisplay.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            if element.kind == .items || element.kind == .links { itemCount }
        }.font(Labs.caption)
    }

    private func binding<T>(_ key: WritableKeyPath<BlockElement, T>) -> Binding<T> {
        Binding(get: { element[keyPath: key] }, set: { value in
            guard var latest = model.block(blockID)?.elements.first(where: { $0.id == element.id }) else { return }
            latest[keyPath: key] = value
            model.apply(.updateElement(block: blockID, latest))
        })
    }

    private var itemCount: some View {
        let limit = element.kind == .items ? WebsiteLimits.itemsPerElement : WebsiteLimits.linksPerElement
        let label = element.kind == .items ? "条目" : "链接"
        return HStack {
            Text("\(label)数 · \(element.items.count) / \(limit)").foregroundStyle(Labs.muted)
            Spacer()
            LabsButton(title: "", symbol: "minus", kind: .icon) {
                if let last = element.items.last { model.apply(.removeItem(block: blockID, element: element.id, item: last.id)) }
            }.disabled(element.items.isEmpty).accessibilityLabel("移除末尾\(label)").help("移除末尾\(label)")
            LabsButton(title: "", symbol: "plus", kind: .icon) {
                model.apply(.addItem(block: blockID, element: element.id, at: nil))
            }.disabled(element.items.count >= limit).accessibilityLabel("添加\(label)").help("添加\(label)")
        }
    }
}

private extension LabsWebsiteCore.ElementKind {
    var websiteSymbol: String {
        switch self {
        case .eyebrow: "textformat.size.smaller"
        case .heading: "textformat.size"
        case .text: "text.alignleft"
        case .button: "capsule"
        case .image: "photo"
        case .items: "square.grid.2x2"
        case .links: "link"
        case .divider: "minus"
        }
    }
}


struct WebsiteLayoutControls: View {
    @ObservedObject var model: WebsiteCanvasModel
    let block: WebsiteBlock

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            if let i = model.draft.blocks.firstIndex(where: { $0.id == block.id }) {
                HStack {
                    Text("区块 \(i + 1)").font(Labs.caption)
                    Spacer()
                    LabsButton(title: "上移", symbol: "arrow.up") { model.apply(.moveBlock(block.id, to: i - 1)) }.disabled(i == 0)
                    LabsButton(title: "下移", symbol: "arrow.down") { model.apply(.moveBlock(block.id, to: i + 1)) }
                        .disabled(i + 1 == model.draft.blocks.count)
                }
            }
            Text("布局").font(Labs.title).foregroundStyle(Labs.ink)
            field("排列") {
                LabsSegmented(items: BlockLayout.Arrangement.allCases, label: { $0.title }, selection: binding(\.arrangement))
            }
            field("对齐") { alignment }
            if block.layout.arrangement == .split {
                field("媒体位置") { choices(BlockLayout.MediaSide.allCases, \.mediaSide, title: { $0.title }) }
            }
            field("图片裁切") {
                Picker("图片裁切", selection: binding(\.crop)) {
                    Text("默认").tag(nil as WebsiteCrop?)
                    ForEach(WebsiteCrop.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                }.labelsHidden().controlSize(.small)
            }
            field("列数") {
                Stepper(value: binding(\.columns), in: WebsiteLimits.columns) {
                    Text("\(block.layout.columns) 列").monospacedDigit()
                }.accessibilityLabel("列数")
            }
            HStack(spacing: Labs.radiusM) {
                VStack(alignment: .leading, spacing: Labs.radiusXS) {
                    Text("宽度")
                    choices(BlockLayout.Width.allCases, \.width, title: { $0.title }).accessibilityLabel("宽度")
                }
                VStack(alignment: .leading, spacing: Labs.radiusXS) {
                    Text("间距")
                    choices(BlockLayout.Spacing.allCases, \.spacing, title: { $0.title }).accessibilityLabel("间距")
                }
                VStack(alignment: .leading, spacing: Labs.radiusXS) {
                    Text("背景")
                    choices(BlockLayout.Surface.allCases, \.surface, title: { $0.title }).accessibilityLabel("背景")
                }
            }.font(Labs.caption).foregroundStyle(Labs.muted)
        }
    }

    private var alignment: some View {
        HStack(spacing: 2) {
            ForEach(BlockLayout.Align.allCases, id: \.self) { align in
                let active = block.layout.align == align
                Button { binding(\.align).wrappedValue = align } label: {
                    Image(systemName: align == .leading ? "text.alignleft" : align == .center ? "text.aligncenter" : "text.alignright")
                        .font(Labs.bodyMedium).foregroundStyle(active ? Labs.ink : Labs.muted)
                        .frame(width: Labs.controlHeight, height: Labs.controlHeight - Labs.radiusXS)
                        .contentShape(Rectangle())
                }
                .buttonStyle(LabsTabStyle()).labsSelectionAnchor(active)
                .help(align.title).accessibilityLabel(align.title).accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .labsSlidingIndicator { RoundedRectangle(cornerRadius: Labs.radiusS).fill(Labs.paper) }
        .padding(2).background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusM))
        .accessibilityElement(children: .contain).accessibilityLabel("对齐")
    }

    private func field<V: View>(_ title: String, @ViewBuilder control: () -> V) -> some View {
        HStack {
            Text(title).font(Labs.caption).foregroundStyle(Labs.muted)
            Spacer(minLength: Labs.radiusM)
            control().font(Labs.caption)
        }
    }

    private func choices<T: Hashable>(_ values: [T], _ key: WritableKeyPath<BlockLayout, T>, title: @escaping (T) -> String) -> some View {
        Picker("", selection: binding(key)) {
            ForEach(values, id: \.self) { Text(title($0)).tag($0) }
        }.labelsHidden().pickerStyle(.menu).controlSize(.small)
    }

    private func binding<T>(_ key: WritableKeyPath<BlockLayout, T>) -> Binding<T> {
        Binding(get: { block.layout[keyPath: key] }, set: { value in
            guard var latest = model.block(block.id)?.layout else { return }
            latest[keyPath: key] = value
            model.apply(.setLayout(block.id, latest))
        })
    }

}
