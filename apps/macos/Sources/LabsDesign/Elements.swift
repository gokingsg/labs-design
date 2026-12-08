import SwiftUI

// 元素库：动效、组件、图标、配色、字体。
// 结构参考 E4 实机页面地图（docs/18 §2）；全部为原生实现的交互样例，示例文字不读写项目数据。

enum ElementCategory: String, CaseIterable, Identifiable {
    case motion = "动效", component = "组件", icon = "图标", palette = "配色", type = "字体"
    var id: String { rawValue }
}

enum ElementKind: String, CaseIterable {
    case island, rollingNumber, notificationStack, likeBurst
    case skeletonSwap, progressCheck, swipeDelete, elasticToggle
    case subtleTransition, pressBounce, staggerList, shimmer
    case blurText, dialogScale, segmentSlide, cardFocus
    case buttons, badges, searchField
    case symbols, statusSymbols
    case neutrals, semantic
    case typeScale, digits
}

struct ElementItem: Identifiable, Hashable {
    var kind: ElementKind
    var title: String
    var detail: String
    var category: ElementCategory
    var id: String { kind.rawValue }
}

struct ElementSection: Identifiable {
    var category: ElementCategory
    var items: [ElementItem]
    var id: String { category.rawValue }
}

enum ElementCatalog {
    static let allLabel = "全部"
    static var filterLabels: [String] { [allLabel] + ElementCategory.allCases.map(\.rawValue) }

    static let items: [ElementItem] = [
        .init(kind: .island, title: "灵动岛展开", detail: "黑色胶囊弹性展开为通知，停留后自动收回。适合完成提示与后台状态。", category: .motion),
        .init(kind: .rollingNumber, title: "数字滚动", detail: "数值逐位滚动到目标值，位宽保持不变。适合金额、统计与计数。", category: .motion),
        .init(kind: .notificationStack, title: "通知堆叠", detail: "新通知从上方滑入，旧通知缩小后退成一叠。", category: .motion),
        .init(kind: .likeBurst, title: "点赞爆开", detail: "点亮时图标回弹，周围小圆点向外散开。", category: .motion),
        .init(kind: .skeletonSwap, title: "骨架屏换内容", detail: "加载时显示占位骨架，数据到达后淡入真实内容。", category: .motion),
        .init(kind: .progressCheck, title: "进度环完成打勾", detail: "进度环走满后转为成功色并出现对勾。", category: .motion),
        .init(kind: .swipeDelete, title: "左滑删除", detail: "列表行向左拖出删除区，确认后整行收起。", category: .motion),
        .init(kind: .elasticToggle, title: "弹性开关", detail: "圆点滑动时先拉长再回弹，底色同步过渡。", category: .motion),
        .init(kind: .subtleTransition, title: "克制过渡", detail: "只为颜色和底色加很短的过渡，几乎察觉不到但更顺滑。", category: .motion),
        .init(kind: .pressBounce, title: "按压回弹", detail: "按下轻微缩小，松开回弹，让点击更有手感。", category: .motion),
        .init(kind: .staggerList, title: "列表依次浮现", detail: "卡片按顺序上浮淡入，适合首屏和搜索结果。", category: .motion),
        .init(kind: .shimmer, title: "骨架屏流光", detail: "骨架上扫过一道光，提示内容正在加载。", category: .motion),
        .init(kind: .blurText, title: "文字模糊浮现", detail: "标题逐字由模糊变清晰，适合首屏和品牌时刻。", category: .motion),
        .init(kind: .dialogScale, title: "弹窗缩放进入", detail: "弹窗从 96% 缩放淡入，遮罩同步变暗。", category: .motion),
        .init(kind: .segmentSlide, title: "分段滑块切换", detail: "选中底块在分段之间平滑滑动。", category: .motion),
        .init(kind: .cardFocus, title: "卡片轻浮聚焦", detail: "悬停卡片轻微上浮 2 pt 并提亮边框。", category: .motion),
        .init(kind: .buttons, title: "按钮", detail: "主要、次要与安静三种按钮，统一 32 pt 高。", category: .component),
        .init(kind: .badges, title: "状态标签", detail: "五种语义状态标签，浅底深字。", category: .component),
        .init(kind: .searchField, title: "搜索框", detail: "填充式搜索框，聚焦时出现描边，可一键清除。", category: .component),
        .init(kind: .symbols, title: "常用图标", detail: "侧栏与工具栏常用的系统符号，统一线宽。", category: .icon),
        .init(kind: .statusSymbols, title: "状态图标", detail: "成功、提醒、错误与信息四类状态符号。", category: .icon),
        .init(kind: .neutrals, title: "暖灰中性色", detail: "从正文到侧栏底色的暖灰阶梯。", category: .palette),
        .init(kind: .semantic, title: "语义色", detail: "链接、成功、提醒、错误四组语义色与浅底。", category: .palette),
        .init(kind: .typeScale, title: "字号层级", detail: "页面标题到微注的五级字号。", category: .type),
        .init(kind: .digits, title: "等宽数字", detail: "统计与金额使用等宽数字，更新时不跳动。", category: .type)
    ]

