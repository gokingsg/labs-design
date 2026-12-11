import SwiftUI

// 画板上的区块示意。正式实现里每个区块是 LabsWebsiteRender 生成的 HTML 经离屏 WKWebView 截取的缩略图（docs/22 WC05），
// 预览阶段用原生图形近似表达白模与成稿两种状态。

struct PreviewBars: View {
    var widths: [CGFloat]
    var height: CGFloat = 6
    var spacing: CGFloat = 6
    var alignment: HorizontalAlignment = .leading
    var tone: Color = Labs.active
    var body: some View {
        VStack(alignment: alignment, spacing: spacing) {
            ForEach(Array(widths.enumerated()), id: \.offset) { _, width in
                RoundedRectangle(cornerRadius: height / 2).fill(tone).frame(width: width, height: height)
            }
        }
    }
}

struct PreviewMediaBox: View {
    var label: String? = nil
    var body: some View {
        RoundedRectangle(cornerRadius: Labs.radiusS).fill(Labs.wash)
            .overlay {
                VStack(spacing: 6) {
                    Image(systemName: "photo").font(Labs.font(18, .light)).foregroundStyle(Labs.quiet)
                    if let label { Text(label).font(Labs.micro).foregroundStyle(Labs.quiet) }
                }
            }
    }
}

/// 单个区块在画板上的样子。`wireframe` 为白模阶段的占位条，否则显示填好的文案。
struct PreviewSectionBlock: View {
    var section: PreviewSection
    var wireframe: Bool
    var compact = false

    var body: some View {
        content
            .padding(.horizontal, compact ? 16 : 36)
            .padding(.vertical, verticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Labs.paper)
    }

    private var verticalPadding: CGFloat {
        switch section.kind {
        case "navigation", "footer": return compact ? 12 : 16
        case "hero": return compact ? 22 : 40
        default: return compact ? 18 : 30
        }
    }

    @ViewBuilder private var content: some View {
        switch section.kind {
        case "navigation": navigation
        case "hero": hero
        case "data-metrics": metrics
        case "process-timeline": timeline
        case "accordion": accordion
        case "cta": cta
        default: footer
        }
    }

    private func heading(_ text: String, size: CGFloat) -> some View {
        Text(text).font(Labs.font(compact ? size * 0.7 : size, .bold)).foregroundStyle(Labs.ink).lineLimit(2)
    }
    private func copy(_ text: String) -> some View {
        Text(text).font(Labs.font(compact ? 10 : 12)).foregroundStyle(Labs.muted).lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }
    private func pill(_ text: String, filled: Bool) -> some View {
        Text(text).font(Labs.font(compact ? 9 : 11, .medium)).foregroundStyle(filled ? Labs.white : Labs.ink)
            .padding(.horizontal, compact ? 8 : 12).frame(height: compact ? 20 : 28)
            .background(filled ? Labs.ink : Labs.paper)
            .clipShape(RoundedRectangle(cornerRadius: Labs.radiusS))
            .overlay(RoundedRectangle(cornerRadius: Labs.radiusS).strokeBorder(filled ? Labs.clear : Labs.hairline, lineWidth: 1))
    }
    private var wireButton: some View {
        RoundedRectangle(cornerRadius: Labs.radiusXS).fill(Labs.quiet).frame(width: compact ? 44 : 64, height: compact ? 14 : 20)
    }

    @ViewBuilder private var navigation: some View {
        HStack(spacing: compact ? 10 : 20) {
            if wireframe {
                PreviewBars(widths: [compact ? 40 : 70], height: 8, tone: Labs.quiet)
                Spacer()
                if !compact { ForEach(0..<4, id: \.self) { _ in PreviewBars(widths: [40]) } }
                wireButton
            } else {
                Text(section.title).font(Labs.font(compact ? 10 : 13, .bold)).foregroundStyle(Labs.ink)
                Spacer()
                if !compact {
                    ForEach(["议程", "作品", "嘉宾", "常见问题"], id: \.self) { Text($0).font(Labs.font(11)).foregroundStyle(Labs.muted) }
                } else {
                    Image(systemName: "line.3.horizontal").font(Labs.font(11)).foregroundStyle(Labs.ink)
                }
                pill("报名", filled: true)
            }
        }
    }

