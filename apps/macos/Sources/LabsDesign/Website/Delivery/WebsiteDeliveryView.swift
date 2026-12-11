import AppKit
import LabsProjectStore
import LabsWebsiteCore
import SwiftUI

struct WebsiteDeliveryGate {
    let version: WebsiteVersionRecord?
    let matchesDraft: Bool
    let writable: Bool

    var canExport: Bool { writable && matchesDraft && version?.exportable == true }

    var blockers: [String] {
        var reasons = version?.exportBlockers ?? ["尚未生成设计版本。"]
        if version != nil && !matchesDraft { reasons.append("草稿已修改，需重新生成或恢复相应版本。") }
        if !writable { reasons.append("项目不可写，不能导出 ZIP。") }
        return reasons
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
    @State private var exported: URL?
    @State private var exportFailure: String?
    @State private var saveMessage: String?
    @State private var saving = false

    var body: some View {
        let current = model.currentVersion
        let gate = WebsiteDeliveryGate(version: current ?? model.versions.first, matchesDraft: current != nil, writable: model.project != nil && !model.readOnly)
        PageScaffold {
            LabsToolbar(title: "交付与导出", subtitle: "导出已通过桌面与移动端检查的静态网站") {
                LabsButton(title: "返回设计", symbol: "chevron.left") { model.stage = .design }
                LabsButton(title: "导出 ZIP", symbol: "arrow.down.doc", kind: .primary) { export() }
                    .disabled(!gate.canExport || !model.canEdit)
            }
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: Labs.gridGap) {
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
                    } else { LabsHint(text: "没有与当前草稿对应的双宽截图。请前往设计阶段生成。") }
                    exportHistory
                }
                .frame(maxWidth: Labs.contentMaxWidth, alignment: .leading)
                .padding(Labs.pagePadding).padding(.bottom, Labs.pageBottom)
            }
        }
        .onChange(of: model.project) { _, _ in exported = nil; exportFailure = nil; saveMessage = nil }
        .onChange(of: current?.id) { _, _ in saveMessage = nil }
    }

    private func gatePanel(_ gate: WebsiteDeliveryGate) -> some View {
        LabsPanel(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                LabsSectionHeader("导出门禁", subtitle: gate.version.map { "v\($0.version)" }) {
                    LabsBadge(text: gate.canExport ? "可以导出" : "暂不可导出", tone: gate.canExport ? .success : .warning)
                }
                ForEach(WebsiteWidths.all, id: \.self) { width in
                    gateRow("\(width) px 已渲染", ok: gate.rendered(width))
                    gateRow("\(width) px 的 6 项检查齐全且通过", ok: gate.checksPass(width))
                }
                gateRow("草稿与版本一致", ok: gate.matchesDraft)
                ForEach(gate.blockers, id: \.self) { reason in
                    Text(reason).font(Labs.caption).foregroundStyle(Labs.error).fixedSize(horizontal: false, vertical: true)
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
        exported = WebsiteDeliveryActions.export(model: model)
        exportFailure = exported == nil ? model.lastError ?? "当前版本不满足导出条件。" : nil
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
