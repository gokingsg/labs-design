import LabsGraphCore
import SwiftUI

/// 专业画布左侧栏（参考 Weavy，用户确认 2026-12-10）：左边窄图标栏，点某一类展开节点卡片面板，
/// 再点同一图标收起；打开画布时只留图标栏。节点按用途分类，未接入的不显示。
enum CanvasSidebarCategory: String, CaseIterable, Identifiable {
    case search, recent, saved, input, generate, edit, brand, templates
    var id: String { rawValue }

    var title: String {
        switch self {
        case .search: "搜索"
        case .recent: "最近"
        case .saved: "收藏"
        case .input: "输入"
        case .generate: "生成"
        case .edit: "编辑"
        case .brand: "品牌演示"
        case .templates: "模板"
        }
    }

    var symbol: String {
        switch self {
        case .search: "magnifyingglass"
        case .recent: "clock.arrow.circlepath"
        case .saved: "star"
        case .input: "square.and.arrow.down"
        case .generate: "sparkles"
        case .edit: "wand.and.stars"
        case .brand: "rectangle.on.rectangle"
        case .templates: "square.grid.2x2"
        }
    }

    /// 按用途分的小节与节点 ID。「输出 · 结果」不在侧栏放（节点自带结果，用户决定 2026-12-10）。
    var sections: [(title: String?, ids: [String])] {
        switch self {
        case .input: [(nil, ["io.brief", "io.style", "io.character", "io.image", "prompt.creative"])]
        case .generate: [("图像", ["M1", "M2", "M2.finish"]), ("测试", ["io.m1lab", "io.m2lab"])]
        case .edit: [("图层", ["image.separate", "image.fusion"]), ("格式", ["image.vectorize"])]
        case .brand: [("品牌", ["design.palette", "design.rationale"]),
                      ("演示稿", ["design.presentation", "design.slideStyle", "design.slideStyleAuto"])]
        default: []
        }
    }
}

enum CanvasSidebarCatalog {
    /// 卡片上的短名：去掉编号与「输入 ·」这类前缀；同名的加以区分。
    static let shortTitles: [String: String] = [
        "io.m1lab": "KV 预览生成", "io.m2lab": "视觉精修（测试）",
        "design.presentation": "PPT 演示文稿", "design.slideStyle": "PPT 样式探索",
        "design.slideStyleAuto": "PPT 风格自拟", "design.palette": "五色色板", "image.vectorize": "PNG 转 SVG",
    ]

    static let symbols: [String: String] = [
        "io.brief": "text.alignleft", "io.style": "paintpalette", "io.character": "person", "io.image": "photo",
        "prompt.creative": "lightbulb", "M1": "sparkles", "M2": "paintbrush", "M2.finish": "diamond",
        "io.m1lab": "flask", "io.m2lab": "flask", "image.separate": "square.on.square.dashed",
        "image.fusion": "square.on.square", "image.vectorize": "point.topleft.down.to.point.bottomright.curvepath",
        "design.palette": "swatchpalette", "design.rationale": "doc.text", "design.presentation": "rectangle.on.rectangle",
        "design.slideStyle": "square.grid.3x2", "design.slideStyleAuto": "arrow.left.arrow.right",
    ]

    /// 侧栏可放的节点：已接入、非内部、不是输出节点。
    static func available(_ id: String) -> NodeDefinition? {
        guard id != "io.output", !NodeCatalog.isInternal(id), let definition = NodeCatalog.standard.definition(id),
              definition.executor != .unavailable else { return nil }
        return definition
    }

    static func shortTitle(_ definition: NodeDefinition) -> String {
        if let title = shortTitles[definition.id] { return title }
        guard let range = definition.title.range(of: " · ") else { return definition.title }
        return String(definition.title[range.upperBound...])
    }

