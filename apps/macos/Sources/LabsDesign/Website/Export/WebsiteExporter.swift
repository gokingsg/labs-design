import Darwin
import Foundation
import LabsProjectStore
import LabsWebCapture
import LabsWebsiteCore
import LabsWebsiteRender

struct WebsiteExporter: WebsiteExporting {
    private let store: any WebsiteStoring
    init(store: any WebsiteStoring) { self.store = store }

    func export(_ version: WebsiteVersionRecord, _ project: WebsiteProject) throws -> WebsiteExportRecord {
        let root = project.root.resolvingSymlinksInPath().standardizedFileURL
        let projectFiles = WebsiteLocalFiles(root: root)
        let gate = gateFailure(version, files: projectFiles)
        if let gate {
            try record(version, project, status: .blocked, file: "", detail: gate)
            throw WebsiteError(gate)
        }
        guard project.writable else { throw WebsiteError("项目为只读，无法导出网站。") }
        let fs = FileManager.default
        let destination = root.appendingPathComponent("导出", isDirectory: true)
        var stage: URL?
        var published: URL?
        defer { if let stage { try? fs.removeItem(at: stage) } }
        do {
            let folder = root.appendingPathComponent(version.folder, isDirectory: true)
            let files = WebsiteLocalFiles(root: folder)
            var archive = ZipWriter()
            let paths = try [SiteFiles.htmlPath, SiteFiles.cssPath] + assetPaths(in: folder)
            // 用审核时的草稿重新计算应交付的文件，只打包与其完全一致的字节。
            var expected: SiteFiles?
            if let snapshot = version.snapshot {
                guard snapshot.deliveryIssues.isEmpty, let style = SiteStyles.style(version.style) else {
                    throw WebsiteError("该版本有未修正的内容或风格问题，请重新保存版本。")
                }
                let assets = try WebsitePipeline.assets(in: project)
                let site = SiteBuilder.files(draft: snapshot, style: style, projectName: project.name) { assets[$0] }
                guard site.notes.isEmpty, Set(paths.dropFirst(2)) == Set(site.assets.map(\.path)) else {
                    throw WebsiteError("图片清单与已审阅版本不一致，请重新保存版本。")
                }
                expected = site
            }
            for path in paths {
                let bytes = try files.read(path)
                if let expected {
                    let matches: Bool
                    switch path {
                    case SiteFiles.htmlPath: matches = bytes.elementsEqual(expected.html.utf8)
                    case SiteFiles.cssPath: matches = bytes.elementsEqual(expected.css.utf8)
                    default:
                        guard let source = expected.assets.first(where: { $0.path == path })?.source.fileURL else {
                            throw WebsiteError("图片不属于当前版本。")
                        }
                        matches = try bytes == Data(contentsOf: source, options: .mappedIfSafe)
                    }
                    guard matches else { throw WebsiteError("文件与已审阅版本不一致，请重新保存版本。") }
                }
                try archive.append(path: path, data: bytes)
            }

            try fs.createDirectory(at: destination, withIntermediateDirectories: true)
            guard try fileType(destination) == .typeDirectory else { throw WebsiteError("导出目录无效。") }
            let temporary = destination.appendingPathComponent(".website-\(UUID().uuidString).zip")
            stage = temporary
            try archive.finish().write(to: temporary, options: .withoutOverwriting)
            let base = SafeName.sanitize(project.name)
            for number in 1...Int.max {
                let suffix = "-网站-v\(version.version)" + (number == 1 ? "" : " \(number)")
                let filename = Self.fitted(base, suffix: suffix) + ".zip"
                let final = destination.appendingPathComponent(filename)
                // 同目录发布，不覆盖，即使另一个调用刚刚占用了这个名称。
                if renamex_np(temporary.path, final.path, UInt32(RENAME_EXCL)) == 0 {
                    published = final
                    return try record(version, project, status: .ok, file: "导出/\(filename)", detail: nil)
                }
                guard errno == EEXIST else { throw WebsiteError("无法发布网站导出包。") }
            }
            throw WebsiteError("无法分配网站导出文件名。")
        } catch {
            if let published { try? fs.removeItem(at: published) }
            if let error = error as? WebsiteError { throw error }
            throw WebsiteError("无法写入网站导出包。")
        }
    }

    private func gateFailure(_ version: WebsiteVersionRecord, files: WebsiteLocalFiles) -> String? {
        let missing = WebsiteWidths.all.filter { !version.widths.contains($0) }
        if !missing.isEmpty { return "缺少 \(missing.map(String.init).joined(separator: "、")) 宽度的渲染。" }
        if !version.exportable {
            let failed = version.checks.filter { !$0.passed }.count
            if failed > 0 { return "有 \(failed) 项检查未通过。" }
            if version.checks.isEmpty { return "缺少渲染检查记录。" }
            return "渲染宽度记录无效。"
        }
        guard let parts = WebsiteLocalFiles.components(version.folder), parts.count == 3,
              parts[0] == "产出", parts[1] == "网站", parts[2] == version.id else { return "渲染目录记录无效。" }
        let required = [SiteFiles.htmlPath, SiteFiles.cssPath] + WebsiteWidths.all.map(WebsiteVersionRecord.screenshotName)
        let absent = required.filter { !files.contains(version.folder + "/" + $0) }
        return absent.isEmpty ? nil : "渲染文件缺失：\(absent.joined(separator: "、"))。"
    }

    @discardableResult private func record(_ version: WebsiteVersionRecord, _ project: WebsiteProject,
                                           status: WebsiteExportRecord.Status, file: String, detail: String?) throws -> WebsiteExportRecord {
        let record = WebsiteExportRecord(id: UUID().uuidString.lowercased(), version: version.version,
                                         at: Date(), file: file, status: status, error: detail)
        do { try store.appendExport(record, project) }
        catch { throw WebsiteError("无法保存网站导出记录。\(detail.map { "原因：\($0)" } ?? "")") }
        return record
    }

    private func assetPaths(in folder: URL) throws -> [String] {
        let fs = FileManager.default
        let assets = folder.appendingPathComponent("assets", isDirectory: true)
        guard let type = try fileType(assets) else { return [] }
        guard type == .typeDirectory else { throw WebsiteError("渲染素材目录无效。") }
        var files: [String] = []
        var pending = ["assets"]
        while let path = pending.popLast() {
            for name in try fs.contentsOfDirectory(atPath: folder.appendingPathComponent(path).path) {
                let relative = path + "/" + name
                switch try fileType(folder.appendingPathComponent(relative)) {
                case .typeDirectory: pending.append(relative)
                case .typeRegular: files.append(relative)
                default: throw WebsiteError("渲染素材不是普通文件：\(relative)")
                }
            }
        }
        return files.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
    }

    private func fileType(_ url: URL) throws -> FileAttributeType? {
        do { return try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile { return nil }
    }

    private static func fitted(_ name: String, suffix: String) -> String {
        var remaining = 255 - suffix.utf8.count - ".zip".utf8.count
        let prefix = name.prefix(max(0, 80 - suffix.count)).prefix { character in
            remaining -= String(character).utf8.count
            return remaining >= 0
        }
        return (prefix.isEmpty ? "未命名" : String(prefix)) + suffix
    }
}