    @ViewBuilder private var hero: some View {
        let text = VStack(alignment: .leading, spacing: compact ? 8 : 14) {
            if wireframe {
                PreviewBars(widths: compact ? [150, 110] : [280, 200], height: compact ? 10 : 16, spacing: 8, tone: Labs.quiet)
                PreviewBars(widths: compact ? [170, 140] : [300, 260, 180])
                HStack(spacing: 8) { wireButton; RoundedRectangle(cornerRadius: Labs.radiusXS).strokeBorder(Labs.quiet, lineWidth: 1).frame(width: compact ? 44 : 64, height: compact ? 14 : 20) }
            } else {
                Text("2026 年 12 月 20 日 · 上海").font(Labs.font(compact ? 9 : 11, .medium)).foregroundStyle(Labs.muted)
                heading(section.title, size: 34)
                copy(section.body)
                HStack(spacing: 8) { pill("立即报名", filled: true); pill("查看议程", filled: false) }
            }
        }
        if compact {
            VStack(alignment: .leading, spacing: 14) { text; PreviewMediaBox(label: wireframe ? nil : "活动主视觉").frame(height: 120) }
        } else {
            HStack(alignment: .center, spacing: 32) {
                text.frame(maxWidth: .infinity, alignment: .leading)
                PreviewMediaBox(label: wireframe ? nil : "活动主视觉").frame(width: 300, height: 190)
            }
        }
    }

    @ViewBuilder private var metrics: some View {
        let data = [("48", "展出作品"), ("12", "工作坊"), ("6", "设计团队"), ("1", "整天开放")]
        VStack(alignment: .leading, spacing: compact ? 10 : 18) {
            if wireframe { PreviewBars(widths: [compact ? 100 : 160], height: 10, tone: Labs.quiet) } else { heading(section.title, size: 22) }
            let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: compact ? 2 : 4)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                ForEach(data, id: \.1) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        if wireframe {
                            PreviewBars(widths: [compact ? 30 : 48], height: compact ? 12 : 18, tone: Labs.quiet)
                            PreviewBars(widths: [compact ? 44 : 70])
                        } else {
                            Text(item.0).font(Labs.font(compact ? 20 : 30, .bold)).foregroundStyle(Labs.ink)
                            Text(item.1).font(Labs.font(compact ? 9 : 11)).foregroundStyle(Labs.muted)
                        }
                    }
                    .padding(compact ? 8 : 12).frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .top) { Rectangle().fill(Labs.hairline).frame(height: 1) }
                }
            }
        }
    }

    @ViewBuilder private var timeline: some View {
        let steps = [("09:30", "签到与开场"), ("10:30", "年度作品展"), ("14:00", "工作坊"), ("17:00", "交流酒会")]
        VStack(alignment: .leading, spacing: compact ? 10 : 18) {
            if wireframe { PreviewBars(widths: [compact ? 90 : 140], height: 10, tone: Labs.quiet) } else { heading(section.title, size: 22) }
            let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: compact ? 1 : 4)
            LazyVGrid(columns: columns, alignment: .leading, spacing: compact ? 8 : 10) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(index + 1)").font(Labs.font(10, .semibold)).foregroundStyle(wireframe ? Labs.quiet : Labs.white)
                            .frame(width: 18, height: 18).background(wireframe ? Labs.wash : Labs.ink).clipShape(Circle())
                        VStack(alignment: .leading, spacing: 4) {
                            if wireframe { PreviewBars(widths: [36, 70]) } else {
                                Text(step.0).font(Labs.font(compact ? 9 : 11, .medium)).foregroundStyle(Labs.muted)
                                Text(step.1).font(Labs.font(compact ? 10 : 12, .semibold)).foregroundStyle(Labs.ink)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder private var accordion: some View {
        let rows = ["如何报名？", "活动是否收费？", "可以带同事一起来吗？"]
        VStack(alignment: .leading, spacing: compact ? 8 : 14) {
            if wireframe { PreviewBars(widths: [compact ? 80 : 120], height: 10, tone: Labs.quiet) } else { heading(section.title, size: 22) }
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            if wireframe { PreviewBars(widths: [compact ? 110 : 200]) } else {
                                Text(row).font(Labs.font(compact ? 10 : 12, .medium)).foregroundStyle(Labs.ink)
                            }
                            Spacer()
                            Image(systemName: index == 0 ? "minus" : "plus").font(Labs.font(10)).foregroundStyle(Labs.muted)
                        }
                        if index == 0 {
                            if wireframe { PreviewBars(widths: [compact ? 150 : 320]) } else {
                                copy("填写报名表后会收到确认邮件，活动当天凭邮件在大厅签到。")
                            }
                        }
                    }.padding(.vertical, compact ? 7 : 10)
                        .overlay(alignment: .top) { Rectangle().fill(Labs.hairline).frame(height: 1) }
                }
            }
        }
    }

    @ViewBuilder private var cta: some View {
        VStack(spacing: compact ? 8 : 12) {
            if wireframe {
                PreviewBars(widths: [compact ? 110 : 180], height: 12, alignment: .center, tone: Labs.quiet)
                PreviewBars(widths: [compact ? 150 : 260], alignment: .center)
                wireButton
            } else {
                heading(section.title, size: 26)
                copy("名额有限，报名后会收到活动当天的完整议程。")
                pill("填写报名表", filled: true)
            }
        }.frame(maxWidth: .infinity)
    }

    @ViewBuilder private var footer: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                if wireframe { PreviewBars(widths: [60, 100]) } else {
                    Text(WebsitePreviewData.projectName).font(Labs.font(compact ? 10 : 12, .bold)).foregroundStyle(Labs.ink)
                    Text("Labs 设计团队").font(Labs.font(compact ? 9 : 11)).foregroundStyle(Labs.muted)
                }
            }
            Spacer()
            if !compact {
                ForEach(["活动", "联系"], id: \.self) { group in
                    VStack(alignment: .leading, spacing: 6) {
                        if wireframe { PreviewBars(widths: [40, 56, 48]) } else {
                            Text(group).font(Labs.font(11, .semibold)).foregroundStyle(Labs.ink)
                            Text(group == "活动" ? "议程" : "邮件").font(Labs.font(11)).foregroundStyle(Labs.muted)
                            Text(group == "活动" ? "常见问题" : "地址").font(Labs.font(11)).foregroundStyle(Labs.muted)
                        }
                    }
                }
            }
        }
    }
}

