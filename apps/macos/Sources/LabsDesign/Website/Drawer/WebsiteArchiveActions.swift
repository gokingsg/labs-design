import SwiftUI
import UniformTypeIdentifiers

/// 抽屉内串行写入素材；切面板不取消已发起的复制，也不把结果刷新到另一项目。
@MainActor
final class WebsiteArchiveActions: ObservableObject {
    @Published private(set) var busy = false
    @Published private(set) var message: String?
    private var messageProject: WebsiteProject?

    func notice(for project: WebsiteProject?) -> String? { messageProject == project ? message : nil }

    func perform(in model: WebsiteCanvasModel, work: @escaping @Sendable (WebsiteAssetArchive) -> String?) {
        guard !busy, model.canEdit, let project = model.project else { return }
        let archive = WebsiteAssetArchive(project: project, enabled: model.canEdit)
        busy = true
        message = nil
        messageProject = project
        Task {
            let notice = await Task.detached(priority: .userInitiated) { work(archive) }.value
            busy = false
            guard model.project == project else { return }
            model.refreshImages()
            message = notice
        }
    }

    func importFiles(_ files: [URL], failures: Int = 0, group: String?, model: WebsiteCanvasModel) {
        perform(in: model) { archive in
            var errors: [String] = []
            for file in files {
                do { try archive.importFile(file, group: group) }
                catch { errors.append(error.localizedDescription) }
            }
            let failed = failures + errors.count
            if failed == 0 { return "已处理 \(files.count) 张图片。" }
            return "有 \(failed) 项未能添加。\(errors.first ?? "无法读取拖入的文件。")"
        }
    }
}