    static func filter(category: String, search: String, in source: [ElementItem] = items) -> [ElementItem] {
        let key = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return source.filter { item in
            (category == allLabel || item.category.rawValue == category) &&
            (key.isEmpty || item.title.localizedCaseInsensitiveContains(key)
                || item.detail.localizedCaseInsensitiveContains(key)
                || item.category.rawValue.localizedCaseInsensitiveContains(key))
        }
    }

    static func sections(category: String, search: String) -> [ElementSection] {
        let matched = filter(category: category, search: search)
        return ElementCategory.allCases.compactMap { group in
            let items = matched.filter { $0.category == group }
            return items.isEmpty ? nil : ElementSection(category: group, items: items)
        }
    }
}

// MARK: - 页面

struct ElementsPage: View {
    @State private var category = ElementCatalog.allLabel
    @State private var search = ""
    private var sections: [ElementSection] { ElementCatalog.sections(category: category, search: search) }
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: Labs.cardWidth, maximum: Labs.cardWidth), spacing: Labs.gridGap, alignment: .topLeading)]
    }

    var body: some View {
        PageScaffold {
            LabsToolbar(title: "元素", subtitle: "动效、组件与基础规范") {
                LabsTextField(placeholder: "搜索元素", text: $search).frame(width: Labs.searchWidth)
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        LabsFilterBar(items: ElementCatalog.filterLabels, selection: $category)
                        Spacer()
                        Text("\(sections.reduce(0) { $0 + $1.items.count }) 项").font(Labs.caption).foregroundStyle(Labs.quiet)
                    }
                    LabsHint(text: "原生交互样例 · 点击或悬停播放；卡片内文字为示例内容，不读写项目数据。")
                    if sections.isEmpty {
                        LabsEmpty(symbol: "square.3.layers.3d", title: "没有匹配的元素", detail: "换个关键词，或回到全部分类。", actionTitle: "清除筛选") {
                            category = ElementCatalog.allLabel; search = ""
                        }
                    } else {
                        ForEach(sections) { section in
                            VStack(alignment: .leading, spacing: 14) {
                                Text(section.category.rawValue).font(Labs.font(13, .semibold)).foregroundStyle(Labs.muted)
                                LazyVGrid(columns: columns, alignment: .leading, spacing: Labs.gridGap) {
                                    ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                                        ElementCard(item: item).labsEntrance(index: index)
                                    }
                                }
                            }
                        }
                    }
                }.frame(maxWidth: Labs.contentMaxWidth, alignment: .leading)
                    .padding(Labs.pagePadding).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct ElementCard: View {
    var item: ElementItem
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ElementDemo(kind: item.kind)
                .frame(width: Labs.cardWidth, height: Labs.coverHeight)
                .background(Labs.paper)
                .clipShape(RoundedRectangle(cornerRadius: Labs.radiusL, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Labs.radiusL, style: .continuous).strokeBorder(Labs.hairline, lineWidth: 1))
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(Labs.font(13, .semibold)).foregroundStyle(Labs.ink)
                Text(item.detail).font(Labs.caption).foregroundStyle(Labs.quiet).lineLimit(1)
            }.padding(.top, 10).padding(.horizontal, 2)
        }.frame(width: Labs.cardWidth, alignment: .leading).help(item.detail)
    }
}

struct ElementDemo: View {
    var kind: ElementKind
    var body: some View {
        switch kind {
        case .island: IslandDemo()
        case .rollingNumber: RollingNumberDemo()
        case .notificationStack: NotificationStackDemo()
        case .likeBurst: LikeBurstDemo()
        case .skeletonSwap: SkeletonSwapDemo()
        case .progressCheck: ProgressCheckDemo()
        case .swipeDelete: SwipeDeleteDemo()
        case .elasticToggle: ElasticToggleDemo()
        case .subtleTransition: SubtleTransitionDemo()
        case .pressBounce: PressBounceDemo()
        case .staggerList: StaggerListDemo()
        case .shimmer: ShimmerDemo()
        case .blurText: BlurTextDemo()
        case .dialogScale: DialogScaleDemo()
        case .segmentSlide: SegmentSlideDemo()
        case .cardFocus: CardFocusDemo()
        case .buttons: ButtonsSpecimen()
        case .badges: BadgesSpecimen()
        case .searchField: SearchSpecimen()
        case .symbols: SymbolsSpecimen()
        case .statusSymbols: StatusSymbolsSpecimen()
        case .neutrals: NeutralsSpecimen()
        case .semantic: SemanticSpecimen()
        case .typeScale: TypeScaleSpecimen()
        case .digits: DigitsSpecimen()
        }
    }
}

