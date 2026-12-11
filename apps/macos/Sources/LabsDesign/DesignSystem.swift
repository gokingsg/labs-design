import SwiftUI

// T42：共享令牌。尺寸来自 E3/E4 实机基线；动效为设计系统近似，非逐帧复刻。
enum Labs {
    static let ink = Color(hex: 0x242321)
    static let muted = Color(hex: 0x75736E)
    static let quiet = Color(hex: 0xA3A19A)
    static let paper = Color(hex: 0xFFFFFF)
    static let sidebar = Color(hex: 0xFAF9F7)
    static let wash = Color(hex: 0xF1EFEB)
    static let subtle = Color(hex: 0xF7F6F3)
    static let active = Color(hex: 0xE9E7E2)
    static let hairline = Color(hex: 0xE8E6E1)
    static let link = Color(hex: 0x1861FF)
    static let accentSoft = Color(hex: 0xEEF3FF)
    static let error = Color(hex: 0xA04742)
    static let success = Color(hex: 0x3E7559)
    static let warning = Color(hex: 0x936824)
    static let successSoft = Color(hex: 0xEDF5EF)
    static let warningSoft = Color(hex: 0xFAF3E6)
    static let errorSoft = Color(hex: 0xFAEFED)
    static let clay = Color(hex: 0xB89579)
    static let sand = Color(hex: 0xE9E1D6)
    static let navy = Color(hex: 0x202A3E)
    static let violet = Color(hex: 0x7565AA)
    static let white = Color.white
    static let black = Color.black
    static let clear = Color.clear
    static let radiusXS: CGFloat = 4
    static let radiusS: CGFloat = 6
    static let radiusM: CGFloat = 8
    static let radiusL: CGFloat = 12
    static let radiusXL: CGFloat = 16
    static let pagePadding: CGFloat = 28
    static let toolbarHeight: CGFloat = 64
    // PC13 节点解剖；节点框及内缩在 GraphCanvasTheme 提供独立镜像。
    static let nodeRadius = radiusXL
    static let nodeInset: CGFloat = 16
    static let nodeFooterGap = nodeInset
    static let nodePreviewMinimumHeight: CGFloat = 120
    static let nodePromptMinimumHeight: CGFloat = 200
    static let nodeThumbnailHeight: CGFloat = 88
    /// 从节点库放到画布的节点最小宽度：网页版 208 宽放不下节点体内容（用户实测 2026-12-09）。
    static let nodePlacedMinimumWidth: CGFloat = 360
    /// 候选图在节点内的预览：用户实测 88 太小（2026-12-09），按两列宽图排版。
    static let nodeCandidateHeight: CGFloat = 150
    static let nodeCandidateMinimumWidth: CGFloat = 150
    static let nodeCandidateCheckSize: CGFloat = 22
    static let nodeCandidateSelectedStroke: CGFloat = 2
    static let controlHeight: CGFloat = 32
    static let rowHeight: CGFloat = 30
    static let listRowHeight: CGFloat = 48
    static let sidebarWidth: CGFloat = 188
    static let gridGap: CGFloat = 20
    static let cardWidth: CGFloat = 270
    static let coverHeight: CGFloat = 148
    static let searchWidth: CGFloat = 190
    static let contentMaxWidth: CGFloat = 1120
    static let narrowWidth: CGFloat = 764
    static let titlebarInset: CGFloat = 28
    static let hairlineWidth: CGFloat = 0.5
    static let pageBottom: CGFloat = 40
    static let sheetWidth: CGFloat = 760
    static let sheetHeight: CGFloat = 690
    static let settingsWidth: CGFloat = 760
    static let settingsHeight: CGFloat = 540
    static func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }
    static let pageTitle = font(24, .semibold)
    static let title = font(16, .semibold)
    static let body = font(13)
    static let bodyMedium = font(13, .medium)
    static let caption = font(12)
    /// 网站画布画板按网站实际字号绘制（docs/22a「字号与按钮」，editorial 换算值；画板整体再按缩放显示）。
    static func siteHeading(_ level: String, mobile: Bool) -> Font {
        switch level {
        case "h1": font(mobile ? 40 : 56, .bold)
        case "h2": font(mobile ? 28 : 36, .bold)
        default: font(mobile ? 20 : 22, .semibold)
        }
    }
    static let siteLead = font(20)
    static let siteBody = font(16)
    static let siteSmall = font(14)
    static let siteEyebrow = font(14, .bold)
    static func siteQuote(mobile: Bool) -> Font { font(mobile ? 28 : 36, .semibold).italic() }
    static let siteButton = font(15, .semibold)
    static let siteLink = font(16, .medium)
    static let siteStrong = font(16, .semibold)
    static let micro = font(11)
    static let groupLabel = font(11, .medium)
    /// 节点内多行输入框（AppKit 文本视图）的字号与行高，与 body 一致。
    static let bodySize: CGFloat = 13
    static let editorLineHeight: CGFloat = 20
    /// 专业画布左侧栏（参考 Weavy，2026-12-10）：窄图标栏 + 可收起的节点卡片面板。
    static let canvasRailWidth: CGFloat = 64
    static let canvasRailItemWidth: CGFloat = 52
    static let canvasPanelWidth: CGFloat = 272
    static let canvasTileHeight: CGFloat = 84
    static let canvasRailIcon = font(18)
    static let canvasPanelSlide: Double = 0.2
    /// 候选图右上角的选用勾。
    static let nodeCandidateCheck = font(17, .medium)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 255) / 255,
                  green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255, opacity: 1)
    }
}

