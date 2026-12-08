import SwiftUI

struct StyleGuidePage: View {
    @EnvironmentObject private var model: AppModel
    @State private var selection = "设计"
    @State private var query = ""
    private let tabs = ["控件", "动效", "令牌", "布局"]
    var body: some View {
        PageContainer {
            LabsToolbar(title: "界面与动效", subtitle: "原生组件 · 交互预览") {
                LabsFilterBar(items: tabs, selection: $model.styleGuideTab)
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    switch model.styleGuideTab {
                    case "动效": motion
                    case "令牌": tokens
                    case "布局": layout
                    default: controls
                    }
                    LabsHint(text: "尺寸参考已有实机基线；动效为近似调校，尚未完成逐帧对照。组件响应系统「减少动态效果」。")
                }.frame(maxWidth: Labs.contentMaxWidth, alignment: .leading)
                    .padding(Labs.pagePadding).frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }
    private var controls: some View {
        VStack(spacing: 20) {
            LabsPanel {
                LabsSectionHeader("动作", subtitle: "统一悬停、按压、键盘焦点与禁用态")
                HStack(spacing: 10) {
                    LabsButton(title: "新建项目", symbol: "plus", kind: .primary) { model.showNewProject = true }
                    LabsButton(title: "次要操作") { model.show("这是界面交互示例") }
                    LabsButton(title: "更多操作", kind: .quiet) { model.show("这是界面交互示例") }
                    LabsButton(title: "不可用", kind: .primary) {}.disabled(true)
                }.padding(.top, 20)
            }.labsEntrance()
            LabsPanel {
                LabsSectionHeader("筛选与输入", subtitle: "浅填充搜索 · 焦点描边 · 平滑选中反馈")
                HStack(spacing: 20) {
                    LabsSegmented(items: ["设计", "素材", "风格"], label: { $0 }, selection: $selection)
                    LabsTextField(placeholder: "试试搜索或清除", text: $query).frame(width: 230)
                }.padding(.top, 20)
                HStack(spacing: 8) {
                    LabsBadge(text: "未连接")
                    LabsBadge(text: "进行中", tone: .accent)
                    LabsBadge(text: "完成", tone: .success)
                    LabsBadge(text: "需要注意", tone: .warning)
                    LabsBadge(text: "失败", tone: .danger)
                }.padding(.top, 18)
            }.labsEntrance(index: 1)
            LabsPanel {
                LabsSectionHeader("信息与反馈", subtitle: "减少整面板的装饰，让内容保持主次")
                LabsHint(text: "示例不会写入文件，也不会发起网络请求。")
                LabsButton(title: "预览轻提示", symbol: "text.bubble") { model.show("这是界面示例，未执行真实任务") }.padding(.top, 8)
            }.labsEntrance(index: 2)
        }
    }
    private var motion: some View {
        VStack(alignment: .leading, spacing: 18) {
            LabsSectionHeader("轻、短、可预期", subtitle: "点击卡片中的控件，预览真实 SwiftUI 反馈")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Labs.cardWidth), spacing: Labs.gridGap)], alignment: .leading, spacing: 24) {
                ForEach(MotionDemo.Kind.allCases) { kind in MotionDemo(kind: kind).labsEntrance(index: kind.rawValue) }
            }
        }
    }
    private var tokens: some View {
        VStack(spacing: 20) {
            LabsPanel {
                LabsSectionHeader("中性色与功能色", subtitle: "暖灰侧栏、白色画布，蓝色仅用于焦点与状态")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 16)], spacing: 16) {
                    ForEach(Array([( "正文", Labs.ink), ("次要", Labs.muted), ("留白", Labs.paper), ("侧栏", Labs.sidebar), ("填充", Labs.wash), ("选中", Labs.active), ("描边", Labs.hairline), ("焦点", Labs.link)].enumerated()), id: \.offset) { _, item in
                        VStack(alignment: .leading, spacing: 8) {
                            RoundedRectangle(cornerRadius: Labs.radiusM).fill(item.1).frame(height: 48)
                                .overlay(RoundedRectangle(cornerRadius: Labs.radiusM).strokeBorder(Labs.hairline, lineWidth: 1))
                            Text(item.0).font(Labs.caption).foregroundStyle(Labs.muted)
                        }
                    }
                }.padding(.top, 20)
            }
            LabsPanel {
                LabsSectionHeader("文字阶梯", subtitle: "以系统字体呈现，避免所有标题都使用粗体")
                VStack(alignment: .leading, spacing: 16) {
                    Text("设计，让想法发生").font(Labs.pageTitle)
                    Text("页面标题 · 16 / semibold").font(Labs.title)
                    Text("正文 · 13 / regular").font(Labs.body)
                    Text("辅助说明 · 12 / regular").font(Labs.caption).foregroundStyle(Labs.muted)
                    Text("分组与元信息 · 11 / medium").font(Labs.groupLabel).foregroundStyle(Labs.quiet)
                }.foregroundStyle(Labs.ink).padding(.top, 20)
            }
        }
    }
    private var layout: some View {
        LabsPanel {
            LabsSectionHeader("一套页面骨架", subtitle: "PageScaffold 统一外壳，页面只组织业务内容")
            VStack(spacing: 0) {
                metric("侧栏", "188 pt · 行高 30 pt · 内缩 10 pt")
                metric("页头", "64 pt · 标题与动作垂直居中")
                metric("内容", "边距 28 pt · 网格间距 20 pt")
                metric("控件", "32 pt · 搜索框浅填充 · 圆角 8 pt")
                metric("卡片", "封面 148 pt · 圆角 12 pt · 轻描边")
                metric("动效", "120 ms 悬停 · 220 ms 分段 · 240 ms 提示")
            }.padding(.top, 16)
        }
    }
    private func metric(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key).font(Labs.bodyMedium).foregroundStyle(Labs.ink).frame(width: 90, alignment: .leading)
            Text(value).font(Labs.caption).foregroundStyle(Labs.muted)
            Spacer()
        }.frame(height: Labs.listRowHeight)
            .overlay(alignment: .bottom) { Rectangle().fill(Labs.hairline).frame(height: Labs.hairlineWidth) }
    }
}