// MARK: - 共用

private func replay(_ flag: Binding<Bool>) {
    var hide = Transaction()
    hide.disablesAnimations = true
    withTransaction(hide) { flag.wrappedValue = false }
    DispatchQueue.main.async { flag.wrappedValue = true }
}

private struct DemoTap<Label: View>: View {
    var action: () -> Void
    @ViewBuilder var label: Label
    var body: some View {
        Button(action: action) {
            label.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }.buttonStyle(LabsTabStyle())
    }
}

private struct ShowcasePressStyle: ButtonStyle {
    var fill: Color
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Labs.bodyMedium).foregroundStyle(Labs.white)
            .padding(.horizontal, 16).frame(height: Labs.controlHeight + 4)
            .background(fill).clipShape(RoundedRectangle(cornerRadius: Labs.radiusM, style: .continuous))
            .scaleEffect(configuration.isPressed && !reduced ? LabsMotion.showcasePressScale : 1)
            .animation(reduced ? nil : LabsMotion.elastic, value: configuration.isPressed)
    }
}

private struct SkeletonBar: View {
    var width: CGFloat
    var height: CGFloat = 8
    var body: some View { Capsule().fill(Labs.wash).frame(width: width, height: height) }
}

// MARK: - 动效样例

private struct IslandDemo: View {
    @State private var open = false
    @State private var token = 0
    @Environment(\.accessibilityReduceMotion) private var reduced
    private let closed = CGSize(width: 112, height: 34)
    private let expanded = CGSize(width: 224, height: 64)
    var body: some View {
        DemoTap(action: toggle) {
            ZStack {
                RoundedRectangle(cornerRadius: open ? Labs.radiusXL * 1.5 : closed.height / 2, style: .continuous)
                    .fill(Labs.ink)
                    .frame(width: open ? expanded.width : closed.width, height: open ? expanded.height : closed.height)
                    .shadow(color: Labs.black.opacity(0.18), radius: 10, y: 6)
                if open {
                    HStack(spacing: 10) {
                        Circle().fill(Labs.link).frame(width: 30, height: 30)
                            .overlay(Image(systemName: "checkmark").font(Labs.font(12, .semibold)).foregroundStyle(Labs.white))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("导出完成").font(Labs.font(12, .semibold))
                            Text("双宽检查已通过 · 示例").font(Labs.font(10)).foregroundStyle(Labs.white.opacity(0.6))
                        }
                        Spacer(minLength: 0)
                    }.foregroundStyle(Labs.white).padding(.horizontal, 17).frame(width: expanded.width)
                        .transition(.opacity)
                } else {
                    HStack {
                        Circle().fill(Labs.link).frame(width: 20, height: 20)
                        Spacer(minLength: 0)
                    }.padding(.horizontal, 7).frame(width: closed.width).transition(.opacity)
                }
            }
        }
    }
    private func toggle() {
        token += 1
        let current = token
        withAnimation(reduced ? nil : LabsMotion.elastic) { open = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            guard token == current else { return }
            withAnimation(reduced ? nil : LabsMotion.elastic) { open = false }
        }
    }
}

private struct RollingNumberDemo: View {
    @State private var value = 0
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        DemoTap(action: { withAnimation(reduced ? nil : LabsMotion.roll) { value = value == 0 ? 12_480 : 0 } }) {
            VStack(spacing: 6) {
                Text("本月收入（元）· 示例").font(Labs.micro).foregroundStyle(Labs.quiet)
                Text("¥\(value.formatted())").font(Labs.font(40, .bold)).monospacedDigit()
                    .contentTransition(.numericText(value: Double(value))).foregroundStyle(Labs.ink)
                Text("点击滚动").font(Labs.font(10)).foregroundStyle(Labs.quiet)
            }
        }
    }
}