    /// 已接入、但还没归入任何一类的节点（后来新增的）放进「生成」的「其它」小节，不会被漏掉。
    static var uncategorized: [NodeDefinition] {
        let placed = Set(CanvasSidebarCategory.allCases.flatMap { $0.sections.flatMap(\.ids) })
        return NodeCatalog.standard.all.filter { !placed.contains($0.id) && available($0.id) != nil }
    }

    static func sections(_ category: CanvasSidebarCategory, query: String) -> [(title: String?, nodes: [NodeDefinition])] {
        let key = CanvasLibrary.searchKey(query)
        func matches(_ definition: NodeDefinition) -> Bool {
            key.isEmpty || definition.title.lowercased().contains(key) || shortTitle(definition).lowercased().contains(key)
                || definition.id.lowercased().contains(key)
        }
        var result = category.sections.map { section in
            (title: section.title, nodes: section.ids.compactMap(available).filter(matches))
        }
        if category == .generate, !uncategorized.isEmpty { result.append((title: "其它", nodes: uncategorized.filter(matches))) }
        return result.filter { !$0.nodes.isEmpty }
    }

    /// 全局搜索：所有可放的节点。
    static func search(_ query: String) -> [NodeDefinition] {
        guard !CanvasLibrary.searchKey(query).isEmpty else { return [] }
        return CanvasSidebarCategory.allCases.flatMap { sections($0, query: query).flatMap(\.nodes) }
    }
}

/// 最近加过、收藏的节点（存在用户默认设置里，跨项目共用）。
@MainActor
final class CanvasSidebarMemory: ObservableObject {
    static let shared = CanvasSidebarMemory(defaults: CanvasDataDirectory.isTesting ? nil : .standard)
    static let recentLimit = 8
    private let defaults: UserDefaults?
    @Published private(set) var recent: [String]
    @Published private(set) var saved: [String]

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        recent = defaults?.stringArray(forKey: "canvas.sidebar.recent") ?? []
        saved = defaults?.stringArray(forKey: "canvas.sidebar.saved") ?? []
    }

    func used(_ id: String) {
        recent = Array(([id] + recent.filter { $0 != id }).prefix(Self.recentLimit))
        defaults?.set(recent, forKey: "canvas.sidebar.recent")
    }

    func toggleSaved(_ id: String) {
        saved = saved.contains(id) ? saved.filter { $0 != id } : saved + [id]
        defaults?.set(saved, forKey: "canvas.sidebar.saved")
    }
}

/// 面板浮在画布上方展开，不挤压画布（与 Weavy 一致，用户反馈 2026-12-10）：图标栏固定占宽，画布在它右边。
@MainActor
struct CanvasSidebar<Canvas: View>: View {
    var addNode: (String) -> Void
    var addTemplate: (GraphTemplate) -> Void
    let canvas: Canvas
    @ObservedObject var memory: CanvasSidebarMemory
    @State private var open: CanvasSidebarCategory?
    @State private var query: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 默认只留图标栏；带初始搜索词时直接打开「搜索」。
    init(initialQuery: String = "", memory: CanvasSidebarMemory? = nil,
         addNode: @escaping (String) -> Void, addTemplate: @escaping (GraphTemplate) -> Void,
         @ViewBuilder canvas: () -> Canvas) {
        self.canvas = canvas()
        self.addNode = addNode
        self.addTemplate = addTemplate
        self.memory = memory ?? .shared
        _query = State(initialValue: initialQuery)
        _open = State(initialValue: initialQuery.isEmpty ? nil : .search)
    }

    var body: some View {
        HStack(spacing: 0) {
            rail
            Rectangle().fill(Labs.hairline).frame(width: Labs.hairlineWidth)
            canvas
                .overlay(alignment: .topLeading) {
                    if let open {
                        panel(open)
                            .frame(width: Labs.canvasPanelWidth)
                            .overlay(alignment: .trailing) { Rectangle().fill(Labs.hairline).frame(width: Labs.hairlineWidth) }
                            .onExitCommand { toggle(nil) }
                            .transition(.move(edge: .leading))
                    }
                }
                // 面板从图标栏下方由左向右滑出，滑动时不越过图标栏。
                .clipped()
        }
    }

