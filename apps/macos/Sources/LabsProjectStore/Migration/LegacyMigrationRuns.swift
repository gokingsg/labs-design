import Foundation

extension LegacyMigration {
    struct Run {
        let id: String
        let name: String
        let started: Date
        let object: [String: Any]
        let historyIDs: [String]
        let titles: [String: String]
        let mock: Bool

        init?(_ raw: [String: Any]) {
            guard let id = RunDestination.id(raw), StoreIO.validToken(id),
                  let name = raw["name"] as? String, let date = LegacyMigration.date(raw["createdAt"]),
                  let status = raw["status"] as? String, ["running", "interrupted", "done", "review", "error"].contains(status) else { return nil }
            self.id = id
            self.name = name
            started = date
            mock = Scan.flag(raw["mock"]) || raw["mode"] as? String == "simulate"
            var seen = Set<String>()
            let history = (raw["historyIds"] as? [Any] ?? (raw["historyIds"] == nil ? [] : [NSNull()]))
                .map { $0 as? String ?? "" }.filter { seen.insert($0).inserted }
            historyIDs = history
            var fields = raw
            fields["mock"] = mock
            fields["historyIds"] = history.filter(StoreIO.validToken)
            fields.removeValue(forKey: "outputFolder") // 只能使用本次分配的项目相对路径。
            if status == "running" {
                fields["status"] = "interrupted"
                fields["error"] = "应用退出时运行未完成"
            }
            object = fields
            var names: [String: String] = [:]
            for case let candidate as [String: Any] in raw["candidates"] as? [Any] ?? [] {
                if let url = candidate["url"] as? String, let title = candidate["title"] as? String {
                    names[url] = title
                }
            }
            titles = names
        }
    }

    struct RunDestination {
        let folder: ProjectFolder

        init(_ folder: ProjectFolder) { self.folder = folder }

        static func id(_ item: Any) -> String? { (item as? [String: Any])?["id"] as? String }

        static func sorted(_ rows: [Any]) -> [Any] {
            rows.map { row in (row, LegacyMigration.date((row as? [String: Any])?["createdAt"]) ?? .distantPast) }
                .sorted { $0.1 == $1.1 ? (id($0.0) ?? "") < (id($1.0) ?? "") : $0.1 > $1.1 }
                .map(\.0)
        }

        func existing() throws -> [Any] {
            let paths = try StorePath(folder.root)
            return try folder.access { try load(paths) }
        }

        private func load(_ paths: StorePath) throws -> [Any] {
            guard let data = try read(paths.url(ProjectLayout.runsFile)) else { return [] }
            guard let rows = (try? json(data)) as? [Any] else {
                throw ProjectStoreError(.unreadable, "项目运行记录无法读取，已保留原文件。")
            }
            return rows
        }

        func commit(_ run: Run, output: URL?, metas: [String: [String: Any]]) throws -> Bool {
            let paths = try StorePath(folder.root)
            var row = run.object
            var summary = metas[run.id] ?? [:]
            summary["id"] = run.id
            summary["name"] = run.name
            summary["createdAt"] = run.started.formatted(Date.ISO8601FormatStyle())
            summary["mock"] = run.mock
            summary["historyIds"] = row["historyIds"] ?? []
            if let output {
                let path = try paths.relative(output)
                row["outputFolder"] = path
                summary["outputFolder"] = path
            } else { summary.removeValue(forKey: "outputFolder") }
            // 保留旧历史 ID 的原始元信息，并和 A2 一样在运行 ID 下写归档摘要。
            for (id, meta) in metas.sorted(by: { $0.key < $1.key }) where id != run.id {
                let file = try paths.url("\(ProjectLayout.history)/\(id)/meta.json")
                if try StoreIO.type(file) == nil { try writeMeta(id, meta) }
            }
            try writeMeta(run.id, summary)
            return try folder.access(writing: true) {
                // 在协调锁内重新读，避免把扫描期间新写入的运行覆盖掉。
                let current = try load(paths)
                guard !current.contains(where: { Self.id($0) == run.id }) else { return false }
                var seen = Set<String>()
                let ordered = Self.sorted(current + [row]).filter { item in
                    Self.id(item).map { seen.insert($0).inserted } ?? true
                }
                let rows = Array(ordered.prefix(500))
                guard rows.contains(where: { Self.id($0) == run.id }) else { return false }
                let data = try JSONSerialization.data(withJSONObject: rows, options: [.prettyPrinted, .sortedKeys])
                guard data.count <= limit else { throw ProjectStoreError(.tooLarge, "迁入后的运行记录文件超过 50 MB。") }
                try StoreIO.write(data, to: paths.url(ProjectLayout.runsFile))
                return true
            }
        }

        private func writeMeta(_ id: String, _ object: [String: Any]) throws {
            let data = try JSONSerialization.data(withJSONObject: object)
            try folder.writeHistoryMeta(runID: id, .parse(data))
        }

        func discard(_ output: URL?) {
            guard let output, let paths = try? StorePath(folder.root) else { return }
            // 只清理本次分配的未提交目录，不碰源目录或既有运行。
            try? folder.access(writing: true) {
                let relative = try paths.relative(output)
                guard output.deletingLastPathComponent().path == paths.root.appendingPathComponent(ProjectLayout.outputs).path else {
                    throw StorePath.outside(relative)
                }
                try StoreIO.remove(paths.url(relative))
            }
        }
    }
}