private struct NotificationStackDemo: View {
    @State private var stack = [0]
    @State private var next = 1
    @Environment(\.accessibilityReduceMotion) private var reduced
    private let messages = [("原型已更新", "首页按钮改成了主色"), ("新的评论", "来自设计评审"), ("导出完成", "双宽检查已通过"), ("新任务", "整理风格规范")]
    private let tints = [Labs.warning, Labs.link, Labs.success, Labs.violet]
    var body: some View {
        DemoTap(action: push) {
            ZStack(alignment: .top) {
                ForEach(Array(stack.enumerated()), id: \.element) { depth, id in
                    card(id)
                        .scaleEffect(1 - CGFloat(depth) * 0.05, anchor: .bottom)
                        .offset(y: CGFloat(depth) * 9)
                        .opacity(1 - Double(depth) * 0.3)
                        .zIndex(Double(-depth))
                        .transition(reduced ? .opacity : .asymmetric(insertion: .offset(y: -44).combined(with: .opacity), removal: .opacity))
                }
            }.frame(maxHeight: .infinity, alignment: .top).padding(.top, 24)
        }
    }
    private func push() {
        withAnimation(reduced ? nil : LabsMotion.elastic) {
            stack.insert(next, at: 0)
            next += 1
            if stack.count > 3 { stack.removeLast() }
        }
    }
    private func card(_ id: Int) -> some View {
        let message = messages[id % messages.count]
        return HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: Labs.radiusM, style: .continuous).fill(tints[id % tints.count]).frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(message.0).font(Labs.font(12, .semibold)).foregroundStyle(Labs.ink)
                Text(message.1).font(Labs.font(10)).foregroundStyle(Labs.muted)
            }
            Spacer(minLength: 0)
        }.padding(10).frame(width: 226).background(Labs.paper)
            .clipShape(RoundedRectangle(cornerRadius: Labs.radiusL, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Labs.radiusL, style: .continuous).strokeBorder(Labs.hairline, lineWidth: 1))
            .shadow(color: Labs.black.opacity(0.06), radius: 8, y: 3)
    }
}

private struct LikeBurstDemo: View {
    @State private var liked = false
    @State private var burst = 0
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        DemoTap(action: {
            liked.toggle()
            if liked && !reduced { burst += 1 }
        }) {
            ZStack {
                if liked && burst > 0 { BurstRing().id(burst) }
                Image(systemName: liked ? "heart.fill" : "heart").font(Labs.font(40))
                    .foregroundStyle(liked ? Labs.error : Labs.ink)
                    .contentTransition(reduced ? .identity : .symbolEffect(.replace))
                    .symbolEffect(.bounce, value: reduced ? false : liked)
            }
        }
    }
}

private struct BurstRing: View {
    @State private var spread = false
    var body: some View {
        ZStack {
            ForEach(0..<8, id: \.self) { index in
                Circle().fill(index.isMultiple(of: 2) ? Labs.error : Labs.warning).frame(width: 6, height: 6)
                    .offset(x: spread ? 38 : 12)
                    .rotationEffect(.degrees(Double(index) * 45))
                    .opacity(spread ? 0 : 1)
            }
        }.onAppear { withAnimation(LabsMotion.burst) { spread = true } }
    }
}

private struct SkeletonSwapDemo: View {
    @State private var loaded = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        DemoTap(action: { withAnimation(reduced ? nil : LabsMotion.easeOut) { loaded.toggle() } }) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Circle().fill(loaded ? Labs.clay : Labs.wash).frame(width: 30, height: 30)
                    ZStack(alignment: .leading) {
                        if loaded {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("暖纸智识工作台").font(Labs.font(12, .semibold)).foregroundStyle(Labs.ink)
                                Text("3 分钟前更新 · 示例").font(Labs.font(10)).foregroundStyle(Labs.quiet)
                            }.transition(.opacity)
                        } else {
                            VStack(alignment: .leading, spacing: 6) { SkeletonBar(width: 112); SkeletonBar(width: 70, height: 6) }
                                .transition(.opacity)
                        }
                    }
                    Spacer(minLength: 0)
                }
                RoundedRectangle(cornerRadius: Labs.radiusM, style: .continuous).fill(loaded ? Labs.sand : Labs.subtle)
                    .overlay(alignment: .bottomLeading) {
                        if loaded {
                            VStack(alignment: .leading, spacing: 5) {
                                Capsule().fill(Labs.ink).frame(width: 64, height: 4)
                                Capsule().fill(Labs.ink.opacity(0.3)).frame(width: 96, height: 3)
                            }.padding(12).transition(.opacity)
                        }
                    }
                Text(loaded ? "点击回到加载态" : "点击模拟数据到达").font(Labs.font(10)).foregroundStyle(Labs.quiet)
            }.padding(16)
        }
    }
}

