import AppKit
import LabsProjectStore
import LabsWebsiteCore
import SwiftUI

struct WebsiteDeliveryGate {
    let version: WebsiteVersionRecord?
    let matchesDraft: Bool
    let writable: Bool
    var contentIssues: [String] = []

    var canExport: Bool { writable && matchesDraft && version?.exportable == true && contentIssues.isEmpty }

    var blockers: [String] {
        var reasons = version?.exportBlockers ?? ["尚未生成设计版本。"]
        if version != nil && !matchesDraft { reasons.append("草稿已修改，需重新生成或恢复相应版本。") }
        if !writable { reasons.append("项目不可写，不能导出 ZIP。") }
        return reasons + contentIssues
    }

    func rendered(_ width: Int) -> Bool { version?.widths.contains(width) == true }

    func checksPass(_ width: Int) -> Bool {
        guard let checks = version?.checks.filter({ $0.width == width }), checks.allSatisfy(\.passed) else { return false }
        return Set(checks.map(\.kind)) == Set(WebsiteCheck.Kind.allCases)
    }
}

@MainActor enum WebsiteDeliveryActions {
    static func export(model: WebsiteCanvasModel) -> URL? {
        guard let current = model.currentVersion,
              WebsiteDeliveryGate(version: current, matchesDraft: true, writable: model.canEdit).canExport else { return nil }
        return model.export(current)
    }

    nonisolated static func saveScreenshots(project: WebsiteProject, version: WebsiteVersionRecord) throws -> [AssetRecord] {
        guard project.writable else { throw WebsiteError("项目不可写，无法存入截图。") }
        let files = WebsiteVersionFiles(project: project, version: version)
        guard files.folder != nil else { throw WebsiteError("版本目录无效。") }
        // 先确认两张证据都在，再写素材；不移动版本目录里的原件。
        let drafts = try WebsiteWidths.all.map { width in
            let artifact = WebsiteVersionRecord.screenshotName(width: width)
            return AssetDraft(payload: .data(try files.screenshotData(width)), mime: "image/png",
                              suggestedName: "网站 v\(version.version) · \(width) px",
                              origin: .website(projectID: project.id, version: version.version, artifact: artifact), mock: false)
        }
        let collection = try AssetCollection(root: project.root)
        return try drafts.map { try collection.add($0).record }
    }
}

struct WebsiteDeliveryView: View {
    @ObservedObject var model: WebsiteCanvasModel
    @Environment(\.dismiss) private var dismiss
    @State private var renderTask: Task<Void, Never>?
    @State private var exported: URL?
    @State private var exportFailure: String?
    @State private var saveMessage: String?
    @State private var saving = false
    @State private var exporting = false

