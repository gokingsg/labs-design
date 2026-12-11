import AppKit
import LabsProjectStore
import LabsWebCapture
import SwiftUI

struct CaptureDetailPane: View {
    let detail: CaptureDetail
    let bridgeState: FigmaBridgeState?
    let queuedID: String?
    let deliveryResult: CaptureFigmaDelivery.Result?
    let pluginDirectory: URL?
    let canSend: Bool
    let busy: Bool
    let openSource: () -> Void
    let chooseAssets: () -> Void
    let export: () -> Void
    let send: () -> Void
    @State private var viewport: CaptureViewport
    @State private var compactPane: CompactPane = .preview

    private enum CompactPane: CaseIterable {
        case preview, inspection
        var title: String { self == .preview ? "截图预览" : "检查与交付" }
    }

    init(detail: CaptureDetail, bridgeState: FigmaBridgeState?, queuedID: String?,
         deliveryResult: CaptureFigmaDelivery.Result? = nil, initialViewport: CaptureViewport? = nil,
         pluginDirectory: URL? = nil, canSend: Bool, busy: Bool,
         openSource: @escaping () -> Void, chooseAssets: @escaping () -> Void, export: @escaping () -> Void, send: @escaping () -> Void) {
        self.detail = detail; self.bridgeState = bridgeState; self.queuedID = queuedID; self.canSend = canSend; self.busy = busy
        self.openSource = openSource; self.chooseAssets = chooseAssets; self.export = export; self.send = send
        self.deliveryResult = deliveryResult; self.pluginDirectory = pluginDirectory
        _viewport = State(initialValue: initialViewport ?? detail.viewports.first ?? .pc)
    }

    private var source: String { detail.manifest.finalURL.isEmpty ? detail.manifest.url : detail.manifest.finalURL }
    private var shownViewport: CaptureViewport { detail.viewports.contains(viewport) ? viewport : detail.viewports.first ?? .pc }
    private var summary: CaptureViewSummary? { detail.manifest.views[shownViewport.rawValue] }

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            header
            GeometryReader { bounds in
                if bounds.size.width >= Labs.cardWidth * 2 + Labs.gridGap {
                    HStack(alignment: .top, spacing: Labs.gridGap) {
                        ScrollView { screenshot }.frame(maxWidth: .infinity)
                        ScrollView { inspector }.frame(width: Labs.cardWidth)
                    }
                } else {
                    VStack(alignment: .leading, spacing: Labs.radiusM) {
                        LabsSegmented(items: CompactPane.allCases, label: { $0.title }, selection: $compactPane)
                        ScrollView {
                            if compactPane == .preview { screenshot } else { inspector }
                        }.id(compactPane)
                    }
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Labs.radiusXS) {
            HStack(spacing: Labs.radiusS) {
                Text(detail.manifest.title.isEmpty ? "网页抓取" : detail.manifest.title)
                    .font(Labs.title).foregroundStyle(Labs.ink).lineLimit(1).layoutPriority(1)
                if detail.isExample { LabsBadge(text: "示意数据", tone: .accent) }
                if detail.manifest.status == .partial { LabsBadge(text: "部分完成", tone: .warning) }
                Spacer(minLength: Labs.radiusXS)
                LabsButton(title: "打开来源", symbol: "arrow.up.right", kind: .quiet, action: openSource)
                    .disabled(source.isEmpty)
            }
            Text(source).font(Labs.caption).foregroundStyle(Labs.muted).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
        }
    }