    private var rail: some View {
        VStack(spacing: Labs.radiusXS) {
            ForEach([CanvasSidebarCategory.search, .recent, .saved], content: railItem)
            divider
            ForEach([CanvasSidebarCategory.input, .generate, .edit, .brand], content: railItem)
            divider
            railItem(.templates)
            Spacer(minLength: 0)
        }
        .padding(.vertical, Labs.radiusM)
        .frame(width: Labs.canvasRailWidth)
        .frame(maxHeight: .infinity)
        .background(Labs.sidebar)
    }

    private var divider: some View {
        Rectangle().fill(Labs.hairline).frame(width: Labs.radiusL * 2, height: Labs.hairlineWidth).padding(.vertical, Labs.radiusS)
    }

    private func railItem(_ category: CanvasSidebarCategory) -> some View {
        let selected = open == category
        return Button {
            toggle(selected ? nil : category)
        } label: {
            VStack(spacing: Labs.radiusXS) {
                Image(systemName: category.symbol).font(Labs.canvasRailIcon)
                    .foregroundStyle(selected ? Labs.link : Labs.ink)
                Text(category.title).font(Labs.micro).foregroundStyle(selected ? Labs.link : Labs.muted).lineLimit(1)
            }
            .frame(width: Labs.canvasRailItemWidth).padding(.vertical, Labs.radiusS)
            .background(selected ? Labs.accentSoft : Labs.clear, in: RoundedRectangle(cornerRadius: Labs.radiusM))
            .contentShape(Rectangle())
        }
        .buttonStyle(LabsPlainPressStyle())
        .help(selected ? "收起\(category.title)" : category.title)
        .accessibilityLabel(category.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// 展开、收起时面板由左向右滑动；在已展开时切换类别只换内容，不重播。系统开了「减少动态效果」时直接切换。
    private func toggle(_ category: CanvasSidebarCategory?) {
        query = ""
        let slides = (open == nil) != (category == nil)
        guard slides, !reduceMotion else { open = category; return }
        withAnimation(.easeOut(duration: Labs.canvasPanelSlide)) { open = category }
    }

    @ViewBuilder private func panel(_ category: CanvasSidebarCategory) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Labs.radiusM) {
                Text(category.title).font(Labs.title).foregroundStyle(Labs.ink).accessibilityAddTraits(.isHeader)
                if category != .recent && category != .saved {
                    LabsTextField(placeholder: category == .search ? "搜索节点与模板" : "在「\(category.title)」中搜索", text: $query)
                        .accessibilityLabel(category == .search ? "搜索节点与模板" : "搜索\(category.title)")
                }
            }.padding(Labs.radiusL + Labs.radiusXS)
            ScrollView {
                VStack(alignment: .leading, spacing: Labs.radiusM) { content(category) }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Labs.radiusL + Labs.radiusXS).padding(.bottom, Labs.gridGap)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Labs.paper)
    }

    @ViewBuilder private func content(_ category: CanvasSidebarCategory) -> some View {
        switch category {
        case .search:
            let nodes = CanvasSidebarCatalog.search(query)
            let templates = CanvasLibrary.searchKey(query).isEmpty ? [] : CanvasLibrary.templates(query)
            if CanvasLibrary.searchKey(query).isEmpty { LabsHint(text: "输入关键词，跨所有类搜索节点和模板。") }
            else if nodes.isEmpty && templates.isEmpty { LabsHint(text: "没有匹配的节点或模板") }
            if !nodes.isEmpty { grid(nodes) }
            if !templates.isEmpty { heading("模板"); templateList(templates) }
        case .recent:
            let nodes = memory.recent.compactMap(CanvasSidebarCatalog.available)
            if nodes.isEmpty { LabsHint(text: "加到画布上的节点会出现在这里。") } else { grid(nodes) }
        case .saved:
            let nodes = memory.saved.compactMap(CanvasSidebarCatalog.available)
            if nodes.isEmpty { LabsHint(text: "在节点卡片上右键选择「收藏」，常用节点会出现在这里。") } else { grid(nodes) }
        case .templates:
            let templates = CanvasLibrary.templates(query)
            if templates.isEmpty { LabsHint(text: "没有匹配的模板") } else { templateList(templates) }
        default:
            let sections = CanvasSidebarCatalog.sections(category, query: query)
            if sections.isEmpty { LabsHint(text: "没有匹配的节点") }
            ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                if let title = section.title { heading(title) }
                grid(section.nodes)
            }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(Labs.groupLabel).foregroundStyle(Labs.muted).padding(.top, Labs.radiusS).accessibilityAddTraits(.isHeader)
    }

    private func grid(_ nodes: [NodeDefinition]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: Labs.radiusM), GridItem(.flexible(), spacing: Labs.radiusM)],
                  spacing: Labs.radiusM) {
            ForEach(nodes, id: \.id) { tile($0) }
        }
    }

    private func tile(_ definition: NodeDefinition) -> some View {
        let title = CanvasSidebarCatalog.shortTitle(definition)
        let saved = memory.saved.contains(definition.id)
        return Button {
            memory.used(definition.id)
            addNode(definition.id)
        } label: {
            VStack(spacing: Labs.radiusS) {
                Image(systemName: CanvasSidebarCatalog.symbols[definition.id] ?? "square.dashed").font(Labs.canvasRailIcon)
                Text(title).font(Labs.caption).multilineTextAlignment(.center).lineLimit(2)
            }
            .foregroundStyle(Labs.ink)
            .padding(.horizontal, Labs.radiusS)
            .frame(maxWidth: .infinity, minHeight: Labs.canvasTileHeight, maxHeight: Labs.canvasTileHeight)
            .contentShape(RoundedRectangle(cornerRadius: Labs.radiusM))
        }
        .buttonStyle(CanvasSidebarTileStyle())
        .overlay(alignment: .topTrailing) {
            if saved { Image(systemName: "star.fill").font(Labs.micro).foregroundStyle(Labs.muted).padding(Labs.radiusS) }
        }
        .onDrag {
            memory.used(definition.id)
            return CanvasNodeDrag.provider(definition.id)
        }
        .contextMenu {
            Button(saved ? "取消收藏" : "收藏") { memory.toggleSaved(definition.id) }
        }
        .help([definition.title, definition.summary].filter { !$0.isEmpty }.joined(separator: "\n"))
        .accessibilityLabel(title)
    }

    private func templateList(_ templates: [GraphTemplate]) -> some View {
        VStack(spacing: 0) {
            ForEach(templates) { template in
                Button { addTemplate(template) } label: {
                    HStack(spacing: Labs.radiusM) {
                        Image(systemName: "square.grid.2x2").foregroundStyle(Labs.muted)
                        Text(template.name).font(Labs.body).foregroundStyle(Labs.ink).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: Labs.listRowHeight - Labs.radiusM).contentShape(Rectangle())
                }
                .buttonStyle(LabsPlainPressStyle())
                .help(template.summary)
                Rectangle().fill(Labs.hairline).frame(height: Labs.hairlineWidth)
            }
        }
    }
}

private struct CanvasSidebarTileStyle: ButtonStyle {
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Labs.radiusM)
        configuration.label
            .background(configuration.isPressed ? Labs.active : (hovered ? Labs.subtle : Labs.paper), in: shape)
            .overlay(shape.strokeBorder(hovered ? Labs.quiet : Labs.hairline, lineWidth: Labs.hairlineWidth))
            .onHover { hovered = $0 }
    }
}