enum LabsMotion {
    static let fast = 0.20
    static let base = 0.30
    static let slow = 0.46
    static let tap = 0.22
    static let easeOut = Animation.timingCurve(0.2, 0, 0, 1, duration: base)
    static let easeOutFast = Animation.timingCurve(0.2, 0, 0, 1, duration: fast)
    static let press = Animation.spring(response: 0.38, dampingFraction: 0.9)
    static let hover = Animation.easeInOut(duration: 0.32)
    static let segmented = Animation.easeInOut(duration: 0.34)
    static let toast = Animation.easeInOut(duration: 0.32)
    static let entry = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: slow)
    static let hoverLift: CGFloat = 2
    static let pressScale: CGFloat = 0.99
    // 元素库样例专用：幅度大于全局交互，仅在展示卡内使用。
    static let elastic = Animation.spring(response: 0.42, dampingFraction: 0.72)
    static let roll = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.9)
    static let burst = Animation.easeOut(duration: 0.55)
    static let progress = Animation.easeInOut(duration: 1.1)
    static let shimmer = Animation.linear(duration: 1.1).repeatCount(2, autoreverses: false)
    static let blurIn = Animation.easeOut(duration: 0.5)
    static let subtle = Animation.easeOut(duration: 0.12)
    static let showcasePressScale: CGFloat = 0.95
    static func stagger(_ index: Int) -> Double { Double(min(max(index, 0), 8)) * 0.035 }
}

struct LabsButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, quiet, icon }
    var kind: Kind = .secondary
    var fullWidth = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Labs.bodyMedium)
            .foregroundStyle(kind == .primary ? Labs.white : Labs.ink)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.horizontal, kind == .icon ? 0 : 12)
            .frame(width: kind == .icon ? Labs.controlHeight : nil, height: Labs.controlHeight)
            .background(background(pressed: configuration.isPressed))
            .clipShape(RoundedRectangle(cornerRadius: Labs.radiusM, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Labs.radiusM, style: .continuous)
                .strokeBorder(kind == .secondary ? Labs.hairline : Labs.clear, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: Labs.radiusM))
            .scaleEffect(configuration.isPressed && !reduceMotion ? LabsMotion.pressScale : 1)
            .opacity(enabled ? 1 : 0.4)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : LabsMotion.press, value: configuration.isPressed)
            .animation(reduceMotion ? nil : LabsMotion.easeOutFast, value: hovered)
    }
    private func background(pressed: Bool) -> Color {
        switch kind {
        case .primary: return pressed ? Labs.ink.opacity(0.82) : hovered ? Labs.ink.opacity(0.9) : Labs.ink
        case .secondary: return pressed ? Labs.active : hovered ? Labs.subtle : Labs.paper
        case .quiet, .icon: return pressed ? Labs.active : hovered ? Labs.wash : Labs.wash.opacity(0)
        }
    }
}