private struct ProgressCheckDemo: View {
    @State private var progress: CGFloat = 0
    @State private var done = false
    @State private var running = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        DemoTap(action: run) {
            VStack(spacing: 10) {
                ZStack {
                    Circle().stroke(Labs.wash, lineWidth: 5)
                    Circle().trim(from: 0, to: progress)
                        .stroke(done ? Labs.success : Labs.link, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    if done {
                        Image(systemName: "checkmark").font(Labs.font(20, .bold)).foregroundStyle(Labs.success)
                            .transition(.scale(scale: 0.5).combined(with: .opacity))
                    }
                }.frame(width: 64, height: 64)
                Text(done ? "导出完成 · 示例" : running ? "导出中…" : "点击开始").font(Labs.micro).foregroundStyle(Labs.muted)
            }
        }
    }
    private func run() {
        guard !running else { return }
        if done {
            var reset = Transaction(); reset.disablesAnimations = true
            withTransaction(reset) { done = false; progress = 0 }
            return
        }
        running = true
        withAnimation(reduced ? nil : LabsMotion.progress) { progress = 1 } completion: {
            withAnimation(reduced ? nil : LabsMotion.elastic) { done = true }
            running = false
        }
    }
}

private struct SwipeDeleteDemo: View {
    private struct Row: Identifiable, Equatable { var id: Int; var title: String; var tint: Color }
    private static let defaults = [Row(id: 0, title: "首页改版原型", tint: Labs.violet),
                                   Row(id: 1, title: "会员中心需求文档", tint: Labs.link),
                                   Row(id: 2, title: "订单列表原型", tint: Labs.warning)]
    @State private var rows = SwipeDeleteDemo.defaults
    @State private var openID: Int?
    @State private var dragID: Int?
    @State private var dragX: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduced
    private let reveal: CGFloat = 64
    private let rowHeight: CGFloat = 38

    var body: some View {
        VStack(spacing: 0) {
            if rows.isEmpty {
                Button("恢复示例") { withAnimation(reduced ? nil : LabsMotion.easeOut) { rows = Self.defaults } }
                    .buttonStyle(LabsButtonStyle(kind: .secondary))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        rowView(row)
                        if row != rows.last { Rectangle().fill(Labs.hairline).frame(height: Labs.hairlineWidth) }
                    }
                }.clipShape(RoundedRectangle(cornerRadius: Labs.radiusM, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Labs.radiusM, style: .continuous).strokeBorder(Labs.hairline, lineWidth: 1))
                    .padding(14)
                Spacer(minLength: 0)
            }
        }
    }

    private func rowView(_ row: Row) -> some View {
        ZStack(alignment: .trailing) {
            Labs.error
            Button { delete(row) } label: {
                Text("删除").font(Labs.font(12, .medium)).foregroundStyle(Labs.white)
                    .frame(width: reveal, height: rowHeight).contentShape(Rectangle())
            }.buttonStyle(LabsTabStyle())
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: Labs.radiusS, style: .continuous).fill(row.tint).frame(width: 22, height: 22)
                Text(row.title).font(Labs.font(12, .medium)).foregroundStyle(Labs.ink)
                Spacer(minLength: 0)
                Image(systemName: "chevron.left").font(Labs.font(10)).foregroundStyle(Labs.quiet)
            }.padding(.horizontal, 12).frame(height: rowHeight).background(Labs.paper)
                .offset(x: offset(for: row))
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(reduced ? nil : LabsMotion.elastic) { openID = openID == row.id ? nil : row.id } }
                .gesture(DragGesture(minimumDistance: 4)
                    .onChanged { value in dragID = row.id; dragX = value.translation.width }
                    .onEnded { value in
                        let base: CGFloat = openID == row.id ? -reveal : 0
                        withAnimation(reduced ? nil : LabsMotion.elastic) {
                            openID = base + value.translation.width < -reveal / 2 ? row.id : nil
                            dragID = nil; dragX = 0
                        }
                    })
        }.frame(height: rowHeight).clipped()
    }

    private func offset(for row: Row) -> CGFloat {
        let base: CGFloat = openID == row.id ? -reveal : 0
        guard dragID == row.id else { return base }
        return min(0, max(-reveal * 1.3, base + dragX))
    }

    private func delete(_ row: Row) {
        withAnimation(reduced ? nil : LabsMotion.easeOut) {
            rows.removeAll { $0.id == row.id }
            openID = nil
        }
    }
}