    var body: some View {
        let current = model.currentVersion
        let gate = WebsiteDeliveryGate(version: current ?? model.versions.first, matchesDraft: current != nil, writable: model.project != nil && !model.readOnly,
                                       contentIssues: Array(Set(model.blockingIssues.map(\.message) + [model.contentEdits.pendingIssue?.message].compactMap { $0 })).sorted())
        VStack(spacing: 0) {
            LabsToolbar(title: "发布", subtitle: "将静态网站导出为 ZIP 文件") {
                LabsButton(title: "关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                if let renderTask {
                    LabsButton(title: "取消保存") { renderTask.cancel() }
                } else if current == nil && !model.draft.blocks.isEmpty && model.canEdit {
                    LabsButton(title: "保存当前版本", kind: .primary) {
                        renderTask = Task {
                            await model.generate(designDraft: true)
                            renderTask = nil
                        }
                    }
                } else {
                    LabsButton(title: exporting ? "正在核对文件" : "导出 ZIP", symbol: "arrow.down.doc", kind: .primary) { export() }
                        .disabled(!gate.canExport || !model.canEdit || exporting)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Labs.gridGap) {
                    if let renderTask, !renderTask.isCancelled, case .running(let progress) = model.renderState {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text(progress.title).font(Labs.body)
                        }
                    } else if case .failed(let reason) = model.renderState, current == nil {
                        LabsHint(text: reason)
                    }
                    if let exported {
                        LabsPanel(tinted: true, padding: 12) {
                            LabsSectionHeader("已导出 · \(exported.lastPathComponent)") { finderButton(exported) }
                        }
                    }
                    if let exportFailure { Label(exportFailure, systemImage: "exclamationmark.circle").font(Labs.body).foregroundStyle(Labs.error) }
                    HStack(alignment: .top, spacing: Labs.gridGap) {
                        gatePanel(gate)
                        LabsPanel(padding: 14) {
                            VStack(alignment: .leading, spacing: 10) {
                                LabsSectionHeader("压缩包内容", subtitle: "无需联网即可打开首页")
                                ForEach(["index.html", "css/site.css", "assets/（如有图片）"], id: \.self) { file in
                                    Label(file, systemImage: "doc").font(Labs.caption).foregroundStyle(Labs.muted)
                                }
                            }
                        }
                    }
                    if let project = model.project, let current {
                        screenshots(current, project: project)
                    }
                    exportHistory
                }
                .frame(maxWidth: Labs.contentMaxWidth, alignment: .leading)
                .padding(Labs.pagePadding).padding(.bottom, Labs.pageBottom)
            }
        }
        .frame(width: Labs.sheetWidth, height: Labs.settingsHeight)
        .background(Labs.paper)
        .onDisappear { renderTask?.cancel() }
        .onChange(of: model.project) { _, _ in exported = nil; exportFailure = nil; saveMessage = nil }
        .onChange(of: current?.id) { _, _ in saveMessage = nil; exported = nil; exportFailure = nil }
    }

    private func gatePanel(_ gate: WebsiteDeliveryGate) -> some View {
        LabsPanel(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                if !gate.matchesDraft {
                    LabsSectionHeader("发布检查", subtitle: gate.version == nil ? "尚未保存版本" : "当前草稿有改动")
                    if model.draft.blocks.isEmpty {
                        LabsHint(text: "请先在白模中添加区块。")
                    } else if !gate.writable {
                        LabsHint(text: "项目为只读，无法保存版本或导出。")
                    } else {
                        LabsHint(text: "保存当前版本后，将自动检查桌面和手机布局，并生成两张截图。")
                    }
                } else {
                    LabsSectionHeader("发布检查", subtitle: gate.version.map { "v\($0.version)" }) {
                        LabsBadge(text: gate.canExport ? "可以导出" : "暂不可导出", tone: gate.canExport ? .success : .warning)
                    }
                    ForEach(WebsiteWidths.all, id: \.self) { width in
                        gateRow("\(width) px 已渲染", ok: gate.rendered(width))
                        gateRow("\(width) px 的 6 项检查齐全且通过", ok: gate.checksPass(width))
                    }
                    gateRow("内容与页内链接已核对", ok: gate.contentIssues.isEmpty)
                    LabsHint(text: "导出时会核对网页、样式和图片。请在互动预览中确认外部链接及实际业务流程。")
                    ForEach(gate.blockers, id: \.self) { reason in
                        Text(reason).font(Labs.caption).foregroundStyle(Labs.error).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func gateRow(_ title: String, ok: Bool) -> some View {
        Label(title, systemImage: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
            .font(Labs.caption).foregroundStyle(ok ? Labs.success : Labs.error)
            .accessibilityLabel("\(title)：\(ok ? "满足" : "未满足")")
    }

    private func screenshots(_ version: WebsiteVersionRecord, project: WebsiteProject) -> some View {
        let files = WebsiteVersionFiles(project: project, version: version)
        let ready = WebsiteWidths.all.allSatisfy { files.screenshotURL($0) != nil }
        return VStack(alignment: .leading, spacing: 8) {
            LabsSectionHeader("双宽截图", subtitle: "当前版本 v\(version.version)") {
                LabsButton(title: saving ? "正在保存" : "保存截图到素材库", symbol: "tray.and.arrow.down") {
                    saveScreenshots(project, version: version)
                }.disabled(saving || !model.canEdit || !ready)
            }
            if let saveMessage { LabsHint(text: saveMessage) }
            HStack(alignment: .top, spacing: Labs.gridGap) {
                screenshotCard(WebsiteWidths.desktop, files: files, maxWidth: 560)
                screenshotCard(WebsiteWidths.mobile, files: files, maxWidth: 220)
                Spacer(minLength: 0)
            }
        }
    }

    private func screenshotCard(_ width: Int, files: WebsiteVersionFiles, maxWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(WebsiteVersionRecord.screenshotName(width: width)).font(Labs.micro).foregroundStyle(Labs.muted)
            WebsiteArtifactImage(url: files.screenshotURL(width), maxPixels: 3200, label: "\(width) 像素的网站截图")
                .frame(maxWidth: .infinity, maxHeight: 280, alignment: .top)
                .background(Labs.subtle, in: RoundedRectangle(cornerRadius: Labs.radiusM))
        }.frame(maxWidth: maxWidth)
    }

    private var exportHistory: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabsSectionHeader("导出记录", subtitle: "保存到项目文件夹「导出」")
            if model.exports.isEmpty { LabsHint(text: "尚无导出记录。") }
            else {
                LabsPanel(padding: 12) {
                    ForEach(model.exports) { record in
                        let ok = record.status == .ok
                        HStack(spacing: 8) {
                            Image(systemName: ok ? "doc.zipper" : "exclamationmark.circle")
                                .font(Labs.title).foregroundStyle(ok ? Labs.muted : Labs.error)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(ok ? (record.file as NSString).lastPathComponent : "v\(record.version) · 导出受阻")
                                    .font(Labs.bodyMedium).foregroundStyle(Labs.ink)
                                Text(record.at, format: .dateTime.year().month().day().hour().minute())
                                    .font(Labs.caption).foregroundStyle(Labs.muted)
                                if !ok { Text(record.error ?? "没有记录阻断原因。").font(Labs.caption).foregroundStyle(Labs.error) }
                            }
                            Spacer()
                            if ok, let project = model.project,
                               WebsiteLocalFiles(root: project.root).contains(record.file) {
                                finderButton(project.root.appendingPathComponent(record.file))
                            } else if !ok { LabsBadge(text: "受阻", tone: .danger) }
                        }.padding(.vertical, 8)
                        if record.id != model.exports.last?.id { Divider() }
                    }
                }
            }
        }
    }

    private func finderButton(_ url: URL) -> some View {
        LabsButton(title: "在访达中显示", symbol: "folder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    private func export() {
        model.clearError()
        guard !exporting else { return }
        exporting = true
        exported = nil
        exportFailure = nil
        let project = model.project
        let version = model.currentVersion?.id
        Task {
            defer { exporting = false }
            do {
                let url = try await model.exportCurrentVersion()
                if project == model.project && version == model.currentVersion?.id { exported = url }
            } catch {
                if project == model.project { exportFailure = error.localizedDescription }
            }
        }
    }

    private func saveScreenshots(_ project: WebsiteProject, version: WebsiteVersionRecord) {
        guard !saving, model.canEdit else { return }
        saving = true; saveMessage = nil
        Task {
            defer { saving = false }
            do {
                let records = try await Task.detached(priority: .utility) {
                    try WebsiteDeliveryActions.saveScreenshots(project: project, version: version)
                }.value
                if model.project == project { model.refreshImages() }
                if model.project == project, model.currentVersion?.id == version.id {
                    saveMessage = "已存入或复用 \(records.count) 张截图。"
                }
            } catch {
                if model.project == project {
                    model.refreshImages()
                    if model.currentVersion?.id == version.id { saveMessage = "未能保存全部截图：\(error.localizedDescription)" }
                }
            }
        }
    }
}
