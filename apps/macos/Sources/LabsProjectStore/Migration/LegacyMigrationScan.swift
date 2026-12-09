import Foundation

extension LegacyMigration {
    struct Scan {
        let projectID: String
        let source: LegacyMigrationSource
        private var report = LegacyMigrationReport()

        init(projectID: String, source: LegacyMigrationSource) {
            self.projectID = projectID
            self.source = source
        }

        mutating func run(into folder: ProjectFolder?) throws -> LegacyMigrationReport {
            let dataRoot = source.dataRoot
            if let root = attempt("旧版数据目录", { try StorePath(dataRoot) }) {
                if !projectID.isEmpty, ![".", "..", "jobs", "unassigned"].contains(projectID.lowercased()),
                   !projectID.contains("/"), !projectID.contains("\\"), !projectID.contains(":"),
                   projectID.rangeOfCharacter(from: .controlCharacters) == nil {
                    scanWorkflow(root, into: folder)
                } else {
                    report.skipped.append("画布：项目 ID 不能用作旧版草稿文件名。")
                }
                try scanRuns(root, into: folder)
            }
            scanAssets(into: folder)
            return report
        }

        private mutating func scanWorkflow(_ root: StorePath, into folder: ProjectFolder?) {
            let path = "canvas/\(projectID).json"
            guard let data = attempt(path, {
                guard let data = try read(root.url(path)) else { return nil as Data? }
                guard let object = try json(data) as? [String: Any], object["nodes"] is [Any],
                      object["edges"] == nil || object["edges"] is [Any] else { throw invalidJSON }
                return data
            }) ?? nil else { return }
            guard let folder else { report.workflowCopied = true; return }
            if let result = attempt(path, { try Self.copyWorkflow(data, into: folder) }) {
                report.workflowCopied = result.copied
                if let note = result.note { report.skipped.append(note) }
            }
        }

        private static func copyWorkflow(_ data: Data, into folder: ProjectFolder) throws -> (copied: Bool, note: String?) {
            let paths = try StorePath(folder.root)
            return try folder.access(writing: true) {
                let primary = try paths.url("\(ProjectLayout.workflows)/\(defaultWorkflow).json")
                if let existing = try read(primary) {
                    if existing == data { return (false, nil) }
                    let alternative = try paths.url("\(ProjectLayout.workflows)/\(defaultWorkflow)（迁入）.json")
                    let note = "主视觉.json 与旧版画布不同，未覆盖。"
                    if let previous = try read(alternative) {
                        return (false, note + (previous == data ? "已保存在主视觉（迁入）.json。" : "主视觉（迁入）.json 也已有不同内容，已保留两份工作流。"))
                    }
                    try StoreIO.write(data, to: alternative)
                    return (true, note + "旧版画布已保存为主视觉（迁入）.json。")
                }
                _ = try paths.directory(ProjectLayout.workflows)
                try StoreIO.write(data, to: primary)
                return (true, nil)
            }
        }

        private mutating func scanRuns(_ root: StorePath, into folder: ProjectFolder?) throws {
            // PC08 原生版使用 canvas/jobs.json；也兼容放在旧数据目录根的记录。
            var jobs: [Any] = []
            for path in ["canvas/jobs.json", "jobs.json"] {
                if let rows = attempt(path, {
                    guard let data = try read(root.url(path)) else { return [] as [Any] }
                    guard let rows = try json(data) as? [Any] else { throw invalidJSON }
                    return rows
                }) { jobs.append(contentsOf: rows) }
            }
            guard !jobs.isEmpty else { return }
            let records = folder.map(RunDestination.init)
            let existing = try records?.existing() ?? []
            let existingIDs = Set(existing.compactMap { RunDestination.id($0) })
            var seen = Set<String>(), incoming: [Run] = []
            for (index, item) in jobs.enumerated() {
                guard let object = item as? [String: Any], let owner = object["projectId"] as? String else {
                    report.skipped.append("运行记录第 \(index + 1) 项：项目 ID 缺失或格式不正确。")
                    continue
                }
                guard owner == projectID else { continue }
                guard let run = Run(object) else {
                    report.skipped.append("运行记录第 \(index + 1) 项：运行 ID 越界，或名称、状态、开始时间无效。")
                    continue
                }
                guard !existingIDs.contains(run.id), seen.insert(run.id).inserted else { continue }
                incoming.append(run)
            }
            // 保持 A2 的 500 条上限；淘汰的旧条目不先复制产出，避免重复迁入遗留产出。
            let retained = Set(RunDestination.sorted(existing + incoming.map(\.object)).prefix(500).compactMap(RunDestination.id))
            for run in incoming.sorted(by: { $0.started == $1.started ? $0.id < $1.id : $0.started > $1.started }) {
                guard retained.contains(run.id) else {
                    report.skipped.append("运行「\(run.name)」：不在最新的 500 条记录内。")
                    continue
                }
                var output: URL?
                var copied = 0
                var metas: [String: [String: Any]] = [:]
                do {
                    for historyID in run.historyIDs {
                        try scanHistory(historyID, run: run, root: root, into: folder, output: &output, copied: &copied, metas: &metas)
                    }
                    if let records, try !records.commit(run, output: output, metas: metas) {
                        records.discard(output)
                        report.skipped.append("运行「\(run.name)」：已有同 ID 记录，或记录已超出 500 条上限。")
                        continue
                    }
                    report.runsImported += 1
                    report.outputFiles += copied
                } catch {
                    records?.discard(output)
                    report.skipped.append("运行「\(run.name)」：\(error.localizedDescription)")
                }
            }
        }