private struct ElasticToggleDemo: View {
    @State private var on = false
    @State private var stretching = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        DemoTap(action: flip) {
            HStack(spacing: 12) {
                Text("自动保存").font(Labs.caption).foregroundStyle(Labs.ink)
                ZStack(alignment: on ? .trailing : .leading) {
                    Capsule().fill(on ? Labs.ink : Labs.active).frame(width: 50, height: 28)
                    Capsule().fill(Labs.white).frame(width: stretching ? 32 : 24, height: 24)
                        .shadow(color: Labs.black.opacity(0.15), radius: 2, y: 1).padding(2)
                }
            }
        }.accessibilityLabel("自动保存示例开关").accessibilityValue(on ? "开" : "关")
    }
    private func flip() {
        withAnimation(reduced ? nil : LabsMotion.easeOutFast) { stretching = true }
        withAnimation(reduced ? nil : LabsMotion.elastic) { on.toggle() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            withAnimation(reduced ? nil : LabsMotion.elastic) { stretching = false }
        }
    }
}

private struct SubtleTransitionDemo: View {
    @State private var hovered: String?
    @Environment(\.accessibilityReduceMotion) private var reduced
    private let rows = ["需求评审 · 周三", "版本发布 · 周五", "复盘会议 · 下周一"]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows, id: \.self) { row in
                HStack {
                    Text(row).font(Labs.caption).foregroundStyle(hovered == row ? Labs.ink : Labs.muted)
                    Spacer()
                    Image(systemName: "chevron.right").font(Labs.font(10)).foregroundStyle(Labs.quiet).opacity(hovered == row ? 1 : 0)
                }.padding(.horizontal, 12).frame(height: 36)
                    .background(hovered == row ? Labs.subtle : Labs.paper)
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { hovered = row } else if hovered == row { hovered = nil }
                    }
                if row != rows.last { Rectangle().fill(Labs.hairline).frame(height: Labs.hairlineWidth) }
            }
        }.clipShape(RoundedRectangle(cornerRadius: Labs.radiusM, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Labs.radiusM, style: .continuous).strokeBorder(Labs.hairline, lineWidth: 1))
            .padding(14)
            .animation(reduced ? nil : LabsMotion.subtle, value: hovered)
    }
}

private struct PressBounceDemo: View {
    var body: some View {
        HStack(spacing: 10) {
            Button("按住试试") {}.buttonStyle(ShowcasePressStyle(fill: Labs.link))
            Button("加入购物车") {}.buttonStyle(ShowcasePressStyle(fill: Labs.ink))
        }
    }
}

private struct StaggerListDemo: View {
    @State private var shown = true
    @Environment(\.accessibilityReduceMotion) private var reduced
    private let tiles = [("用户", "1,284"), ("订单", "3,902"), ("转化率", "4.8%"), ("客单价", "¥216")]
    var body: some View {
        DemoTap(action: { replay($shown) }) {
            VStack(spacing: 8) {
                ForEach(0..<2, id: \.self) { line in
                    HStack(spacing: 8) {
                        ForEach(0..<2, id: \.self) { column in tile(line * 2 + column) }
                    }
                }
                Text("点击重播 · 示例数据").font(Labs.font(10)).foregroundStyle(Labs.quiet)
            }.padding(.horizontal, 16)
        }
    }
    private func tile(_ index: Int) -> some View {
        HStack(spacing: 6) {
            Text(tiles[index].0).foregroundStyle(Labs.muted)
            Text(tiles[index].1).foregroundStyle(Labs.ink).monospacedDigit()
            Spacer(minLength: 0)
        }.font(Labs.font(12, .medium)).padding(.horizontal, 10).frame(height: 40)
            .background(Labs.subtle).clipShape(RoundedRectangle(cornerRadius: Labs.radiusM, style: .continuous))
            .opacity(shown ? 1 : 0).offset(y: shown || reduced ? 0 : 8)
            .animation(reduced ? nil : LabsMotion.entry.delay(LabsMotion.stagger(index) * 2), value: shown)
    }
}

private struct ShimmerDemo: View {
    @State private var phase: CGFloat = -1
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        DemoTap(action: play) {
            skeleton
                .overlay {
                    GeometryReader { proxy in
                        LinearGradient(colors: [Labs.white.opacity(0), Labs.white.opacity(0.85), Labs.white.opacity(0)], startPoint: .leading, endPoint: .trailing)
                            .frame(width: proxy.size.width * 0.5)
                            .offset(x: phase * proxy.size.width)
                    }
                }
                .mask(skeleton)
                .padding(16)
        }.onHover { if $0 { play() } }
    }
    private var skeleton: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Circle().fill(Labs.wash).frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 6) { SkeletonBar(width: 120); SkeletonBar(width: 76, height: 6) }
                Spacer(minLength: 0)
            }
            RoundedRectangle(cornerRadius: Labs.radiusM, style: .continuous).fill(Labs.wash)
            SkeletonBar(width: 180, height: 6)
        }
    }
    private func play() {
        guard !reduced else { return }
        var reset = Transaction(); reset.disablesAnimations = true
        withTransaction(reset) { phase = -1 }
        DispatchQueue.main.async { withAnimation(LabsMotion.shimmer) { phase = 1.6 } }
    }
}