struct LabsButton: View {
    var title: String
    var symbol: String?
    var kind: LabsButtonStyle.Kind = .secondary
    var fullWidth = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(Labs.font(12, .medium)) }
                if !title.isEmpty { Text(title).lineLimit(1) }
            }
        }
        .buttonStyle(LabsButtonStyle(kind: kind, fullWidth: fullWidth))
        .accessibilityLabel(title.isEmpty ? (symbol ?? "操作") : title)
    }
}

struct LabsPanel<Content: View>: View {
    var tinted: Bool
    var padding: CGFloat
    private let content: Content
    init(tinted: Bool = false, padding: CGFloat = 20, @ViewBuilder content: () -> Content) {
        self.tinted = tinted; self.padding = padding; self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(tinted ? Labs.subtle : Labs.paper)
            .clipShape(RoundedRectangle(cornerRadius: Labs.radiusL, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Labs.radiusL, style: .continuous).strokeBorder(Labs.hairline, lineWidth: 1))
    }
}

struct LabsSectionHeader<Trailing: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing
    init(_ title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title; self.subtitle = subtitle; self.trailing = trailing()
    }
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Labs.font(14, .semibold)).foregroundStyle(Labs.ink)
                if let subtitle { Text(subtitle).font(Labs.caption).foregroundStyle(Labs.muted) }
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

struct LabsBadge: View {
    enum Tone { case neutral, accent, success, warning, danger }
    var text: String
    var tone: Tone = .neutral
    var body: some View {
        Text(text).font(Labs.micro).foregroundStyle(foreground)
            .padding(.horizontal, 7).frame(height: 22)
            .background(background).clipShape(Capsule())
    }
    private var foreground: Color {
        switch tone {
        case .neutral: return Labs.muted
        case .accent: return Labs.link
        case .success: return Labs.success
        case .warning: return Labs.warning
        case .danger: return Labs.error
        }
    }
    private var background: Color {
        switch tone {
        case .neutral: return Labs.wash
        case .accent: return Labs.accentSoft
        case .success: return Labs.successSoft
        case .warning: return Labs.warningSoft
        case .danger: return Labs.errorSoft
        }
    }
}

struct LabsChip: View {
    var text: String
    var selected = false
    var action: () -> Void = {}
    var body: some View {
        Button(action: action) {
            Text(text).font(Labs.caption).foregroundStyle(selected ? Labs.ink : Labs.muted)
                .padding(.horizontal, 12).frame(height: Labs.controlHeight)
                .background(Labs.wash.opacity(selected ? 1 : 0)).clipShape(Capsule())
        }.buttonStyle(LabsPlainPressStyle())
    }
}

struct LabsPlainPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.95 : 1)
            .scaleEffect(configuration.isPressed && !reduced ? LabsMotion.pressScale : 1)
            .animation(reduced ? nil : LabsMotion.press, value: configuration.isPressed)
    }
}

// Tab 不使用系统 plain 按下变暗，也不缩放文字；只让选中底板移动。
struct LabsTabStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

// 选中底块：整组只有一个底块视图，按选中项的锚点移动与伸缩。
// 不用 matchedGeometryEffect + 条件插入，否则会变成「旧块淡出、新块淡入」两个视图交替。
struct LabsSelectionAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>?
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

