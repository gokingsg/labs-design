import Foundation
import LabsGraphCore
import LabsProjectStore

/// A2（docs/20 §3）：已绑定文件夹的项目，画布写进「工作流/<名称>.json」，每次运行的结果图写进「产出/」，
/// 运行记录追加到 `.labs/runs.json`。未绑定的项目仍用数据目录下的 canvas/<项目ID>.json。
enum CanvasProjectFolderBridge {
    static let defaultWorkflow = "主视觉"

    /// 项目文件夹里有这张画布时读它；没有返回 nil（调用方回退到旧位置，首次保存时自然写进文件夹）。
    static func load(_ workflow: String, from folder: ProjectFolder) throws -> CanvasDraftFiles.Loaded? {
        guard let entry = try folder.workflows().first(where: { $0.name == workflow }) else { return nil }
        let document = try CanvasDraftSnapshot.read(folder.readWorkflow(workflow))
        return CanvasDraftFiles.Loaded(document: document, savedAt: entry.modifiedAt)
    }

    static func save(_ document: GraphDocument, as workflow: String, to folder: ProjectFolder) throws {
        try folder.writeWorkflow(workflow, data: CanvasDraftSnapshot.write(document))
    }

    /// 运行结束后归档到项目文件夹。图片从运行存档复制（存档不变）；失败只影响归档，不影响运行结果。
    /// - Returns: 产出子文件夹（没有图片时为 nil）。
    @discardableResult
    nonisolated static func archive(run record: Data, runID: String, name: String, createdAt: Date, mock: Bool,
                                    images: [(file: URL, title: String)], to folder: ProjectFolder) throws -> URL? {
        var output: URL?
        if !images.isEmpty {
            let target = try folder.makeOutputFolder(startedAt: createdAt, title: name, mock: mock)
            for image in images {
                let ext = image.file.pathExtension.lowercased()
                guard let media = try? SafeName.mediaType(forExtension: ext), media.kind == .image,
                      let data = try? Data(contentsOf: image.file) else { continue }
                _ = try folder.writeOutput(data, suggestedName: image.title, mime: media.mime, in: target)
            }
            output = target
        }
        let value = try JSONValue.parse(record)
        var stamped = value.objectValue ?? [:]
        if let output { stamped["outputFolder"] = .string(ProjectLayout.outputs + "/" + output.lastPathComponent) }
        var meta: [String: JSONValue] = ["id": .string(runID), "name": .string(name), "mock": .bool(mock),
                                         "createdAt": .string(createdAt.formatted(Date.ISO8601FormatStyle()))]
        if let folderName = stamped["outputFolder"] { meta["outputFolder"] = folderName }
        meta["historyIds"] = value["historyIds"] ?? .array([])
        try folder.writeHistoryMeta(runID: runID, .object(meta))
        // 运行记录最后写：读到它时，产出与存档信息都已就绪。
        var runs = try folder.readRuns()
        runs.removeAll { $0["id"]?.stringValue == runID }
        runs.insert(.object(stamped), at: 0)
        try folder.writeRuns(runs)
        return output
    }
}
