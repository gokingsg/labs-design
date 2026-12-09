import Foundation
import XCTest
@testable import LabsProjectStore

final class LegacyMigrationTests: XCTestCase {
    private let fm = FileManager.default
    private let project = "old-project"
    private let draft = Data(#"{"schemaVersion":1,"nodes":[],"edges":[],"extra":"保留原始字节"}"#.utf8)
    private let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgaDACAAE2ALPx0+9nAAAAAElFTkSuQmCC")!
    private let otherPNG = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNoaDACAAK2ATNNKEtwAAAAAElFTkSuQmCC")!

    private func fixture() throws -> (URL, LegacyMigrationSource, ProjectFolder) {
        let macos = (0..<3).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        let root = macos.appendingPathComponent(".build/a7-tmp/store-\(UUID().uuidString)")
        let legacy = root.appendingPathComponent("旧版原生"), web = root.appendingPathComponent("旧版网页")
        try fm.createDirectory(at: legacy, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        try writeJSON([["id": project, "name": "旧版项目"]], "projects.json", under: legacy)
        let folder = try ProjectFolder.create(at: root.appendingPathComponent("新项目"), name: "旧版项目", id: project)
        return (root, LegacyMigrationSource(dataRoot: legacy, webRoots: [web]), folder)
    }

    func testCopyWorkflowAndKeepBothVersionsWithoutOverwriting() throws {
        let (_, source, folder) = try fixture()
        try write(draft, "canvas/\(project).json", under: source.dataRoot)
        XCTAssertTrue(try LegacyMigration.inventory(projectID: project, from: source).workflowCopied)
        XCTAssertNil(try LegacyMigration.lastMigration(in: folder))
        XCTAssertTrue(try LegacyMigration.migrate(projectID: project, from: source, into: folder).workflowCopied)
        XCTAssertEqual(try folder.readWorkflow("主视觉"), draft)
        let edited = Data(#"{"nodes":[],"edited":true}"#.utf8)
        try folder.writeWorkflow("主视觉", data: edited)
        let conflict = try LegacyMigration.migrate(projectID: project, from: source, into: folder)
        XCTAssertTrue(conflict.workflowCopied)
        XCTAssertTrue(conflict.skipped.contains { $0.contains("未覆盖") && $0.contains("主视觉（迁入）") })
        XCTAssertEqual(try folder.readWorkflow("主视觉"), edited)
        XCTAssertEqual(try folder.readWorkflow("主视觉（迁入）"), draft)
        XCTAssertFalse(try LegacyMigration.migrate(projectID: project, from: source, into: folder).workflowCopied)
        try folder.writeWorkflow("主视觉（迁入）", data: edited)
        XCTAssertFalse(try LegacyMigration.migrate(projectID: project, from: source, into: folder).workflowCopied)
        XCTAssertEqual(try folder.readWorkflow("主视觉（迁入）"), edited)
        XCTAssertEqual(try folder.workflows().count, 2)
    }

    func testMixedMigrationPreservesSourcesAndIsIdempotent() throws {
        let (_, source, folder) = try fixture()
        let old = source.dataRoot, web = try XCTUnwrap(source.webRoots.first)
        try write(draft, "canvas/\(project).json", under: old)
        var newest = job("run-new", project: project, status: "running", date: "2026-12-09T12:22:00.900Z", history: ["h1", "h1"], mock: true)
        newest["candidates"] = [["url": "/api/history/h1/x.png", "title": "入选主视觉"]]
        newest["futureField"] = ["keep": true]
        try writeJSON([job("run-old", project: project, history: ["h2"]), job("run-other", project: "other", history: ["hidden"])], "canvas/jobs.json", under: old)
        try writeJSON([newest], "jobs.json", under: old)
        try write(png, "history/h1/x.png", under: old)
        try write(otherPNG, "history/h2/y.png", under: old)
        try write(otherPNG, "history/hidden/z.png", under: old)
        try writeJSON(["elapsed": 42, "mock": true] as [String: Any], "history/h1/meta.json", under: old)
        try writeJSON(["projects": [["id": project], ["id": "other"]], "assets": [asset("accepted"), asset("not-adopted", adopted: false),
                                                                               asset("other", projectID: "other")]], "workspace.json", under: web)
        try write(png, "assets/accepted.png", under: web)
        try write(otherPNG, "assets/not-adopted.png", under: web)
        try write(otherPNG, "assets/other.png", under: web)
        let before = try [source.dataRoot, web].map(snapshot)
        let inventory = try LegacyMigration.inventory(projectID: project, from: source)
        let first = try LegacyMigration.migrate(projectID: project, from: source, into: folder)
        XCTAssertEqual(first, inventory)
        XCTAssertTrue(first.workflowCopied)
        XCTAssertEqual(first.runsImported, 2)
        XCTAssertEqual(first.outputFiles, 2)
        XCTAssertEqual(first.assetsImported, 1)
        XCTAssertTrue(first.skipped.isEmpty)
        let records = try folder.readRuns()
        XCTAssertEqual(records.compactMap { $0["id"]?.stringValue }, ["run-new", "run-old"])
        let mockRun = try XCTUnwrap(records.first)
        XCTAssertEqual(mockRun["status"]?.stringValue, "interrupted")
        XCTAssertEqual(mockRun["error"]?.stringValue, "应用退出时运行未完成")
        XCTAssertEqual(mockRun["futureField"]?["keep"]?.boolValue, true)
        let output = try XCTUnwrap(mockRun["outputFolder"]?.stringValue)
        XCTAssertTrue(output.hasPrefix("产出/"))
        XCTAssertTrue(output.hasSuffix("（模拟）"))
        XCTAssertEqual(try Data(contentsOf: folder.root.appendingPathComponent("\(output)/入选主视觉.png")), png)
        let meta = try Data(contentsOf: folder.root.appendingPathComponent(".labs/history/run-new/meta.json"))
        let decoded = try XCTUnwrap(JSONSerialization.jsonObject(with: meta) as? [String: Any])
        XCTAssertEqual(decoded["outputFolder"] as? String, output)
        XCTAssertEqual(decoded["id"] as? String, "run-new")
        let historyMeta = try Data(contentsOf: folder.root.appendingPathComponent(".labs/history/h1/meta.json"))
        XCTAssertEqual((try JSONSerialization.jsonObject(with: historyMeta) as? [String: Any])?["elapsed"] as? Int, 42)
        let assets = try folder.assets.records()
        XCTAssertEqual(assets.map(\.origin), [.legacyImport(source: web.path, legacyID: "accepted")])
        XCTAssertEqual(assets.map(\.mock), [true])
        let outputs = try snapshot(folder.root.appendingPathComponent("产出"))
        let receipt = folder.root.appendingPathComponent(".labs/migration.json")
        let previous = try Data(contentsOf: receipt)
        let again = try LegacyMigration.migrate(projectID: project, from: source, into: folder)
        XCTAssertEqual(again, LegacyMigrationReport())
        XCTAssertEqual(try folder.readRuns(), records)
        XCTAssertEqual(try folder.assets.records(), assets)
        XCTAssertEqual(try snapshot(folder.root.appendingPathComponent("产出")), outputs)
        XCTAssertNotEqual(try Data(contentsOf: receipt), previous)
        XCTAssertNotNil(try LegacyMigration.lastMigration(in: folder))
        XCTAssertEqual(try [source.dataRoot, web].map(snapshot), before)
    }

    func testBadSourcesAreSkippedAndFirstValidWorkspaceWins() throws {
        let (root, fixture, folder) = try fixture()
        let good = try XCTUnwrap(fixture.webRoots.first)
        let bad = root.appendingPathComponent("无效工作区"), later = root.appendingPathComponent("不应合并的工作区")
        let source = LegacyMigrationSource(dataRoot: fixture.dataRoot, webRoots: [bad, good, later])
        let old = source.dataRoot
        try write(Data("坏 JSON".utf8), "jobs.json", under: old)
        try writeJSON([job("run", project: project, history: ["../escape", "h1", "linkdir"])], "canvas/jobs.json", under: old)
        try write(png, "history/h1/valid.png", under: old)
        try write(Data("坏 meta".utf8), "history/h1/meta.json", under: old)
        let oversized = old.appendingPathComponent("history/h1/huge.png")
        try Data().write(to: oversized)
        let handle = try FileHandle(forWritingTo: oversized)
        try handle.truncate(atOffset: 50_000_001)
        try handle.close()
        let external = root.appendingPathComponent("外部文件.json")
        try draft.write(to: external)
        try fm.createSymbolicLink(at: old.appendingPathComponent("canvas/\(project).json"), withDestinationURL: external)
        try fm.createSymbolicLink(at: old.appendingPathComponent("history/h1/linked.png"), withDestinationURL: external)
        try fm.createSymbolicLink(at: old.appendingPathComponent("history/linkdir"), withDestinationURL: old.appendingPathComponent("history/h1"))
        try write(Data("坏工作区".utf8), "workspace.json", under: bad)
        try writeJSON(["projects": [["id": project]], "assets": [asset("../escape"), asset("missing"), asset("one"), asset("duplicate")]], "workspace.json", under: good)
        try write(png, "assets/one.png", under: good)
        try write(png, "assets/duplicate.png", under: good)
        try writeJSON(["projects": [["id": project]], "assets": [asset("elsewhere")]], "workspace.json", under: later)
        try write(otherPNG, "assets/elsewhere.png", under: later)
        let report = try LegacyMigration.migrate(projectID: project, from: source, into: folder)
        XCTAssertFalse(report.workflowCopied)
        XCTAssertEqual(report.runsImported, 1)
        XCTAssertEqual(report.outputFiles, 1)
        XCTAssertEqual(report.assetsImported, 1)
        for clue in ["jobs.json", "../escape", "linkdir", "linked.png", "meta.json", "超过 50 MB", "workspace.json", "missing"] {
            XCTAssertTrue(report.skipped.contains { $0.contains(clue) }, "缺少 \(clue)：\(report.skipped)")
        }
        XCTAssertEqual(try Data(contentsOf: external), draft)
        XCTAssertEqual(try folder.assets.records().map(\.origin), [.legacyImport(source: good.path, legacyID: "one")])
        XCTAssertThrowsError(try LegacyMigration.migrate(projectID: "other", from: source, into: folder))
    }

    func testConcurrentMigrationsOfTheSameFolderCopyOnlyOnce() async throws {
        let (_, source, folder) = try fixture()
        let id = project
        try writeJSON([job("run", project: id, history: ["h1"])], "jobs.json", under: source.dataRoot)
        try write(png, "history/h1/x.png", under: source.dataRoot)
        let otherHandle = try ProjectFolder.open(folder.root)
        async let first = Task.detached { try LegacyMigration.migrate(projectID: id, from: source, into: folder) }.value
        async let second = Task.detached { try LegacyMigration.migrate(projectID: id, from: source, into: otherHandle) }.value
        let reports = try await [first, second]
        XCTAssertEqual(reports.map(\.runsImported).sorted(), [0, 1])
        XCTAssertEqual(reports.map(\.outputFiles).sorted(), [0, 1])
        XCTAssertEqual(try folder.readRuns().count, 1)
    }

    func testDoesNotArchiveRunsOutsideTheRetentionWindow() throws {
        let (_, source, folder) = try fixture()
        let existing = (0..<500).map { index in
            ["id": "current-\(index)", "createdAt": "2026-12-10T00:00:00Z"]
        }
        try writeJSON(existing, ".labs/runs.json", under: folder.root)
        try writeJSON([job("run-too-old", project: project, history: ["h1"])], "jobs.json", under: source.dataRoot)
        try write(png, "history/h1/x.png", under: source.dataRoot)
        let report = try LegacyMigration.migrate(projectID: project, from: source, into: folder)
        XCTAssertEqual(report.runsImported, 0)
        XCTAssertEqual(report.outputFiles, 0)
        XCTAssertTrue(report.skipped.contains { $0.contains("500 条") })
        XCTAssertEqual(try folder.readRuns().count, 500)
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: folder.root.appendingPathComponent("产出").path).isEmpty)
    }

    func testRejectsDestinationInsideOldDataAndUnsafeReceiptPath() throws {
        let (_, source, folder) = try fixture()
        let target = source.dataRoot.appendingPathComponent("误选目标")
        XCTAssertThrowsError(try LegacyMigration.validateDestination(target, from: source))
        XCTAssertFalse(fm.fileExists(atPath: target.path))
        let legacyDraft = source.dataRoot.appendingPathComponent("canvas/\(project).json")
        try write(draft, "canvas/\(project).json", under: source.dataRoot)
        try fm.createSymbolicLink(at: folder.root.appendingPathComponent(".labs/migration.json"), withDestinationURL: legacyDraft)
        XCTAssertThrowsError(try LegacyMigration.migrate(projectID: project, from: source, into: folder))
        XCTAssertEqual(try folder.workflows().count, 0)
        XCTAssertEqual(try Data(contentsOf: legacyDraft), draft)
    }

    private func job(_ id: String, project: String, status: String = "done", date: String = "2026-12-09T12:22:00Z",
                     history: [String], mock: Bool = false) -> [String: Any] {
        ["id": id, "name": id, "projectId": project, "status": status, "createdAt": date,
         "historyIds": history, "candidates": [], "mock": mock]
    }

    private func asset(_ id: String, projectID: String? = nil, adopted: Bool = true) -> [String: Any] {
        ["id": id, "name": id, "mime": "image/png", "adopted": adopted, "projectId": projectID ?? project, "mock": true]
    }

    private func writeJSON(_ object: Any, _ name: String, under root: URL) throws {
        try write(JSONSerialization.data(withJSONObject: object), name, under: root)
    }

    private func write(_ data: Data, _ name: String, under root: URL) throws {
        let file = root.appendingPathComponent(name)
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file)
    }

    private func snapshot(_ root: URL) throws -> [String: Data] {
        let paths = try fm.subpathsOfDirectory(atPath: root.path)
        var files: [String: Data] = [:]
        for path in paths {
            let url = root.appendingPathComponent(path)
            if try fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeRegular {
                files[path] = try Data(contentsOf: url)
            }
        }
        return files
    }
}