private struct LabsSlidingIndicator<Indicator: View>: ViewModifier {
    @ViewBuilder var indicator: Indicator
    func body(content: Content) -> some View {
        content.backgroundPreferenceValue(LabsSelectionAnchorKey.self) { anchor in
            GeometryReader { proxy in
                if let anchor {
                    let rect = proxy[anchor]
                    indicator.frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
                }
            }
        }
    }
}

extension View {
    func labsSelectionAnchor(_ selected: Bool) -> some View {
        anchorPreference(key: LabsSelectionAnchorKey.self, value: .bounds) { selected ? $0 : nil }
    }
    func labsSlidingIndicator<Indicator: View>(@ViewBuilder _ indicator: () -> Indicator) -> some View {
        modifier(LabsSlidingIndicator(indicator: indicator))
    }
}

struct LabsSegmented<Value: Hashable>: View {
    var items: [Value]
    var label: (Value) -> String
    @Binding var selection: Value
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.self) { item in
                Button { selection = item } label: {
                    Text(label(item)).font(Labs.font(12, .medium))
                        .foregroundStyle(selection == item ? Labs.ink : Labs.muted)
                        .padding(.horizontal, 12).frame(height: 28)
                        .contentShape(Rectangle())
                }.buttonStyle(LabsTabStyle())
                    .labsSelectionAnchor(selection == item)
                    .accessibilityAddTraits(selection == item ? .isSelected : [])
            }
        }
        .labsSlidingIndicator {
            RoundedRectangle(cornerRadius: Labs.radiusS, style: .continuous).fill(Labs.paper)
                .shadow(color: Labs.black.opacity(0.06), radius: 1, y: 1)
        }
        .padding(2).background(Labs.wash)
        .clipShape(RoundedRectangle(cornerRadius: Labs.radiusM))
        .animation(reduced ? nil : LabsMotion.segmented, value: selection)
    }
}

struct LabsFilterBar: View {
    var items: [String]
    @Binding var selection: String
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        HStack(spacing: 3) {
            ForEach(items, id: \.self) { item in
                Button { selection = item } label: {
                    Text(item).font(Labs.font(12, .medium))
                        .foregroundStyle(selection == item ? Labs.ink : Labs.muted)
                        .padding(.horizontal, 12).frame(height: Labs.controlHeight)
                        .contentShape(Capsule())
                }.buttonStyle(LabsTabStyle())
                    .labsSelectionAnchor(selection == item)
                    .accessibilityAddTraits(selection == item ? .isSelected : [])
            }
        }
        .labsSlidingIndicator { Capsule().fill(Labs.wash) }
        .animation(reduced ? nil : LabsMotion.segmented, value: selection)
    }
}

struct LabsEmpty: View {
    var symbol: String
    var title: String
    var detail: String
    var actionTitle: String?
    var action: (() -> Void)?
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(Labs.font(24, .light)).foregroundStyle(Labs.quiet)
                .frame(width: 56, height: 56).background(Labs.subtle).clipShape(RoundedRectangle(cornerRadius: Labs.radiusXL))
            Text(title).font(Labs.font(14, .medium)).foregroundStyle(Labs.ink)
            Text(detail).font(Labs.caption).foregroundStyle(Labs.muted).multilineTextAlignment(.center)
            if let actionTitle, let action { LabsButton(title: actionTitle, action: action).padding(.top, 8) }
        }.frame(maxWidth: .infinity).padding(.vertical, 64)
    }
}

struct LabsHint: View {
    var text: String
    var symbol = "info.circle"
    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: symbol).font(Labs.micro).padding(.top, 1)
            Text(text).font(Labs.micro).fixedSize(horizontal: false, vertical: true)
        }.foregroundStyle(Labs.muted).padding(.vertical, 8)
    }
}

