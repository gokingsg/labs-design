import Foundation
import LabsGraphCore
import LabsProjectStore

/// 项目详情「画布统计」卡片：本项目全部工作流的当前草稿与运行记录（用户决定 2026-12-09，
/// 替换只显示旧版工作区数字的「历史工作区统计」）。读文件在后台执行。
struct ProjectCanvasStats: Equatable, Sendable {
    var workflows = 0
    var nodes = 0
    var edges = 0
    var runs = 0
    var lastRun: Date?

    /// - Parameters:
    ///   - folder: 已绑定文件夹的项目；画布在「工作流/」里。
    ///   - dataRoot: 数据目录；未绑定项目（以及尚未写进文件夹的主工作流）的草稿在 canvas/ 里。
    static func load(project: String, folder: ProjectFolder?, dataRoot: URL?) -> ProjectCanvasStats {
        var stats = ProjectCanvasStats()
        var documents: [String: GraphDocument] = [:]
        if let folder, let entries = try? folder.workflows() {
            for entry in entries {
                if let data = try? folder.readWorkflow(entry.name), let document = try? CanvasDraftSnapshot.read(data) {
                    documents[entry.name] = document
                }
            }
        }
        if let dataRoot {
            let files = CanvasDraftFiles(root: dataRoot)
            for entry in files.workflows(for: project) where documents[entry.name] == nil {
                if let loaded = try? files.load(project, workflow: entry.name) { documents[entry.name] = loaded.document }
            }
        }
        stats.workflows = documents.count
        stats.nodes = documents.values.reduce(0) { $0 + $1.nodes.count }
        stats.edges = documents.values.reduce(0) { $0 + $1.edges.count }
        return stats
    }

    @MainActor
    mutating func addRuns(project: String, jobs: CanvasJobs) {
        let records = jobs.records.filter { $0.projectId == project && $0.app == nil }
        runs = records.count
        lastRun = records.map(\.createdAt).max()
    }
}
