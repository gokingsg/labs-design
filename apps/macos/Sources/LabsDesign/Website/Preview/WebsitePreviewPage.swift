import SwiftUI

// 网站画布界面预览（docs/22 WC07/WC08/WC05/WC06 的界面构型）。按钮只切换本页显示，不保存、不渲染、不导出。

enum WebsitePreviewDialog: Hashable { case plan, report, versions }

struct WebsitePreviewPage: View {
    @State var stage: WebsiteStage = .structure
    @State var selectedID = "s2"
    @State var libraryOpen = false
    @State var width: WebsiteWidth = .desktop
    @State var dialog: WebsitePreviewDialog? = nil
    @State var delivery = false
    @State private var category = "全部"
    @State private var query = ""
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var sections: [PreviewSection] { WebsitePreviewData.sections }
    private var selected: PreviewSection { sections.first { $0.id == selectedID } ?? sections[0] }

    var body: some View {
        Group {
            if delivery { WebsiteDeliveryPreview(back: { delivery = false }) } else { workbench }
        }
        .overlay { if let dialog { dialogLayer(dialog) } }
        .animation(reduced ? nil : LabsMotion.easeOutFast, value: dialog)
    }

    private var workbench: some View {
        PageScaffold {
            LabsToolbar(title: "网站画布", subtitle: "\(WebsitePreviewData.projectName) · \(stage.summary)") {
                LabsBadge(text: "界面预览 · 示意数据", tone: .warning)
                LabsBadge(text: "有未保存草稿", tone: .neutral)
                LabsButton(title: "设计版本", symbol: "clock.arrow.circlepath") { dialog = .versions }
                primaryAction
            }
        } content: {
            VStack(spacing: 0) {
                stageBar
                HStack(spacing: 0) {
                    leftPanel.frame(width: Labs.canvasPanelWidth)
                    Rectangle().fill(Labs.hairline).frame(width: Labs.hairlineWidth)
                    artboard.frame(maxWidth: .infinity, maxHeight: .infinity)
                    Rectangle().fill(Labs.hairline).frame(width: Labs.hairlineWidth)
                    inspector.frame(width: Labs.canvasPanelWidth + 28)
                }
            }
        }
    }

    @ViewBuilder private var primaryAction: some View {
        switch stage {
        case .structure: LabsButton(title: "确认白模，填写内容", kind: .primary) { stage = .content }
        case .content: LabsButton(title: "确认生成计划", kind: .primary) { dialog = .plan }
        case .design: LabsButton(title: "前往交付与导出", symbol: "arrow.right", kind: .primary) { delivery = true }
        }
    }

    private var stageBar: some View {
        HStack(spacing: 14) {
            LabsSegmented(items: WebsiteStage.allCases, label: { $0.title }, selection: $stage)
            Text(stage.summary).font(Labs.caption).foregroundStyle(Labs.muted)
            Spacer()
            Text("风格 · \(WebsitePreviewData.styleName)").font(Labs.caption).foregroundStyle(Labs.muted)
            Text("\(sections.count) / 32 个区块").font(Labs.caption).foregroundStyle(Labs.muted)
        }
        .padding(.horizontal, Labs.pagePadding).frame(height: 52)
        .overlay(alignment: .bottom) { Rectangle().fill(Labs.hairline).frame(height: Labs.hairlineWidth) }
    }

    // MARK: 左栏：大纲 / 模块库

    @ViewBuilder private var leftPanel: some View {
        if stage == .structure && libraryOpen { moduleLibrary } else { outline }
    }