struct LabsToast: View {
    var text: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle").foregroundStyle(Labs.quiet)
            Text(text).foregroundStyle(Labs.ink).lineLimit(2)
        }.font(Labs.caption).padding(.horizontal, 16).padding(.vertical, 12)
            .background(Labs.paper).clipShape(RoundedRectangle(cornerRadius: Labs.radiusL))
            .overlay(RoundedRectangle(cornerRadius: Labs.radiusL).strokeBorder(Labs.hairline, lineWidth: 1))
            .shadow(color: Labs.black.opacity(0.09), radius: 18, y: 5).frame(maxWidth: 460)
            .accessibilityElement(children: .combine)
    }
}

struct LabsToolbar<Actions: View>: View {
    var title: String
    var subtitle: String?
    @ViewBuilder var actions: Actions
    init(title: String, subtitle: String? = nil, @ViewBuilder actions: () -> Actions) {
        self.title = title; self.subtitle = subtitle; self.actions = actions()
    }
    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Labs.title).foregroundStyle(Labs.ink)
                if let subtitle { Text(subtitle).font(Labs.micro).foregroundStyle(Labs.muted).lineLimit(1) }
            }.layoutPriority(1)
            Spacer(minLength: 8)
            HStack(spacing: 8) { actions }.fixedSize(horizontal: true, vertical: false)
        }.padding(.horizontal, Labs.pagePadding).frame(height: Labs.toolbarHeight)
            .background(Labs.paper)
            .overlay(alignment: .bottom) { Rectangle().fill(Labs.hairline).frame(height: Labs.hairlineWidth) }
    }
}

struct LabsTextField: View {
    var placeholder: String
    @Binding var text: String
    var symbol: String? = "magnifyingglass"
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 7) {
            if let symbol { Image(systemName: symbol).font(Labs.caption).foregroundStyle(Labs.quiet) }
            TextField(placeholder, text: $text).textFieldStyle(.plain).font(Labs.caption)
                .foregroundStyle(Labs.ink).focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").font(Labs.micro).foregroundStyle(Labs.quiet) }
                    .buttonStyle(.plain).accessibilityLabel("清除搜索")
            }
        }.padding(.horizontal, 10).frame(height: Labs.controlHeight)
            .background(Labs.wash)
            .clipShape(RoundedRectangle(cornerRadius: Labs.radiusM))
            .overlay(RoundedRectangle(cornerRadius: Labs.radiusM).strokeBorder(focused ? Labs.link.opacity(0.5) : Labs.clear, lineWidth: 1.5))
    }
}

struct LabsSidebarRow: View {
    var title: String
    var symbol: String
    var selected: Bool
    var badge: String?
    var action: () -> Void
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(Labs.font(13, .regular)).frame(width: 17)
                    .foregroundStyle(selected ? Labs.ink : Labs.muted)
                Text(title).font(Labs.font(13, .regular)).foregroundStyle(selected ? Labs.ink : Labs.muted)
                Spacer(minLength: 4)
                if let badge { Text(badge).font(Labs.micro).monospacedDigit().foregroundStyle(Labs.quiet) }
            }.padding(.horizontal, 10).frame(height: Labs.rowHeight)
                .background {
                    // 两层固定颜色，只改透明度：不在 clear(透明黑) 与暖灰之间插值，过渡中不会变暗。
                    ZStack {
                        RoundedRectangle(cornerRadius: Labs.radiusM, style: .continuous).fill(Labs.wash)
                            .opacity(hovered && !selected ? 0.7 : 0)
                        RoundedRectangle(cornerRadius: Labs.radiusM, style: .continuous).fill(Labs.active)
                            .opacity(selected ? 1 : 0)
                    }
                }
                .contentShape(Rectangle())
        }.buttonStyle(LabsTabStyle()).onHover { hovered = $0; HoverProbe.hover(title, $0) }
            .animation(reduced ? nil : LabsMotion.easeOutFast, value: hovered)
            .animation(reduced ? nil : LabsMotion.easeOutFast, value: selected)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct LabsSidebarGroupLabel: View {
    var title: String
    var body: some View {
        Text(title).font(Labs.groupLabel).foregroundStyle(Labs.quiet)
            .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 6)
    }
}