    private var screenshot: some View {
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            HStack(spacing: Labs.radiusXS) {
                if !detail.viewports.isEmpty {
                    LabsSegmented(items: detail.viewports, label: { $0.title }, selection: $viewport)
                        .accessibilityLabel("截图尺寸")
                }
                Spacer(minLength: Labs.radiusXS)
                if let summary {
                    Text("\(summary.width.formatted(.number.precision(.fractionLength(0)))) × \(summary.height.formatted(.number.precision(.fractionLength(0))))")
                        .font(Labs.micro).monospacedDigit().foregroundStyle(Labs.muted).lineLimit(1)
                }
            }
            if summary != nil {
                CaptureImage(url: detail.screenshot(shownViewport), thumbnail: false)
                    .frame(maxWidth: shownViewport == .mobile ? CaptureViewport.mobile.size.width : .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: Labs.radiusS))
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("\(shownViewport.title)整页截图")
            } else {
                LabsHint(text: "没有可预览的截图。", symbol: "photo")
            }
        }.padding(Labs.radiusL).frame(maxWidth: .infinity, alignment: .topLeading)
            .background(Labs.subtle, in: RoundedRectangle(cornerRadius: Labs.radiusM))
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: Labs.radiusM) {
            if detail.manifest.status == .partial {
                VStack(alignment: .leading, spacing: Labs.radiusS) {
                    Label("部分完成", systemImage: "exclamationmark.triangle").font(Labs.bodyMedium)
                    ForEach(Array(detail.partialReasons.enumerated()), id: \.offset) { _, reason in
                        Text(reason).font(Labs.caption).fixedSize(horizontal: false, vertical: true)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(Labs.radiusM)
                    .foregroundStyle(Labs.warning).background(Labs.warningSoft, in: RoundedRectangle(cornerRadius: Labs.radiusM))
            }
            LabsPanel(padding: Labs.radiusL) {
                VStack(alignment: .leading, spacing: Labs.radiusM) {
                    LabsSectionHeader("抓取内容") {
                        if let summary { LabsBadge(text: "\(summary.assetCount) 项素材") }
                    }
                    if let summary {
                        Grid(alignment: .leading, horizontalSpacing: Labs.radiusM, verticalSpacing: Labs.radiusS) {
                            stat("文字", "texts", summary)
                            stat("图片", "images", summary)
                            stat("矢量", "svgs", summary)
                            stat("容器", "elements", summary)
                            stat("截图区域", "regions", summary)
                        }.font(Labs.caption).foregroundStyle(Labs.muted)
                        Divider()
                        Text("网页使用的字体").font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                        Text(summary.fonts.isEmpty ? "未记录字体" : summary.fonts.joined(separator: "、"))
                            .font(Labs.caption).foregroundStyle(Labs.muted).textSelection(.enabled)
                        LabsHint(text: "缺失字体由 Figma 插件在导入时检查")
                    }
                    if detail.manifest.status != .partial {
                        ForEach(Array(Set(detail.manifest.warnings + (summary?.warnings ?? []) + detail.manifest.failures)).sorted(), id: \.self) { warning in
                            Text(warning).font(Labs.caption).foregroundStyle(Labs.warning)
                        }
                    }
                    if !detail.manifest.notes.isEmpty {
                        Text(detail.manifest.notes).font(Labs.micro).foregroundStyle(Labs.muted)
                    }
                }
            }
            LabsPanel(padding: Labs.radiusL) {
                VStack(alignment: .leading, spacing: Labs.radiusS) {
                    Text("保存与交付").font(Labs.bodyMedium).foregroundStyle(Labs.ink).padding(.bottom, Labs.radiusXS)
                    LabsButton(title: "存入项目素材", symbol: "tray.and.arrow.down", fullWidth: true, action: chooseAssets)
                    LabsButton(title: "导出 Figma 图层包", symbol: "arrow.down.doc", fullWidth: true, action: export)
                    LabsButton(title: "发送到 Figma", symbol: "paperplane", fullWidth: true, action: send)
                        .disabled(!canSend)
                        .help(bridgeState == nil ? CaptureModel.bridgeUnavailable : "将当前抓取排队，等待插件接收")
                    LabsHint(text: bridgeText, symbol: "link")
                    if let deliveryResult {
                        Text(deliveryResult.text).font(Labs.caption).foregroundStyle(deliveryTone(deliveryResult)).textSelection(.enabled)
                    } else if queuedID != nil {
                        Text("已排队，等待插件取走。").font(Labs.caption).foregroundStyle(Labs.muted)
                    }
                    if showPluginInstallation { CapturePluginInstallation(folder: pluginDirectory) }
                }.disabled(busy)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var showPluginInstallation: Bool {
        switch bridgeState {
        case nil, .connected: return false
        default: return true
        }
    }

    private var bridgeText: String {
        switch bridgeState {
        case nil: return CaptureModel.bridgeUnavailable
        case .stopped: return "未启动连接，发送时会启动本机桥接。"
        case let .listening(port): return "等待插件连接，端口 \(port)。"
        case let .connected(port, _): return "已连接 Figma 插件，端口 \(port)。"
        case let .failed(reason): return reason
        }
    }

    private func deliveryTone(_ result: CaptureFigmaDelivery.Result) -> Color {
        switch result {
        case .queued, .taken: return Labs.muted
        case .succeeded: return Labs.success
        case .failed: return Labs.error
        }
    }

    private func stat(_ name: String, _ key: String, _ summary: CaptureViewSummary) -> some View {
        GridRow {
            Text(name)
            Spacer(minLength: Labs.radiusM)
            Text(summary.stats[key, default: 0].formatted()).monospacedDigit().foregroundStyle(Labs.ink)
        }
    }
}

struct CaptureAssetPicker: View {
    let catalog: CaptureAssetCatalog
    @ObservedObject var library: ProjectLibrary
    @ObservedObject var model: CaptureModel
    let report: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selection: CaptureAssetSelection
    @State private var destination: AssetDestination
    @State private var busy = false
    @State private var problem: String?
    private let defaultProjectID: String?

    init(catalog: CaptureAssetCatalog, defaultProjectID: String?, library: ProjectLibrary, model: CaptureModel,
         initialSelection: Set<String> = [], report: @escaping (String) -> Void) {
        self.catalog = catalog; self.defaultProjectID = defaultProjectID; self.library = library; self.model = model; self.report = report
        _selection = State(initialValue: .init(items: catalog.items, ids: initialSelection.intersection(catalog.items.map(\.id))))
        let valid = library.items.first { $0.id == defaultProjectID && $0.status == .available }
        _destination = State(initialValue: valid.map { .project($0.id) } ?? .library)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.gridGap) {
            LabsSectionHeader("存入项目素材", subtitle: "选择整页截图或从网页归档的图片") {
                if catalog.items.contains(where: \.example) { LabsBadge(text: "示意数据", tone: .accent) }
            }
            HStack {
                Picker("存入", selection: $destination) {
                    Text("公共素材库").tag(AssetDestination.library)
                    ForEach(library.items.filter { $0.status == .available }) { project in
                        Text(project.id == defaultProjectID ? "当前项目 · \(project.name)" : project.name).tag(AssetDestination.project(project.id))
                    }
                }.fixedSize().font(Labs.caption)
                Spacer(minLength: Labs.radiusXS)
                LabsButton(title: selection.ids.count == catalog.items.count ? "取消全选" : "全选", kind: .quiet) {
                    selection.ids = selection.ids.count == catalog.items.count ? [] : Set(catalog.items.map(\.id))
                }.disabled(catalog.items.isEmpty)
            }.disabled(busy)
            if defaultProjectID == nil {
                LabsHint(text: "此抓取不归属项目。可先选择要保存到的项目，也可存入公共素材库。")
            } else if !library.items.contains(where: { $0.id == defaultProjectID && $0.status == .available }) {
                LabsHint(text: "抓取所属项目不可写，可选择其它可写项目或公共素材库。")
            }
            if !library.isAvailable { LabsHint(text: "项目存储不可用。", symbol: "exclamationmark.circle") }
            if let warning = catalog.warning { LabsHint(text: warning, symbol: "exclamationmark.circle") }
            if let problem {
                ScrollView { Text(problem).font(Labs.caption).foregroundStyle(Labs.error).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: Labs.coverHeight)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Labs.radiusXS) {
                    ForEach(catalog.items) { item in row(item) }
                }
            }.disabled(busy)
            if catalog.items.isEmpty { LabsHint(text: "没有可存入的截图或图片。") }
            HStack {
                Text("已选 \(selection.ids.count) 项").font(Labs.caption).foregroundStyle(Labs.muted)
                if busy { ProgressView().controlSize(.small).accessibilityLabel("正在保存") }
                Spacer()
                LabsButton(title: "取消") { dismiss() }.disabled(busy)
                LabsButton(title: "存入素材", symbol: "tray.and.arrow.down", kind: .primary, action: save)
                    .disabled(busy || selection.ids.isEmpty || !library.isAvailable)
            }
        }.padding(Labs.pagePadding).frame(width: Labs.sheetWidth, height: Labs.settingsHeight)
            .background(Labs.paper).interactiveDismissDisabled(busy)
    }

    private func row(_ item: CaptureAssetItem) -> some View {
        Toggle(isOn: Binding(get: { selection.ids.contains(item.id) }, set: { value in
            if value != selection.ids.contains(item.id) { selection.toggle(item.id) }
        })) {
            HStack(spacing: Labs.radiusM) {
                CaptureImage(url: item.screenshot, archivedImage: item.archive).frame(width: Labs.controlHeight * 2, height: Labs.listRowHeight)
                    .background(Labs.wash, in: RoundedRectangle(cornerRadius: Labs.radiusS))
                VStack(alignment: .leading, spacing: Labs.radiusXS) {
                    Text(item.title).font(Labs.bodyMedium).foregroundStyle(Labs.ink).lineLimit(1)
                    Text(item.screenshot != nil ? "整页截图" : "归档素材").font(Labs.micro).foregroundStyle(Labs.muted)
                }
                Spacer()
            }
        }.toggleStyle(.checkbox).padding(Labs.radiusM).frame(maxWidth: .infinity, alignment: .leading)
            .background(selection.ids.contains(item.id) ? Labs.accentSoft : Labs.subtle, in: RoundedRectangle(cornerRadius: Labs.radiusM))
    }

    private func save() {
        busy = true; problem = nil
        let selection = selection, destination = destination
        Task {
            defer { busy = false }
            do { report(try await model.save(selection, to: destination)); dismiss() }
            catch { problem = error.localizedDescription }
        }
    }
}

struct CapturePluginInstallation: View {
    let folder: URL?
    @State private var problem: String?
    var body: some View {
        if let folder {
            LabsHint(text: "点下方按钮会把插件复制到「文稿/Labs Design/Figma 插件」并选中 manifest.json；在 Figma 桌面端选择「插件 → 开发 → 从 manifest 导入插件」，选这个文件。")
            LabsButton(title: "在访达中显示插件", symbol: "folder", kind: .quiet) {
                problem = CapturePluginInstaller.reveal(source: folder)
            }
            if let problem { LabsHint(text: problem) }
        } else {
            LabsHint(text: "找不到内置插件文件夹，请从导出的图层包中导入 manifest.json。")
        }
    }
}

struct CaptureHelp: View {
    let pluginDirectory: URL?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: Labs.gridGap) {
            LabsSectionHeader("首次使用", subtitle: "将网页图层导入 Figma")
            CapturePluginInstallation(folder: pluginDirectory)
            Text("离线导入：解压 Figma 图层包，在插件内选择包中的 figma-import.json。\n实时投递：打开插件的「连接 Labs Design」页签，再在此点「发送到 Figma」。")
                .font(Labs.body).foregroundStyle(Labs.ink).textSelection(.enabled)
            LabsHint(text: "缺失字体由 Figma 插件在导入时检查。")
            HStack { Spacer(); LabsButton(title: "完成", kind: .primary) { dismiss() } }
        }.padding(Labs.pagePadding).frame(width: Labs.settingsWidth).background(Labs.paper)
    }
}