private struct BlurTextDemo: View {
    @State private var shown = true
    @Environment(\.accessibilityReduceMotion) private var reduced
    private let characters = Array("让灵感落地")
    var body: some View {
        DemoTap(action: { replay($shown) }) {
            VStack(spacing: 10) {
                HStack(spacing: 0) {
                    ForEach(characters.indices, id: \.self) { index in
                        Text(String(characters[index])).font(Labs.font(30, .bold)).foregroundStyle(Labs.ink)
                            .blur(radius: shown || reduced ? 0 : 10)
                            .opacity(shown ? 1 : 0)
                            .offset(y: shown || reduced ? 0 : 6)
                            .animation(reduced ? nil : LabsMotion.blurIn.delay(Double(index) * 0.08), value: shown)
                    }
                }
                Text("点击重播").font(Labs.font(10)).foregroundStyle(Labs.quiet)
            }
        }
    }
}

private struct DialogScaleDemo: View {
    @State private var presented = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        ZStack {
            LabsButton(title: "删除项目", symbol: "trash") { set(true) }
            if presented {
                Labs.black.opacity(0.28).transition(.opacity).onTapGesture { set(false) }
                VStack(alignment: .leading, spacing: 6) {
                    Text("删除这个项目？").font(Labs.font(13, .semibold)).foregroundStyle(Labs.ink)
                    Text("示例对话框，不会删除任何内容。").font(Labs.micro).foregroundStyle(Labs.muted)
                    HStack(spacing: 8) {
                        Spacer()
                        Button("取消") { set(false) }.buttonStyle(LabsButtonStyle(kind: .secondary))
                        Button("删除") { set(false) }.buttonStyle(ShowcasePressStyle(fill: Labs.error))
                    }.padding(.top, 8)
                }.padding(14).frame(width: 214).background(Labs.paper)
                    .clipShape(RoundedRectangle(cornerRadius: Labs.radiusL, style: .continuous))
                    .shadow(color: Labs.black.opacity(0.15), radius: 16, y: 6)
                    .transition(reduced ? .opacity : .scale(scale: 0.96).combined(with: .opacity))
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func set(_ value: Bool) { withAnimation(reduced ? nil : LabsMotion.easeOut) { presented = value } }
}

private struct SegmentSlideDemo: View {
    @State private var selection = "示例页面"
    var body: some View {
        LabsSegmented(items: ["示例页面", "风格卡片", "规范源码"], label: { $0 }, selection: $selection)
    }
}

private struct CardFocusDemo: View {
    var body: some View {
        HStack(spacing: 10) {
            mini("暖纸工作台", "悬停轻浮与提亮描边")
            mini("极简服务", "位移控制在 2 pt")
        }.padding(.horizontal, 14)
    }
    private func mini(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(Labs.font(12, .semibold)).foregroundStyle(Labs.ink)
            Text(detail).font(Labs.font(10)).foregroundStyle(Labs.muted).lineLimit(2)
        }.padding(12).frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
            .background(Labs.paper)
            .clipShape(RoundedRectangle(cornerRadius: Labs.radiusL, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Labs.radiusL, style: .continuous).strokeBorder(Labs.hairline, lineWidth: 1))
            .labsCardInteraction()
    }
}

// MARK: - 组件、图标、配色、字体（直接渲染现行令牌与组件）

private struct ButtonsSpecimen: View {
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                LabsButton(title: "主要", kind: .primary) {}
                LabsButton(title: "次要") {}
                LabsButton(title: "安静", kind: .quiet) {}
            }
            HStack(spacing: 8) {
                LabsButton(title: "新建", symbol: "plus", kind: .primary) {}
                LabsButton(title: "", symbol: "ellipsis", kind: .icon) {}
                LabsButton(title: "停用", kind: .secondary) {}.disabled(true)
            }
        }
    }
}

private struct BadgesSpecimen: View {
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                LabsBadge(text: "草稿", tone: .neutral)
                LabsBadge(text: "进行中", tone: .accent)
                LabsBadge(text: "已完成", tone: .success)
            }
            HStack(spacing: 6) {
                LabsBadge(text: "待确认", tone: .warning)
                LabsBadge(text: "失败", tone: .danger)
            }
        }
    }
}

private struct SearchSpecimen: View {
    @State private var text = ""
    var body: some View {
        LabsTextField(placeholder: "搜索元素", text: $text).frame(width: 210)
    }
}