// 卡片只做轻位移与边框提亮，不让整个网格缩放、挤压相邻卡片。
private struct LabsCardInteraction: ViewModifier {
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    func body(content: Content) -> some View {
        content.overlay(RoundedRectangle(cornerRadius: Labs.radiusL)
            .strokeBorder(Labs.ink.opacity(hovered ? 0.18 : 0), lineWidth: 1))
            .shadow(color: Labs.black.opacity(hovered ? 0.055 : 0), radius: 10, y: 4)
            .offset(y: hovered && !reduced ? -LabsMotion.hoverLift : 0)
            .onHover { hovered = $0 }
            .animation(reduced ? nil : LabsMotion.hover, value: hovered)
    }
}

private struct LabsEntrance: ViewModifier {
    var index: Int
    @State private var visible = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var snapshot: Bool { CommandLine.arguments.contains("--snapshot") }
    func body(content: Content) -> some View {
        content.opacity(visible || reduced || snapshot ? 1 : 0)
            .offset(y: visible || reduced || snapshot ? 0 : 7)
            .onAppear {
                withAnimation(reduced || snapshot ? nil : LabsMotion.entry.delay(LabsMotion.stagger(index))) { visible = true }
            }
    }
}

extension View {
    func labsCardInteraction() -> some View { modifier(LabsCardInteraction()) }
    func labsEntrance(index: Int = 0) -> some View { modifier(LabsEntrance(index: index)) }
}

// 原生示意封面，不是设计产物或真实网站截图。
struct LabsPreview: View {
    var kind: String = "editorial"
    private var dark: Bool { kind == "dark" }
    private var foreground: Color { dark ? Labs.white : Labs.ink }
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                (dark ? Labs.navy : kind == "system" ? Labs.wash : Labs.sand)
                if proxy.size.width < 100 {
                    VStack(alignment: .leading, spacing: 5) {
                        Rectangle().fill(foreground).frame(width: 22, height: 3)
                        Rectangle().fill(foreground.opacity(0.3)).frame(width: 31, height: 2)
                        Rectangle().fill(foreground.opacity(0.15)).frame(width: 19, height: 2)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text("LABS / DESIGN").font(Labs.font(7, .semibold)).tracking(1)
                            Spacer()
                            Circle().fill(foreground.opacity(0.5)).frame(width: 4, height: 4)
                        }
                        Spacer(minLength: 4)
                        Text(dark ? "Ideas,\nmade real." : kind == "system" ? "Less,\nbut better." : "Design\nfor what's next.")
                            .font(.system(size: min(proxy.size.width * 0.075, 25), weight: .medium, design: kind == "editorial" ? .serif : .default))
                            .tracking(-0.7).lineSpacing(-2).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 5)
                        HStack(spacing: 4) {
                            Capsule().fill(foreground).frame(width: 40, height: 4)
                            Capsule().fill(foreground.opacity(0.15)).frame(width: 20, height: 4)
                        }
                    }.foregroundStyle(foreground).padding(16)
                    ZStack {
                        Rectangle().fill(dark ? Labs.link.opacity(0.6) : kind == "system" ? Labs.paper.opacity(0.6) : Labs.clay.opacity(0.45))
                        Circle().stroke(foreground.opacity(0.22), lineWidth: 1).padding(12)
                        Circle().stroke(foreground.opacity(0.22), lineWidth: 1).padding(24).offset(y: 22)
                        Rectangle().fill(foreground.opacity(0.12)).frame(width: 1)
                    }.frame(width: proxy.size.width * 0.32).clipped()
                }
                }
            }.clipped()
        }.accessibilityLabel("设计排版示意封面")
    }
}