        private mutating func scanHistory(_ historyID: String, run: Run, root: StorePath, into folder: ProjectFolder?,
                                          output: inout URL?, copied: inout Int, metas: inout [String: [String: Any]]) throws {
            let path = "history/\(historyID)"
            guard let files = attempt(path, {
                guard StoreIO.validToken(historyID) else { throw StorePath.outside(historyID) }
                let dir = try root.url(path)
                guard try StoreIO.type(dir) == .typeDirectory else { throw StoreIO.notFound(dir.path) }
                return try StoreIO.children(dir).sorted { $0.lastPathComponent < $1.lastPathComponent }
            }) else { return }
            for file in files {
                let filename = file.lastPathComponent
                let relative = "\(path)/\(filename)"
                if filename == "meta.json" {
                    if let meta = attempt(relative, {
                        guard let data = try read(root.url(relative)), let object = try json(data) as? [String: Any] else { throw invalidJSON }
                        return object
                    }) { metas[historyID] = meta }
                    continue
                }
                guard let safeFile = attempt(relative, { try root.url(relative) }),
                      let media = try? SafeName.mediaType(forExtension: file.pathExtension), media.kind == .image else { continue }
                guard let data = attempt(relative, {
                    guard let data = try read(safeFile), !data.isEmpty else { throw StoreIO.ioError(safeFile, "图片为空或缺失") }
                    return data
                }) else { continue }
                if let folder {
                    if output == nil { output = try folder.makeOutputFolder(startedAt: run.started, title: run.name, mock: run.mock) }
                    if let output {
                        let title = run.titles["/api/\(relative)"] ?? file.deletingPathExtension().lastPathComponent
                        _ = try folder.writeOutput(data, suggestedName: title, mime: media.mime, in: output)
                    }
                }
                copied += 1
            }
        }

        private mutating func scanAssets(into folder: ProjectFolder?) {
            for root in source.webRoots {
                guard let workspace = attempt("\(root.path)/workspace.json", { () -> (StorePath, [String: Any], [[String: Any]])? in
                    let paths = try StorePath(root)
                    guard let data = try read(paths.url("workspace.json")) else { return nil }
                    guard let workspace = try json(data) as? [String: Any], let projects = workspace["projects"] as? [Any],
                          workspace["assets"] == nil || workspace["assets"] is [Any] else { throw invalidJSON }
                    let valid = projects.compactMap { $0 as? [String: Any] }.filter { $0["id"] is String }
                    return valid.isEmpty ? nil : (paths, workspace, valid)
                }) ?? nil else { continue }
                let (paths, manifest, projects) = workspace
                // 首个有效工作区即数据源，不从其它根拼接同 ID 素材。
                guard let project = projects.first(where: { $0["id"] as? String == projectID }) else { return }
                let entries = manifest["assets"] as? [Any] ?? []
                var seen = Set<String>()
                for item in entries {
                    guard let object = item as? [String: Any], object["projectId"] as? String == projectID,
                          Self.flag(object["adopted"]) else { continue }
                    let id = object["id"] as? String ?? ""
                    guard StoreIO.validToken(id) else {
                        report.skipped.append("素材「\(id)」：旧版素材 ID 缺失或路径越界。")
                        continue
                    }
                    guard seen.insert(id).inserted else { continue }
                    if attempt("素材「\(id)」", {
                        let media = try SafeName.mediaType(forMIME: object["mime"] as? String ?? "")
                        let file = try paths.url("assets/\(id).\(media.fileExtension)")
                        guard let data = try read(file), !data.isEmpty else { throw StoreIO.ioError(file, "素材为空或缺失") }
                        guard let folder else { return true }
                        let draft = AssetDraft(payload: .data(data), mime: media.mime, suggestedName: object["name"] as? String ?? id,
                                               origin: .legacyImport(source: root.path, legacyID: id),
                                               mock: Self.flag(object["mock"]) || Self.flag(project["mock"]))
                        return try !folder.assets.add(draft).alreadyExisted
                    }) == true { report.assetsImported += 1 }
                }
                return
            }
        }

        private mutating func attempt<T>(_ label: String, _ operation: () throws -> T) -> T? {
            do { return try operation() }
            catch {
                report.skipped.append("\(label)：\(error.localizedDescription)")
                return nil
            }
        }

        static func flag(_ raw: Any?) -> Bool {
            guard let number = raw as? NSNumber, String(cString: number.objCType) == "c" else { return false }
            return number.boolValue
        }
    }
}