private struct SymbolsSpecimen: View {
    private let names = ["folder", "doc.text", "photo", "swatchpalette", "lightbulb", "calendar",
                         "checklist", "square.grid.2x2", "point.3.connected.trianglepath.dotted", "globe", "gearshape", "person.crop.circle"]
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 10), count: 6), spacing: 14) {
            ForEach(names, id: \.self) { name in
                Image(systemName: name).font(Labs.font(15)).foregroundStyle(Labs.muted).frame(width: 30, height: 30)
                    .help(name)
            }
        }
    }
}

private struct StatusSymbolsSpecimen: View {
    private let items: [(String, String, Color, Color)] = [
        ("checkmark.circle", "成功", Labs.success, Labs.successSoft),
        ("exclamationmark.triangle", "提醒", Labs.warning, Labs.warningSoft),
        ("xmark.octagon", "错误", Labs.error, Labs.errorSoft),
        ("info.circle", "信息", Labs.link, Labs.accentSoft)]
    var body: some View {
        HStack(spacing: 14) {
            ForEach(items, id: \.1) { item in
                VStack(spacing: 6) {
                    Image(systemName: item.0).font(Labs.font(16, .medium)).foregroundStyle(item.2)
                        .frame(width: 38, height: 38).background(item.3)
                        .clipShape(RoundedRectangle(cornerRadius: Labs.radiusM, style: .continuous))
                    Text(item.1).font(Labs.font(10)).foregroundStyle(Labs.muted)
                }
            }
        }
    }
}

private struct SwatchSpecimen: View {
    var swatches: [(String, Color)]
    var body: some View {
        HStack(spacing: 8) {
            ForEach(swatches, id: \.0) { swatch in
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: Labs.radiusM, style: .continuous).fill(swatch.1).frame(width: 32, height: 44)
                        .overlay(RoundedRectangle(cornerRadius: Labs.radiusM, style: .continuous).strokeBorder(Labs.hairline, lineWidth: 1))
                    Text(swatch.0).font(Labs.font(10)).foregroundStyle(Labs.muted)
                }
            }
        }
    }
}

private struct NeutralsSpecimen: View {
    var body: some View {
        SwatchSpecimen(swatches: [("墨色", Labs.ink), ("次文", Labs.muted), ("弱文", Labs.quiet),
                                  ("选中", Labs.active), ("填充", Labs.wash), ("侧栏", Labs.sidebar)])
    }
}

private struct SemanticSpecimen: View {
    private let pairs: [(String, Color, Color)] = [
        ("链接", Labs.link, Labs.accentSoft), ("成功", Labs.success, Labs.successSoft),
        ("提醒", Labs.warning, Labs.warningSoft), ("错误", Labs.error, Labs.errorSoft)]
    var body: some View {
        HStack(spacing: 12) {
            ForEach(pairs, id: \.0) { pair in
                VStack(spacing: 6) {
                    VStack(spacing: 0) {
                        pair.1.frame(width: 40, height: 30)
                        pair.2.frame(width: 40, height: 20)
                    }.clipShape(RoundedRectangle(cornerRadius: Labs.radiusM, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Labs.radiusM, style: .continuous).strokeBorder(Labs.hairline, lineWidth: 1))
                    Text(pair.0).font(Labs.font(10)).foregroundStyle(Labs.muted)
                }
            }
        }
    }
}

private struct TypeScaleSpecimen: View {
    private let rows: [(String, Font, String)] = [
        ("页面标题", Labs.pageTitle, "24"), ("标题", Labs.title, "16"), ("正文", Labs.body, "13"),
        ("说明", Labs.caption, "12"), ("微注", Labs.micro, "11")]
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(rows, id: \.0) { row in
                HStack(alignment: .firstTextBaseline) {
                    Text(row.0).font(row.1).foregroundStyle(Labs.ink)
                    Spacer()
                    Text(row.2).font(Labs.font(10)).monospacedDigit().foregroundStyle(Labs.quiet)
                }
            }
        }.padding(.horizontal, 22)
    }
}

private struct DigitsSpecimen: View {
    @State private var value = 12_480
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        DemoTap(action: { withAnimation(reduced ? nil : LabsMotion.roll) { value = value == 12_480 ? 98_105 : 12_480 } }) {
            VStack(spacing: 8) {
                Text("¥\(value.formatted()).00").font(Labs.font(26, .semibold)).monospacedDigit()
                    .contentTransition(.numericText(value: Double(value))).foregroundStyle(Labs.ink)
                Text("11:11  ·  88:88").font(Labs.font(14, .medium)).monospacedDigit().foregroundStyle(Labs.muted)
                Text("点击更新 · 示例").font(Labs.font(10)).foregroundStyle(Labs.quiet)
            }
        }
    }
}
