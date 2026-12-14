import Foundation
import LabsProjectStore
import LabsWebsiteCore
import LabsWebsiteRender

@MainActor final class WebsitePipeline: WebsitePipelining {
    private static var activeRoots: Set<URL> = []
    private let store: any WebsiteStoring
    private let renderer: any WebsiteRendering
    private let validator: any WebsiteValidating.Type
    private let builder: any SiteBuilding.Type

    init(store: any WebsiteStoring, renderer: any WebsiteRendering,
         validator: any WebsiteValidating.Type = WebsiteValidation.self,
         builder: any SiteBuilding.Type = SiteBuilder.self) {
        self.store = store
        self.renderer = renderer
        self.validator = validator
        self.builder = builder
    }

    func generate(_ draft: WebsiteDraft, project: WebsiteProject,
                  progress: @escaping @MainActor (WebsiteRenderProgress) -> Void) async throws -> WebsiteVersionRecord {
        try await generate(draft, project: project, allowIncomplete: false, progress: progress)
    }

    func generate(_ draft: WebsiteDraft, project: WebsiteProject, allowIncomplete: Bool,
                  progress: @escaping @MainActor (WebsiteRenderProgress) -> Void) async throws -> WebsiteVersionRecord {
        let root = project.root.resolvingSymlinksInPath().standardizedFileURL
        guard Self.activeRoots.insert(root).inserted else { throw WebsiteError("该项目正在生成，请稍候。") }
        defer { Self.activeRoots.remove(root) }
        var slot: WebsiteRenderSlot?
        var stage = WebsiteRenderProgress.validating
        do {
            progress(stage)
            guard project.writable else { throw WebsiteError("项目为只读，无法生成网站。") }
            let assets = try await Task.detached { try Self.assets(in: project) }.value
            try Task.checkCancellation()
            let blocking = validator.issues(draft, availableAssets: Set(assets.keys)).blocking + draft.deliveryIssues
            if !allowIncomplete && !blocking.isEmpty {
                throw WebsiteError("内容检查未通过：\(blocking.prefix(3).map(\.message).joined(separator: "；"))")
            }

            stage = .building
            progress(stage)
            guard let style = SiteStyles.resolve(draft: draft.style, project: project.style) else {
                throw WebsiteError("无法加载网站风格。")
            }
            let files = blocking.isEmpty
                ? builder.files(draft: draft, style: style, projectName: project.name) { assets[$0] }
                : SiteBuilder.preview(draft: draft, style: style, projectName: project.name) { assets[$0] }
            if blocking.isEmpty, let note = files.notes.first { throw WebsiteError(note) }
            stage = .writing
            progress(stage)
            let reserved = try store.reserveRender(project)
            slot = reserved
            try await Task.detached { try Self.write(files, to: reserved.temporaryURL) }.value
            try Task.checkCancellation()

            var widths: [Int] = []
            var checks: [WebsiteCheck] = []
            for width in WebsiteWidths.all {
                stage = .rendering(width: width)
                progress(stage)
                let output = try await renderer.render(siteFolder: reserved.temporaryURL, widths: [width])
                try Task.checkCancellation()
                if output.screenshots[width] == WebsiteVersionRecord.screenshotName(width: width) { widths.append(width) }
                checks.append(WebsiteCheck(kind: .content, width: width, passed: blocking.isEmpty,
                                           detail: blocking.isEmpty ? "内容校验通过。" : "设计稿已保存，导出网页前请补全内容。"))
                checks += output.checks
            }

            stage = .committing
            progress(stage)
            try Task.checkCancellation()
            return try store.commitRender(reserved, record: WebsiteVersionRecord(
                id: reserved.finalURL.lastPathComponent, version: reserved.version, runID: reserved.runID,
                createdAt: Date(), style: style.id, blockCount: draft.blocks.count, widths: widths,
                checks: checks, folder: reserved.folder, snapshot: draft
            ), project)
        } catch {
            if let slot { store.discardRender(slot) }
            if error is CancellationError || Task.isCancelled { throw WebsiteError("已取消网站生成。") }
            if let error = error as? WebsiteError { throw error }
            throw WebsiteError("网站生成失败：\(stage.title)。")
        }
    }

    nonisolated static func assets(in project: WebsiteProject) throws -> [String: SiteAssetSource] {
        let collection = try AssetCollection(root: project.root, readOnly: true)
        let extensions = ["image/png": "png", "image/jpeg": "jpg", "image/webp": "webp", "image/gif": "gif"]
        var result: [String: SiteAssetSource] = [:]
        for (record, url) in try collection.previewImages() {
            guard let ext = extensions[record.mime.lowercased()] else { continue }
            let reference = "asset:\(project.id)/\(record.id)"
            result[reference] = SiteAssetSource(reference: reference, assetID: record.id, fileURL: url,
                                                fileExtension: ext, width: record.width, height: record.height)
        }
        return result
    }

    nonisolated static func write(_ files: SiteFiles, to folder: URL) throws {
        let fs = FileManager.default
        try fs.createDirectory(at: folder.appendingPathComponent("css"), withIntermediateDirectories: false)
        try Data(files.html.utf8).write(to: folder.appendingPathComponent(SiteFiles.htmlPath))
        try Data(files.css.utf8).write(to: folder.appendingPathComponent(SiteFiles.cssPath))
        if !files.assets.isEmpty {
            try fs.createDirectory(at: folder.appendingPathComponent("assets"), withIntermediateDirectories: false)
        }
        for asset in files.assets {
            try Task.checkCancellation()
            guard let parts = WebsiteLocalFiles.components(asset.path), parts.count == 2, parts.first == "assets",
                  parts.last == "\(asset.source.assetID).\(asset.source.fileExtension)" else {
                throw WebsiteError("站点素材路径无效。")
            }
            try fs.copyItem(at: asset.source.fileURL, to: folder.appendingPathComponent(asset.path))
        }
    }
}
