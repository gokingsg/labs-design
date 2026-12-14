import LabsWebsiteCore
import SwiftUI

struct WebsiteDesignInspector: View {
    @ObservedObject var model: WebsiteCanvasModel
    @State private var report: WebsiteVersionRecord?
    @State private var showVersions = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                LabsSectionHeader("设计检查器", subtitle: "双宽证据与历史版本")
                if let message = model.fillMessage { LabsHint(text: message) }
                LabsPanel(tinted: true, padding: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        WebsiteStyleSummary(style: model.style)
                        LabsButton(title: "选择风格", symbol: "paintpalette", fullWidth: true) { model.drawer = .styles }
                    }
                }
                WebsiteAppearanceControls(model: model).disabled(!model.canEdit)
                Divider()
                Picker("当前区块", selection: Binding(get: { model.selection.block }, set: { model.select(block: $0) })) {
                    Text("在预览中点选").tag(nil as String?)
                    ForEach(Array(model.draft.blocks.enumerated()), id: \.element.id) { i, block in
                        Text("\(i + 1) · " + block.name).tag(Optional(block.id))
                    }
                }.font(Labs.caption)
                if let block = model.selectedBlock {
                    WebsiteLayoutControls(model: model, block: block).disabled(!model.canEdit)
                    LabsButton(title: "编辑此区块内容", symbol: "pencil", fullWidth: true) { model.stage = .content }
                }
                Divider()
                if let version = model.currentVersion ?? model.versions.first {
                    LabsSectionHeader("本机检查", subtitle: "v\(version.version) · \(model.currentVersion == nil ? "历史版本" : "当前版本")")
                    ForEach(WebsiteWidths.all, id: \.self) { width in
                        HStack {
                            Text("\(width) px").font(Labs.body)
                            Spacer()
                            LabsBadge(text: version.widths.contains(width) ? "已渲染" : "缺少渲染",
                                      tone: version.widths.contains(width) ? .success : .warning)
                        }
                    }
                    LabsButton(title: "查看检查报告", symbol: "doc.text.magnifyingglass", fullWidth: true) { report = version }
                } else {
                    LabsHint(text: "保存版本后将显示双宽检查报告。")
                }
                LabsButton(title: "设计版本 · \(model.versions.count)", symbol: "clock", fullWidth: true) { showVersions = true }
            }.padding(12)
        }
        .background(Labs.paper)
        .sheet(item: $report) { version in WebsiteCheckReport(version: version) }
        .onChange(of: model.project) { _, _ in report = nil }
        .sheet(isPresented: $showVersions) { WebsiteVersionsSheet(model: model) }
    }
}

struct WebsiteCheckReport: View {
    let version: WebsiteVersionRecord
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LabsSectionHeader("页面检查报告", subtitle: "桌面 1440 px · 移动 375 px · v\(version.version)") {
                LabsButton(title: "关闭") { dismiss() }
            }
            ScrollView {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(WebsiteWidths.all, id: \.self) { width in
                        LabsPanel(padding: 12) {
                            VStack(alignment: .leading, spacing: 7) {
                                LabsSectionHeader("\(width) px", subtitle: version.widths.contains(width) ? "已渲染" : "未渲染")
                                ForEach(WebsiteCheck.Kind.allCases, id: \.self) { kind in
                                    Divider()
                                    checkRow(width, kind)
                                }
                            }
                        }
                    }
                }
            }
        }.padding(Labs.pagePadding).frame(width: Labs.sheetWidth, height: 540).background(Labs.paper)
    }

    private func checkRow(_ width: Int, _ kind: WebsiteCheck.Kind) -> some View {
        let checks = version.checks.filter { $0.width == width && $0.kind == kind }
        let passed = !checks.isEmpty && checks.allSatisfy(\.passed)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(kind.title).font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                Spacer()
                LabsBadge(text: checks.isEmpty ? "无记录" : passed ? "通过" : "未通过",
                          tone: checks.isEmpty ? .warning : passed ? .success : .danger)
            }
            let details = checks.map(\.detail).filter { !$0.isEmpty }.joined(separator: "\n")
            Text(details.isEmpty ? (checks.isEmpty ? "此项检查没有记录。" : "无附加说明。") : details)
                .font(Labs.caption).foregroundStyle(Labs.muted).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 请求与确认分开；确认时重新核对项目与目标版本。
struct WebsiteRestoreRequest {
    private(set) var target: WebsiteVersionRecord?
    private var project: WebsiteProject?

    @MainActor mutating func request(_ version: WebsiteVersionRecord, model: WebsiteCanvasModel) {
        project = model.project; target = version
    }

    mutating func cancel() { project = nil; target = nil }

    @MainActor mutating func confirm(model: WebsiteCanvasModel) {
        defer { cancel() }
        guard let project, project == model.project, model.canEdit, let target, target.snapshot != nil,
              model.versions.contains(where: { $0.id == target.id }) else { return }
        model.restore(target.id)
    }
}

struct WebsiteVersionsSheet: View {
    @ObservedObject var model: WebsiteCanvasModel
    @Environment(\.dismiss) private var dismiss
    @State private var restore = WebsiteRestoreRequest()
    @State private var showRestoreConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabsSectionHeader("设计版本", subtitle: "每次生成保存一个版本；恢复可撤销。") {
                LabsButton(title: "关闭") { dismiss() }
            }
            if model.versions.isEmpty { LabsHint(text: "还没有设计版本。") }
            else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(model.versions) { version in
                            HStack(spacing: 12) {
                                Text("v\(version.version)").font(Labs.title).foregroundStyle(Labs.ink)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(SiteStyles.style(version.style)?.name ?? version.style) · \(version.blockCount) 个区块")
                                        .font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                                    Text(version.createdAt, format: .dateTime.year().month().day().hour().minute())
                                        .font(Labs.caption).foregroundStyle(Labs.muted)
                                }
                                Spacer()
                                if let project = model.project {
                                    let files = WebsiteVersionFiles(project: project, version: version)
                                    LabsButton(title: "查看截图") {
                                        let urls = WebsiteWidths.all.compactMap { files.screenshotURL($0) }
                                        if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
                                    }.disabled(version.widths.isEmpty)
                                }
                                if model.currentVersion?.id == version.id {
                                    LabsBadge(text: "当前", tone: .accent)
                                } else {
                                    LabsButton(title: "恢复此版本") {
                                        restore.request(version, model: model)
                                        showRestoreConfirmation = true
                                    }.disabled(!model.canEdit || version.snapshot == nil)
                                }
                            }.frame(minHeight: Labs.listRowHeight)
                            Divider()
                        }
                    }
                }
            }
        }
        .padding(Labs.pagePadding).frame(width: 520, height: 380, alignment: .topLeading).background(Labs.paper)
        .alert("恢复此版本？", isPresented: $showRestoreConfirmation, presenting: restore.target) { _ in
            Button("恢复") { restore.confirm(model: model) }
            Button("取消", role: .cancel) { restore.cancel() }
        } message: { version in
            Text("将 v\(version.version) 的区块与风格写回草稿，不影响历史版本和素材分组。")
        }
    }
}