/// 模块库里的小缩略图。
struct PreviewModuleThumb: View {
    var kind: String
    var body: some View {
        ZStack {
            Labs.subtle
            Group {
                switch kind {
                case "hero":
                    HStack(spacing: 8) { PreviewBars(widths: [50, 36, 44], height: 4, spacing: 4); PreviewMediaBox().frame(width: 40, height: 30) }
                case "card-grid", "logo-trust-wall", "data-metrics", "pricing":
                    HStack(spacing: 5) { ForEach(0..<3, id: \.self) { _ in RoundedRectangle(cornerRadius: 3).fill(Labs.active).frame(width: 26, height: 30) } }
                case "accordion", "process-timeline", "tab-switcher":
                    PreviewBars(widths: [90, 90, 90, 90], height: 4, spacing: 6)
                case "carousel":
                    HStack(spacing: 5) { ForEach(0..<3, id: \.self) { i in RoundedRectangle(cornerRadius: 3).fill(Labs.active).frame(width: i == 1 ? 40 : 24, height: 30) } }
                case "navigation":
                    HStack { PreviewBars(widths: [20], height: 5); Spacer(); PreviewBars(widths: [50], height: 4) }.frame(width: 96)
                default:
                    VStack(spacing: 5) { PreviewBars(widths: [70, 50], height: 4, spacing: 4, alignment: .center); RoundedRectangle(cornerRadius: 2).fill(Labs.quiet).frame(width: 28, height: 8) }
                }
            }
        }
        .frame(height: 58)
        .clipShape(RoundedRectangle(cornerRadius: Labs.radiusS))
    }
}