    private var outline: some View {
        VStack(alignment: .leading, spacing: 0) {
            LabsSectionHeader("页面区块", subtitle: "拖动排序，点选编辑") {
                if stage == .structure {
                    LabsButton(title: "", symbol: "plus", kind: .icon) { libraryOpen = true }.help("插入模块")
                }
            }.padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 12)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                        outlineRow(section, index: index)
                    }
                }.padding(.horizontal, 10)
            }
            Spacer(minLength: 0)
            if stage == .structure {
                VStack(alignment: .leading, spacing: 8) {
                    LabsButton(title: "插入模块", symbol: "square.grid.2x2", fullWidth: true) { libraryOpen = true }
                    HStack(spacing: 8) {
                        LabsButton(title: "撤销", symbol: "arrow.uturn.backward", fullWidth: true) {}
                        LabsButton(title: "重做", symbol: "arrow.uturn.forward", fullWidth: true) {}.disabled(true)
                    }
                }.padding(16)
            }
        }.background(Labs.sidebar)
    }

    private func outlineRow(_ section: PreviewSection, index: Int) -> some View {
        let isSelected = section.id == selectedID
        return Button { selectedID = section.id } label: {
            HStack(spacing: 10) {
                Image(systemName: "line.3.horizontal").font(Labs.micro).foregroundStyle(Labs.quiet)
                VStack(alignment: .leading, spacing: 2) {
                    Text(section.title).font(Labs.bodyMedium).foregroundStyle(Labs.ink).lineLimit(1)
                    Text("\(section.module) · \(section.variant)").font(Labs.micro).foregroundStyle(Labs.muted).lineLimit(1)
                }
                Spacer(minLength: 4)
                if stage == .content && section.issues > 0 {
                    LabsBadge(text: "\(section.issues) 项待补", tone: .warning)
                } else {
                    Text("\(index + 1)").font(Labs.micro).foregroundStyle(Labs.quiet)
                }
            }
            .padding(.horizontal, 10).frame(height: Labs.listRowHeight)
            .background(isSelected ? Labs.active : Labs.clear)
            .clipShape(RoundedRectangle(cornerRadius: Labs.radiusM))
            .contentShape(Rectangle())
        }.buttonStyle(LabsPlainPressStyle())
    }

    private var moduleLibrary: some View {
        VStack(alignment: .leading, spacing: 0) {
            LabsSectionHeader("模块库", subtitle: "34 个模块 · 6 个分类") {
                LabsButton(title: "", symbol: "xmark", kind: .icon) { libraryOpen = false }.help("关闭模块库")
            }.padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 12)
            LabsTextField(placeholder: "搜索模块", text: $query).padding(.horizontal, 16)
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    ForEach(WebsitePreviewData.categories, id: \.id) { item in
                        LabsChip(text: item.name, selected: category == item.name) { category = item.name }
                    }
                }.padding(.horizontal, 12)
            }.scrollIndicators(.hidden).padding(.vertical, 10)
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(WebsitePreviewData.modules) { module in
                        VStack(alignment: .leading, spacing: 6) {
                            PreviewModuleThumb(kind: module.id)
                            Text(module.name).font(Labs.font(12, .medium)).foregroundStyle(Labs.ink)
                            Text("\(module.variants) 个变体").font(Labs.micro).foregroundStyle(Labs.muted)
                        }
                        .padding(8).background(Labs.paper)
                        .clipShape(RoundedRectangle(cornerRadius: Labs.radiusM))
                        .overlay(RoundedRectangle(cornerRadius: Labs.radiusM).strokeBorder(Labs.hairline, lineWidth: 1))
                        .help("拖到画板，或点击插入到选中区块之后")
                    }
                }.padding(.horizontal, 16).padding(.bottom, 16)
            }
        }.background(Labs.sidebar)
    }

    // MARK: 中间：画板

    private var artboard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                LabsSegmented(items: WebsiteWidth.allCases, label: { $0.title }, selection: $width)
                Spacer()
                if stage == .design {
                    LabsBadge(text: "v3 · 6 项检查通过", tone: .success)
                    LabsButton(title: "互动预览", symbol: "play.rectangle") { dialog = .report }
                } else {
                    LabsButton(title: "", symbol: "minus", kind: .icon) {}.help("缩小")
                    Text("62%").font(Labs.caption).foregroundStyle(Labs.muted).frame(width: 40)
                    LabsButton(title: "", symbol: "plus", kind: .icon) {}.help("放大")
                    LabsButton(title: "适应窗口") {}
                }
            }.padding(.horizontal, 16).frame(height: 48).background(Labs.paper)
                .overlay(alignment: .bottom) { Rectangle().fill(Labs.hairline).frame(height: Labs.hairlineWidth) }
            ScrollView {
                page.padding(.vertical, 28).frame(maxWidth: .infinity)
            }.background(Labs.wash)
        }
    }

    private var page: some View {
        let compact = width == .mobile
        return VStack(spacing: stage == .design ? 0 : 10) {
            ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                if stage == .design {
                    PreviewSectionBlock(section: section, wireframe: false, compact: compact)
                        .overlay(alignment: .bottom) { Rectangle().fill(Labs.hairline).frame(height: Labs.hairlineWidth) }
                } else {
                    artboardCard(section, compact: compact)
                    if stage == .structure && index == 2 { insertIndicator }
                }
            }
        }
        .frame(width: compact ? 300 : 700)
        .background(stage == .design ? Labs.paper : Labs.clear)
        .clipShape(RoundedRectangle(cornerRadius: stage == .design ? Labs.radiusM : 0))
        .shadow(color: Labs.black.opacity(stage == .design ? 0.08 : 0), radius: 14, y: 4)
    }

    private func artboardCard(_ section: PreviewSection, compact: Bool) -> some View {
        let isSelected = section.id == selectedID
        return VStack(spacing: 0) {
            HStack {
                Text(section.title).font(Labs.micro).foregroundStyle(Labs.muted)
                Spacer()
                Text(section.variant).font(Labs.micro).foregroundStyle(Labs.quiet)
            }.padding(.horizontal, 10).frame(height: 24).background(Labs.subtle)
            PreviewSectionBlock(section: section, wireframe: stage == .structure, compact: compact)
        }
        .clipShape(RoundedRectangle(cornerRadius: Labs.radiusS))
        .overlay(RoundedRectangle(cornerRadius: Labs.radiusS).strokeBorder(isSelected ? Labs.link : Labs.hairline, lineWidth: isSelected ? 2 : 1))
        .contentShape(Rectangle())
        .onTapGesture { selectedID = section.id }
    }

    private var insertIndicator: some View {
        HStack(spacing: 8) {
            Rectangle().fill(Labs.link).frame(height: 2)
            Text("松开插入到这里").font(Labs.micro).foregroundStyle(Labs.link).fixedSize()
            Rectangle().fill(Labs.link).frame(height: 2)
        }.padding(.vertical, 2)
    }

    // MARK: 右栏：属性 / 内容 / 检查

    @ViewBuilder private var inspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                switch stage {
                case .structure: structureInspector
                case .content: contentInspector
                case .design: designInspector
                }
            }.padding(18)
        }.background(Labs.paper)
    }

    private func fieldLabel(_ title: String, optional: Bool = false, hint: String? = nil) -> some View {
        HStack(spacing: 6) {
            Text(title).font(Labs.font(12, .medium)).foregroundStyle(Labs.ink)
            if optional { Text("可选").font(Labs.micro).foregroundStyle(Labs.quiet) }
            Spacer()
            if let hint { Text(hint).font(Labs.micro).foregroundStyle(Labs.quiet) }
        }
    }

    private func inputBox(_ text: String, lines: Int = 1, placeholder: Bool = false, focused: Bool = false) -> some View {
        Text(text).font(Labs.caption).foregroundStyle(placeholder ? Labs.quiet : Labs.ink)
            .lineLimit(lines).frame(maxWidth: .infinity, minHeight: lines > 1 ? 64 : Labs.controlHeight, alignment: lines > 1 ? .topLeading : .leading)
            .padding(.horizontal, 10).padding(.vertical, lines > 1 ? 8 : 0)
            .background(Labs.wash).clipShape(RoundedRectangle(cornerRadius: Labs.radiusM))
            .overlay(RoundedRectangle(cornerRadius: Labs.radiusM).strokeBorder(focused ? Labs.link.opacity(0.5) : Labs.clear, lineWidth: 1.5))
    }

    private func menuBox(_ text: String) -> some View {
        HStack {
            Text(text).font(Labs.caption).foregroundStyle(Labs.ink)
            Spacer()
            Image(systemName: "chevron.up.chevron.down").font(Labs.micro).foregroundStyle(Labs.muted)
        }.padding(.horizontal, 10).frame(height: Labs.controlHeight)
            .background(Labs.wash).clipShape(RoundedRectangle(cornerRadius: Labs.radiusM))
    }

    @ViewBuilder private var structureInspector: some View {
        LabsSectionHeader(selected.title, subtitle: "\(selected.module)模块")
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel("项目风格")
            menuBox(WebsitePreviewData.styleName)
            HStack(spacing: 6) {
                ForEach([Labs.ink, Labs.muted, Labs.hairline, Labs.subtle], id: \.self) { color in
                    Circle().fill(color).frame(width: 16, height: 16).overlay(Circle().strokeBorder(Labs.hairline, lineWidth: 1))
                }
            }
        }
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel("布局变体", hint: "3 个")
            ForEach(["居中陈列", "图文并列", "多入口"], id: \.self) { name in
                let on = name == selected.variant || (selected.kind != "hero" && name == "居中陈列")
                HStack(spacing: 10) {
                    PreviewModuleThumb(kind: name == "多入口" ? "card-grid" : selected.kind).frame(width: 64)
                    Text(name).font(Labs.caption).foregroundStyle(Labs.ink)
                    Spacer()
                    if on { Image(systemName: "checkmark").font(Labs.micro).foregroundStyle(Labs.link) }
                }.padding(6)
                    .background(on ? Labs.accentSoft : Labs.clear)
                    .clipShape(RoundedRectangle(cornerRadius: Labs.radiusM))
                    .overlay(RoundedRectangle(cornerRadius: Labs.radiusM).strokeBorder(on ? Labs.link.opacity(0.4) : Labs.hairline, lineWidth: 1))
            }
        }
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel("调整区块")
            HStack(spacing: 8) {
                LabsButton(title: "上移", symbol: "arrow.up", fullWidth: true) {}
                LabsButton(title: "下移", symbol: "arrow.down", fullWidth: true) {}
            }
            HStack(spacing: 8) {
                LabsButton(title: "复制", symbol: "plus.square.on.square", fullWidth: true) {}
                LabsButton(title: "移除", symbol: "trash", kind: .quiet, fullWidth: true) {}
            }
        }
        LabsHint(text: "单页最多 32 个区块。白模阶段只看结构，文案在下一步填写。")
    }

    @ViewBuilder private var contentInspector: some View {
        LabsSectionHeader("\(selected.title)内容", subtitle: "\(selected.module) · \(selected.variant)") {
            LabsBadge(text: "1 项待补", tone: .warning)
        }
        VStack(alignment: .leading, spacing: 6) {
            fieldLabel("画布区块名称")
            inputBox(selected.title)
        }
        VStack(alignment: .leading, spacing: 6) {
            fieldLabel("主标题", hint: "6 / 16 词")
            inputBox("设计开放日 2026")
        }
        VStack(alignment: .leading, spacing: 6) {
            fieldLabel("正文", optional: true)
            inputBox("一天时间，看见 Labs 团队这一年的设计、工具与方法。", lines: 3, focused: true)
        }
        VStack(alignment: .leading, spacing: 6) {
            fieldLabel("主按钮", optional: true)
            HStack(spacing: 6) { inputBox("立即报名"); inputBox("https://labs.example/signup") }
        }
        VStack(alignment: .leading, spacing: 6) {
            fieldLabel("媒体", optional: true)
            HStack(spacing: 10) {
                PreviewMediaBox().frame(width: 64, height: 48)
                VStack(alignment: .leading, spacing: 6) {
                    LabsButton(title: "从项目素材选择", symbol: "photo.on.rectangle") {}
                    Text("只能选用当前项目已登记的图片").font(Labs.micro).foregroundStyle(Labs.quiet)
                }
            }
            inputBox("替代文字", placeholder: true)
        }
        VStack(alignment: .leading, spacing: 8) {
            fieldLabel("要点", optional: true, hint: "2 / 12 条")
            ForEach(["展出作品", "工作坊"], id: \.self) { item in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("条目 · \(item)").font(Labs.font(12, .medium)).foregroundStyle(Labs.ink)
                        Spacer()
                        Image(systemName: "arrow.up").font(Labs.micro).foregroundStyle(Labs.muted)
                        Image(systemName: "arrow.down").font(Labs.micro).foregroundStyle(Labs.muted)
                        Image(systemName: "xmark").font(Labs.micro).foregroundStyle(Labs.muted)
                    }
                    inputBox(item)
                }.padding(10).background(Labs.subtle).clipShape(RoundedRectangle(cornerRadius: Labs.radiusM))
            }
            LabsButton(title: "添加条目", symbol: "plus", kind: .quiet) {}
        }
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.circle").font(Labs.caption).foregroundStyle(Labs.warning)
            VStack(alignment: .leading, spacing: 3) {
                Text("活动议程 · steps[4].description").font(Labs.font(12, .medium)).foregroundStyle(Labs.ink)
                Text("该项为必填。").font(Labs.micro).foregroundStyle(Labs.muted)
            }
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(Labs.warningSoft).clipShape(RoundedRectangle(cornerRadius: Labs.radiusM))
    }

    @ViewBuilder private var designInspector: some View {
        LabsSectionHeader("本机检查", subtitle: "v3 · 今天 14:20 · 模块设计引擎")
        VStack(spacing: 0) {
            ForEach(["桌面 1440 px", "移动 375 px"], id: \.self) { name in
                HStack {
                    Text(name).font(Labs.caption).foregroundStyle(Labs.ink)
                    Spacer()
                    LabsBadge(text: "已渲染", tone: .success)
                }.frame(height: 36)
                    .overlay(alignment: .bottom) { Rectangle().fill(Labs.hairline).frame(height: Labs.hairlineWidth) }
            }
        }
        VStack(alignment: .leading, spacing: 0) {
            fieldLabel("页面检查", hint: "6 / 6 通过").padding(.bottom, 6)
            ForEach(WebsitePreviewData.checks, id: \.0) { check in
                HStack(spacing: 8) {
                    Image(systemName: check.1 ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(Labs.caption).foregroundStyle(check.1 ? Labs.success : Labs.error)
                    Text(check.0).font(Labs.caption).foregroundStyle(Labs.ink)
                    Spacer()
                }.frame(height: 30)
            }
        }
        VStack(spacing: 8) {
            LabsButton(title: "查看检查报告", symbol: "doc.text.magnifyingglass", fullWidth: true) { dialog = .report }
            LabsButton(title: "重新检查", symbol: "arrow.clockwise", fullWidth: true) { dialog = .plan }
        }
        LabsHint(text: "草稿或风格改动后当前版本失效，需要重新检查才能导出。")
    }

    // MARK: 弹层

    private func dialogLayer(_ kind: WebsitePreviewDialog) -> some View {
        ZStack {
            Labs.black.opacity(0.18).ignoresSafeArea().onTapGesture { dialog = nil }
            Group {
                switch kind {
                case .plan: planDialog
                case .report: reportDialog
                case .versions: versionsDialog
                }
            }
            .background(Labs.paper)
            .clipShape(RoundedRectangle(cornerRadius: Labs.radiusXL))
            .shadow(color: Labs.black.opacity(0.16), radius: 30, y: 10)
        }
    }

    private func dialogHeader(_ title: String, subtitle: String) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Labs.title).foregroundStyle(Labs.ink)
                Text(subtitle).font(Labs.caption).foregroundStyle(Labs.muted)
            }
            Spacer()
            LabsButton(title: "", symbol: "xmark", kind: .icon) { dialog = nil }.help("关闭")
        }
    }

    private var planDialog: some View {
        VStack(alignment: .leading, spacing: 18) {
            dialogHeader("确认网站生成计划", subtitle: "按当前草稿生成 1440 与 375 两个宽度，并完成 6 项检查")
            VStack(spacing: 0) {
                ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                    HStack {
                        Text("\(index + 1)").font(Labs.micro).foregroundStyle(Labs.quiet).frame(width: 20, alignment: .leading)
                        Text(section.title).font(Labs.caption).foregroundStyle(Labs.ink)
                        Spacer()
                        Text(section.module).font(Labs.micro).foregroundStyle(Labs.muted)
                    }.frame(height: 32)
                        .overlay(alignment: .bottom) { Rectangle().fill(Labs.hairline).frame(height: Labs.hairlineWidth) }
                }
            }
            LabsHint(text: "风格「\(WebsitePreviewData.styleName)」· 生成结果保存为新版本 v4，原版本保留可恢复。")
            HStack {
                Spacer()
                LabsButton(title: "返回修改") { dialog = nil }
                LabsButton(title: "生成并检查", kind: .primary) { dialog = nil; stage = .design }
            }
        }.padding(24).frame(width: 520)
    }

    private var reportDialog: some View {
        VStack(alignment: .leading, spacing: 18) {
            dialogHeader("页面检查报告", subtitle: "桌面 1440 px · 移动 375 px · 模块设计引擎 · v3")
            HStack(alignment: .top, spacing: 20) {
                VStack(spacing: 0) {
                    ForEach(WebsitePreviewData.checks, id: \.0) { check in
                        HStack {
                            Text(check.0).font(Labs.caption).foregroundStyle(Labs.ink)
                            Spacer()
                            LabsBadge(text: check.1 ? "通过" : "未通过", tone: check.1 ? .success : .danger)
                        }.frame(height: 40)
                            .overlay(alignment: .bottom) { Rectangle().fill(Labs.hairline).frame(height: Labs.hairlineWidth) }
                    }
                    LabsHint(text: "互动预览只加载本次生成的文件，外部链接交给系统浏览器前会先确认。").padding(.top, 8)
                }.frame(width: 300)
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Circle().fill(Labs.active).frame(width: 8, height: 8)
                        Circle().fill(Labs.active).frame(width: 8, height: 8)
                        Circle().fill(Labs.active).frame(width: 8, height: 8)
                        Text("隔离预览 · index.html").font(Labs.micro).foregroundStyle(Labs.muted).padding(.leading, 6)
                        Spacer()
                        LabsSegmented(items: WebsiteWidth.allCases, label: { $0.title }, selection: $width)
                    }.padding(.horizontal, 12).frame(height: 40).background(Labs.subtle)
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(sections.prefix(4)) { section in
                                PreviewSectionBlock(section: section, wireframe: false, compact: true)
                            }
                        }
                    }.frame(height: 380)
                }
                .frame(width: 440)
                .clipShape(RoundedRectangle(cornerRadius: Labs.radiusM))
                .overlay(RoundedRectangle(cornerRadius: Labs.radiusM).strokeBorder(Labs.hairline, lineWidth: 1))
            }
        }.padding(24)
    }

    private var versionsDialog: some View {
        VStack(alignment: .leading, spacing: 18) {
            dialogHeader("设计版本", subtitle: "每次生成并检查保存一个版本，可恢复为当前草稿")
            VStack(spacing: 0) {
                ForEach(WebsitePreviewData.versions, id: \.version) { item in
                    HStack(spacing: 12) {
                        Text("v\(item.version)").font(Labs.bodyMedium).foregroundStyle(Labs.ink).frame(width: 32, alignment: .leading)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(item.at) · \(item.sections) 个区块").font(Labs.caption).foregroundStyle(Labs.ink)
                            Text(item.passed ? "6 项检查通过" : "1 项检查未通过").font(Labs.micro).foregroundStyle(Labs.muted)
                        }
                        Spacer()
                        if item.current { LabsBadge(text: "当前", tone: .accent) } else { LabsButton(title: "恢复") {} }
                    }.frame(height: Labs.listRowHeight + 8)
                        .overlay(alignment: .bottom) { Rectangle().fill(Labs.hairline).frame(height: Labs.hairlineWidth) }
                }
            }
            LabsHint(text: "恢复会把该版本的区块写回草稿；渲染进行中时不能恢复。")
        }.padding(24).frame(width: 520)
    }
}