// 不自动循环播放，避免页面成为持续移动的展示墙。
private struct MotionDemo: View {
    enum Kind: Int, CaseIterable, Identifiable {
        case press, segment, count, stack, progress, reveal, toggle, hover
        var id: Int { rawValue }
        var title: String { ["按压反馈", "分段滑块", "数字过渡", "通知堆叠", "进度完成", "内容渐入", "状态切换", "卡片轻浮"][rawValue] }
        var detail: String { ["按住微缩，松开回到原位", "选中底板平滑移动", "数值更新，而不是整行跳动", "新消息进入，旧消息轻退", "从进度环过渡到完成状态", "按顺序出现，保持阅读方向", "短距离形变与颜色过渡", "悬停提亮边框，上移 2 pt"][rawValue] }
    }
    let kind: Kind
    @State private var active = false
    @State private var count = 1284
    @State private var selected = "页面"
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ZStack {
                RoundedRectangle(cornerRadius: Labs.radiusL).fill(Labs.paper)
                demo.padding(16)
            }.frame(height: Labs.coverHeight)
                .overlay(RoundedRectangle(cornerRadius: Labs.radiusL).strokeBorder(Labs.hairline, lineWidth: 1))
            Text(kind.title).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
            Text(kind.detail).font(Labs.micro).foregroundStyle(Labs.muted).lineLimit(1)
        }
    }
    @ViewBuilder private var demo: some View {
        switch kind {
        case .press:
            LabsButton(title: "按住试试", kind: .primary) {}.accessibilityIdentifier("motion.press")
        case .segment:
            LabsSegmented(items: ["页面", "风格", "代码"], label: { $0 }, selection: $selected)
        case .count:
            Button {
                withAnimation(reduced ? nil : LabsMotion.entry) { count = count == 1284 ? 3902 : 1284 }
            } label: {
                VStack(spacing: 8) {
                    Text("本月访问 · 点击更新").font(Labs.micro).foregroundStyle(Labs.quiet)
                    Text(count.formatted()).font(Labs.font(32, .semibold)).monospacedDigit()
                        .contentTransition(.numericText()).foregroundStyle(Labs.ink)
                }
            }.buttonStyle(.plain)
        case .stack:
            Button { animate { active.toggle() } } label: {
                ZStack {
                    notification("设计反馈", symbol: "text.bubble").scaleEffect(0.90).offset(y: 12).opacity(0.4)
                    notification("版本已保存", symbol: "doc").scaleEffect(0.95).offset(y: 6).opacity(0.7)
                    notification(active ? "新反馈已到达" : "点击查看反馈", symbol: "bell")
                        .id(active).transition(reduced ? .opacity : .offset(y: -12).combined(with: .opacity))
                }
            }.buttonStyle(.plain)
        case .progress:
            Button { animate { active.toggle() } } label: {
                VStack(spacing: 9) {
                    ZStack {
                        Circle().stroke(Labs.wash, lineWidth: 4)
                        Circle().trim(from: 0, to: active ? 1 : 0.27).stroke(active ? Labs.success : Labs.link, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
                        Image(systemName: active ? "checkmark" : "arrow.down").font(Labs.font(16, .medium)).foregroundStyle(active ? Labs.success : Labs.muted)
                            .contentTransition(reduced ? .identity : .symbolEffect(.replace))
                    }.frame(width: 46, height: 46)
                    Text(active ? "示例已完成 · 再试一次" : "点击模拟完成").font(Labs.micro).foregroundStyle(Labs.muted)
                }
            }.buttonStyle(.plain)
        case .reveal:
            VStack(spacing: 8) {
                HStack { Text("内容预览").font(Labs.micro).foregroundStyle(Labs.quiet); Spacer(); Button("重播") { animate { active.toggle() } }.buttonStyle(.plain).font(Labs.micro).foregroundStyle(Labs.link) }
                ForEach(0..<3) { index in
                    HStack { Circle().fill(Labs.wash).frame(width: 18, height: 18); Capsule().fill(Labs.wash).frame(height: 5); Spacer(minLength: CGFloat(index * 18)) }
                        .opacity(active ? 1 : 0.25).offset(y: active || reduced ? 0 : 5)
                        .animation(reduced ? nil : LabsMotion.entry.delay(LabsMotion.stagger(index)), value: active)
                }
            }.frame(maxWidth: 200)
        case .toggle:
            Toggle("自动保存示例", isOn: $active).toggleStyle(.switch).font(Labs.caption)
                .tint(Labs.ink).fixedSize().animation(reduced ? nil : LabsMotion.press, value: active)
        case .hover:
            VStack(alignment: .leading, spacing: 7) {
                Text("暖纸设计工作台").font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                Text("悬停查看轻浮反馈").font(Labs.micro).foregroundStyle(Labs.muted)
            }.padding(18).background(Labs.subtle).clipShape(RoundedRectangle(cornerRadius: Labs.radiusL)).labsCardInteraction()
        }
    }
    private func animate(_ change: () -> Void) { withAnimation(reduced ? nil : LabsMotion.entry, change) }
    private func notification(_ text: String, symbol: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).font(Labs.caption).foregroundStyle(Labs.link)
                .frame(width: 28, height: 28).background(Labs.accentSoft).clipShape(RoundedRectangle(cornerRadius: Labs.radiusM))
            VStack(alignment: .leading, spacing: 3) {
                Text(text).font(Labs.font(12, .medium)).foregroundStyle(Labs.ink)
                Text("交互示例 · 不发送通知").font(Labs.font(10)).foregroundStyle(Labs.quiet)
            }
            Spacer(minLength: 0)
        }.padding(10).frame(maxWidth: 230).background(Labs.paper)
            .clipShape(RoundedRectangle(cornerRadius: Labs.radiusL))
            .overlay(RoundedRectangle(cornerRadius: Labs.radiusL).strokeBorder(Labs.hairline, lineWidth: 1))
            .shadow(color: Labs.black.opacity(0.035), radius: 6, y: 3)
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: WorkspaceStore
    @EnvironmentObject private var model: AppModel
    @State private var tab = "通用"
    @ObservedObject private var alphaCenter = AlphaAccountCenter.shared
    private let tabs: [(String, String)] = [("通用", "slider.horizontal.3"), ("模型", "cpu"), ("账号", "person.crop.circle"), ("团队", "person.2"), ("浏览器", "safari"), ("诊断", "stethoscope")]
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("设置").font(Labs.title).foregroundStyle(Labs.ink).padding(.horizontal, 10).padding(.top, 20).padding(.bottom, 18)
                ForEach(tabs, id: \.0) { item in
                    LabsSidebarRow(title: item.0, symbol: item.1, selected: tab == item.0, badge: nil) { tab = item.0 }
                }
                Spacer()
                Text("Labs Design\n原生界面预览").font(Labs.micro).foregroundStyle(Labs.quiet).lineSpacing(4).padding(10)
            }.padding(12).frame(width: 168).background(Labs.sidebar)
            Rectangle().fill(Labs.hairline).frame(width: Labs.hairlineWidth)
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tab).font(Labs.title).foregroundStyle(Labs.ink)
                    Text("原生设置预览 · 尚未接入持久化配置").font(Labs.micro).foregroundStyle(Labs.muted)
                }
                LabsPanel {
                    settingsContent
                }
                LabsHint(text: "此处只展示配置层级。不会修改账号、模型密钥或系统设置。")
                Spacer()
            }.padding(28).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Labs.paper)
        }.frame(width: Labs.settingsWidth, height: Labs.settingsHeight).preferredColorScheme(.light)
            // 画布「Alpha 访问」与属性栏提示请求打开「账号」页（PC11 集成接线）。
            .onReceive(alphaCenter.$settingsTabRequest) { request in
                guard let request else { return }
                tab = request
                alphaCenter.clearTabRequest()
            }
    }
    @ViewBuilder private var settingsContent: some View {
        switch tab {
        case "通用":
            settingRow("外观", "浅色 · 本轮固定")
            Divider().overlay(Labs.hairline).padding(.vertical, 16)
            settingRow("数据来源", store.sourceLabel)
            HStack { Text("\(store.projects.count) 个项目").font(Labs.micro).foregroundStyle(Labs.quiet); Spacer(); LabsButton(title: "重新读取") { store.load(); model.show("已重新读取工作区") } }.padding(.top, 16)
        case "模型": settingRow("默认模型", "未配置"); description("模型选择与密钥输入将在账号能力接入后提供。")
        case "账号": AlphaSettingsView()
        case "团队": settingRow("共享状态", "未开启"); description("团队加入与共享排期尚未接入；不展示虚构的成员身份。")
        case "浏览器": settingRow("内容渲染", "系统 WebKit"); description("WebKit 只渲染设计内容或抓取网页，不承载应用界面。抓取降级策略仍待业务验收。")
        default:
            settingRow("应用", "0.3.0 · 原生预览")
            description("SwiftUI / AppKit · 无 Node 侧车。画布、运行、抓取与网站导出尚未接入。")
        }
    }
    private func settingRow(_ label: String, _ value: String) -> some View {
        HStack { Text(label).font(Labs.bodyMedium).foregroundStyle(Labs.ink); Spacer(); Text(value).font(Labs.caption).foregroundStyle(Labs.muted) }
    }
    private func description(_ text: String) -> some View { Text(text).font(Labs.caption).foregroundStyle(Labs.muted).lineSpacing(5).fixedSize(horizontal: false, vertical: true).padding(.top, 16) }
}
