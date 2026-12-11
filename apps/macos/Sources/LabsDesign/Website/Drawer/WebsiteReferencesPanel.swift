import LabsWebCapture
import LabsWebsiteCore
import SwiftUI

struct WebsiteCaptureReference: Sendable {
    let detail: CaptureDetail
    let screenshots: [CaptureViewport: CaptureAssetItem]

    static func load(_ record: CaptureRecord, root: URL) throws -> Self {
        let store = FileCaptureStore()
        let location = CaptureLocation.project(root: root)
        let detail = CaptureDetail(manifest: try store.manifest(for: record, in: location),
                                   folder: try store.folderURL(for: record, in: location))
        let title = detail.manifest.title.isEmpty ? "网页抓取" : detail.manifest.title
        let source = detail.manifest.finalURL.isEmpty ? detail.manifest.url : detail.manifest.finalURL
        let items = detail.viewports.compactMap { viewport -> (CaptureViewport, CaptureAssetItem)? in
            guard let url = detail.screenshot(viewport), FileManager.default.isReadableFile(atPath: url.path) else { return nil }
            // 与网页抓取页共用截图存入素材的草稿格式，不读取额外的图层归档。
            return (viewport, CaptureAssetItem(id: "截图-\(viewport.rawValue)", title: "\(title) · \(viewport.title)截图",
                                                sourceURL: source, example: detail.isExample, payload: .screenshot(url)))
        }
        return Self(detail: detail, screenshots: Dictionary(uniqueKeysWithValues: items))
    }
}

@MainActor
struct WebsiteReferencesPanel: View {
    @ObservedObject var model: WebsiteCanvasModel
    @ObservedObject var actions: WebsiteArchiveActions
    @State private var records: [CaptureRecord]?
    @State private var notice: String?

    var body: some View {
        WebsiteDrawerPanel(title: "参考") {
            Text("本项目的网页抓取").font(Labs.caption).foregroundStyle(Labs.muted)
            if actions.busy { LabsHint(text: "正在处理素材…") }
            if let message = notice ?? actions.notice(for: model.project) { LabsHint(text: message) }
        } content: {
            if let records, let project = model.project {
                if records.isEmpty { LabsHint(text: "暂无抓取记录。可以在「网页抓取」中抓取参考网页。") }
                ForEach(records) { record in
                    WebsiteReferenceCard(record: record, root: project.root, groups: destinations,
                                         canSave: model.canEdit && !actions.busy) { item, group in
                        save(item, group: group, project: project)
                    }
                }
            } else if model.project == nil {
                LabsHint(text: "选择项目后查看网页抓取记录。")
            } else if notice == nil {
                LabsHint(text: "正在读取抓取记录…")
            }
        }
        .task(id: model.project?.root) {
            records = nil
            notice = nil
            guard let root = model.project?.root else { return }
            let result = await Task.detached(priority: .utility) { Result { try FileCaptureStore().list(.project(root: root)) } }.value
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let list): records = list
            case .failure(let error): notice = error.localizedDescription
            }
        }
    }

    private var destinations: [String] {
        let groups = model.draft.assetGroups
        return if groups.contains("其它") || groups.count >= WebsiteLimits.assetGroups { groups } else { groups + ["其它"] }
    }

    private func save(_ item: CaptureAssetItem, group: String, project: WebsiteProject) {
        guard model.canEdit, !actions.busy, model.project == project else { return }
        if !model.draft.assetGroups.contains(group), !model.addAssetGroup(group) { return }
        notice = nil
        actions.perform(in: model) { archive in
            do { try archive.saveCapture(item, group: group); return "已存入素材「\(group)」。" }
            catch { return error.localizedDescription }
        }
    }
}

@MainActor
private struct WebsiteReferenceCard: View {
    let record: CaptureRecord
    let root: URL
    let groups: [String]
    let canSave: Bool
    let save: (CaptureAssetItem, String) -> Void
    @State private var reference: WebsiteCaptureReference?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: Labs.radiusS) {
            WebsiteThumbnail(url: reference?.screenshots[.pc]?.screenshot ?? reference?.screenshots[.mobile]?.screenshot,
                             fingerprint: record.id, pixels: 400)
                .frame(height: Labs.canvasTileHeight * 2)
                .clipShape(RoundedRectangle(cornerRadius: Labs.radiusS))
            Text(record.title.isEmpty ? "网页抓取" : record.title).font(Labs.bodyMedium).foregroundStyle(Labs.ink).lineLimit(2)
            Text(record.url).font(Labs.caption).foregroundStyle(Labs.muted).lineLimit(1).truncationMode(.middle).help(record.url)
            Text(record.capturedAt.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute()
                .locale(Locale(identifier: "zh_CN"))))
                .font(Labs.caption).foregroundStyle(Labs.muted)
            if reference?.detail.isExample == true { LabsHint(text: "示例抓取") }
            if let reference, !reference.screenshots.isEmpty {
                Menu("存入素材") {
                    ForEach(CaptureViewport.allCases, id: \.self) { viewport in
                        if let item = reference.screenshots[viewport] {
                            Menu("\(viewport.title)截图") {
                                ForEach(groups, id: \.self) { group in Button(group) { save(item, group) } }
                            }
                        }
                    }
                }
                .disabled(!canSave)
            } else if failed || reference != nil { LabsHint(text: "没有可保存的截图。") }
        }
        .modifier(WebsiteDrawerRow())
        .task(id: record) {
            let result = await Task.detached(priority: .utility) { try? WebsiteCaptureReference.load(record, root: root) }.value
            guard !Task.isCancelled else { return }
            reference = result
            failed = result == nil
        }
    }
}