// MARK: - 交付与导出

struct WebsiteDeliveryPreview: View {
    var back: () -> Void
    var body: some View {
        PageScaffold {
            LabsToolbar(title: "交付与导出", subtitle: "导出已通过桌面与移动端检查的网站代码") {
                LabsBadge(text: "界面预览 · 示意数据", tone: .warning)
                LabsButton(title: "返回网站画布", symbol: "chevron.left", action: back)
                LabsButton(title: "导出网站 ZIP", symbol: "arrow.down.doc", kind: .primary) {}
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .top, spacing: 20) {
                        LabsPanel {
                            LabsSectionHeader("导出门禁", subtitle: "\(WebsitePreviewData.projectName) · v3") { LabsBadge(text: "可以导出", tone: .success) }
                            VStack(spacing: 0) {
                                gateRow("桌面 1440 px 渲染", ok: true)
                                gateRow("移动 375 px 渲染", ok: true)
                                gateRow("页面检查 6 / 6 通过", ok: true)
                                gateRow("渲染证据完整", ok: true)
                            }.padding(.top, 12)
                        }
                        LabsPanel {
                            LabsSectionHeader("压缩包内容", subtitle: "与网页版导出结构一致")
                            VStack(alignment: .leading, spacing: 7) {
                                ForEach(["index.html", "css/site.css", "site-runtime.js", "assets/（3 张图片）",
                                         "preview-desktop.png", "preview-mobile.png", "manifest.json"], id: \.self) { file in
                                    HStack(spacing: 8) {
                                        Image(systemName: file.hasSuffix("/") || file.contains("（") ? "folder" : "doc")
                                            .font(Labs.micro).foregroundStyle(Labs.quiet)
                                        Text(file).font(Labs.caption).foregroundStyle(Labs.ink)
                                    }
                                }
                            }.padding(.top, 12)
                        }
                    }
                    HStack(alignment: .top, spacing: 20) {
                        ForEach([WebsiteWidth.desktop, .mobile], id: \.self) { width in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(width == .desktop ? "preview-desktop.png" : "preview-mobile.png").font(Labs.micro).foregroundStyle(Labs.muted)
                                VStack(spacing: 0) {
                                    ForEach(WebsitePreviewData.sections.prefix(3)) { section in
                                        PreviewSectionBlock(section: section, wireframe: false, compact: width == .mobile)
                                    }
                                }
                                .frame(width: width == .desktop ? 560 : 220, height: 300, alignment: .top)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: Labs.radiusM))
                                .overlay(RoundedRectangle(cornerRadius: Labs.radiusM).strokeBorder(Labs.hairline, lineWidth: 1))
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    LabsSectionHeader("导出记录", subtitle: "保存在项目文件夹「导出」中")
                    VStack(spacing: 0) {
                        ForEach(WebsitePreviewData.exports, id: \.name) { record in
                            HStack(spacing: 12) {
                                Image(systemName: "doc.zipper").font(Labs.font(16, .light)).foregroundStyle(Labs.muted)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(record.name).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                                    Text("\(record.at) · \(record.note)").font(Labs.micro).foregroundStyle(record.ok ? Labs.muted : Labs.error)
                                }
                                Spacer()
                                if record.ok {
                                    LabsButton(title: "在访达中显示", symbol: "folder") {}
                                    LabsButton(title: "存入素材库", symbol: "tray.and.arrow.down") {}
                                } else {
                                    LabsBadge(text: "受阻", tone: .danger)
                                }
                            }.padding(.horizontal, 16).frame(height: Labs.listRowHeight + 12)
                                .overlay(alignment: .bottom) { Rectangle().fill(Labs.hairline).frame(height: Labs.hairlineWidth) }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Labs.radiusL))
                    .overlay(RoundedRectangle(cornerRadius: Labs.radiusL).strokeBorder(Labs.hairline, lineWidth: 1))
                }
                .frame(maxWidth: Labs.contentMaxWidth, alignment: .leading)
                .padding(Labs.pagePadding).padding(.bottom, Labs.pageBottom)
            }
        }
    }

    private func gateRow(_ title: String, ok: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill").font(Labs.caption).foregroundStyle(ok ? Labs.success : Labs.error)
            Text(title).font(Labs.caption).foregroundStyle(Labs.ink)
            Spacer()
        }.frame(height: 32)
    }
}
