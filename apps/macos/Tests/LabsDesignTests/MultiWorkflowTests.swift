import AppKit
import LabsAlpha
import LabsGraphCore
import LabsGraphRunner
import XCTest
@testable import LabsDesign

/// 一个项目可有多份工作流（用户决定 2026-12-09）：工具栏新建、切换、改名；任务记录与结果按工作流区分；
/// 项目详情统计本项目全部工作流。
@MainActor
final class MultiWorkflowTests: XCTestCase {
    private var root: URL!
    private var canvas: URL { root.appendingPathComponent("canvas", isDirectory: true) }
    private static var repository: URL {
        (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    }

    override func setUp() async throws {
        root = CanvasDataDirectory.testScratch.appendingPathComponent("multi-wf-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDown() async throws { try FileManager.default.removeItem(at: root) }

    private func model(jobs: CanvasJobs) throws -> CanvasPageModel {
        let transport = try MockAlphaTransport(directory: Self.repository.appendingPathComponent("tests/fixtures/alpha/image"))
        let credentials = InMemoryCredentialStore([InMemoryCredentialStore.key(role: "generate", project: "4076"): ("wf-gen-1", .token("test"))])
        return CanvasPageModel(environment: .init(projectId: { "4076" }, historyDirectory: root.appendingPathComponent("history"),
                                                  liveTransport: { transport }, credentials: { credentials },
                                                  executors: StandardExecutors.all), dataDirectory: root, jobs: jobs)
    }
    private func brief(_ id: String) -> GraphNode { CanvasIntegrationDraftTests.brief(id, value: "需求 \(id)") }

    func testNewSwitchAndRenameKeepSeparateDrafts() throws {
        let page = try model(jobs: CanvasJobs(root: root))
        page.switchProject("P")
        XCTAssertEqual(page.workflowName, "主视觉")
        XCTAssertTrue(page.apply(.addNodes([brief("main")])))
        page.newWorkflow()
        XCTAssertEqual(page.workflowName, "未命名工作流")
        XCTAssertTrue(page.document.nodes.isEmpty, "新建为空白画布")
        XCTAssertTrue(FileManager.default.fileExists(atPath: canvas.appendingPathComponent("P@未命名工作流.json").path), "新建即落盘")
        XCTAssertTrue(page.apply(.addNodes([brief("second")])))
        page.newWorkflow()
        XCTAssertEqual(page.workflowName, "未命名工作流 2")
        XCTAssertEqual(Set(page.workflowNames), ["主视觉", "未命名工作流", "未命名工作流 2"])

        page.switchWorkflow("主视觉")
        XCTAssertEqual(page.document.nodes.map(\.id), ["main"])
        page.switchWorkflow("未命名工作流")
        XCTAssertEqual(page.document.nodes.map(\.id), ["second"])
        XCTAssertTrue(page.canUndo, "切换不丢撤销历史")

        page.renameWorkflow(to: "海报延展")
        XCTAssertEqual(page.workflowName, "海报延展")
        XCTAssertEqual(page.document.nodes.map(\.id), ["second"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: canvas.appendingPathComponent("P@海报延展.json").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: canvas.appendingPathComponent("P@未命名工作流.json").path))
        XCTAssertFalse(page.workflowNames.contains("未命名工作流"))
        page.renameWorkflow(to: "主视觉")
        XCTAssertEqual(page.workflowName, "海报延展", "不能改成已有的名字")
        XCTAssertNotNil(page.notice)

        // 换项目再回来，回到上次打开的工作流；重开应用后草稿仍分开。
        page.switchProject("Q")
        page.switchProject("P")
        XCTAssertEqual(page.workflowName, "海报延展")
        page.flushDrafts()
        let reopened = try model(jobs: CanvasJobs(root: root))
        reopened.navigate(.workflow(project: "P", name: "海报延展"))
        XCTAssertEqual(reopened.document.nodes.map(\.id), ["second"])
        reopened.navigate(.workflow(project: "P", name: "主视觉"))
        XCTAssertEqual(reopened.document.nodes.map(\.id), ["main"])
    }

    func testRecordsAndResultsAreScopedToWorkflow() async throws {
        let jobs = CanvasJobs(root: root)
        let page = try model(jobs: jobs)
        page.switchProject("P")
        let m1 = GraphNode(id: "m1", position: CGPoint(x: 355, y: 84), style: NodeStyle(width: 280), data: NodeData(defId: "M1"))
        let edge = GraphEdge(id: "e", source: "brief", sourceHandle: "text", target: "m1", targetHandle: "brief")
        XCTAssertTrue(page.apply(.batch([.addNodes([brief("brief"), m1]), .connect(edge)])))
        page.runNode("m1")
        for _ in 0..<500 where page.runs.isRunning { try await Task.sleep(for: .milliseconds(10)) }
        let record = try XCTUnwrap(jobs.records.first)
        XCTAssertEqual(record.workflow, "主视觉")
        XCTAssertFalse(jobs.latestOutputs(project: "P", workflow: "主视觉", matching: page.document).isEmpty)

        // 同样节点 ID 的另一份工作流不会带回别的工作流的结果。
        page.newWorkflow()
        XCTAssertTrue(page.apply(.batch([.addNodes([brief("brief"), m1]), .connect(edge)])))
        XCTAssertTrue(jobs.latestOutputs(project: "P", workflow: page.workflowName, matching: page.document).isEmpty)
        page.runNode("m1")
        for _ in 0..<500 where page.runs.isRunning { try await Task.sleep(for: .milliseconds(10)) }
        let groups = AppsTaskRecords.groups(jobs.records)
        XCTAssertEqual(groups.map(\.id), ["canvas:P:未命名工作流", "canvas:P:主视觉"])

        // 打开记录回到它所在的工作流。
        page.navigate(.record(record.id))
        XCTAssertEqual(page.workflowName, "主视觉")

        // 早期记录没有 workflow 字段，读作主工作流；新记录写出 workflow。
        let data = try Data(contentsOf: canvas.appendingPathComponent("jobs.json"))
        var raw = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        XCTAssertEqual(raw.first?["workflow"] as? String, "未命名工作流")
        raw[0].removeValue(forKey: "workflow")
        try JSONSerialization.data(withJSONObject: raw).write(to: canvas.appendingPathComponent("jobs.json"))
        let legacy = CanvasJobs(root: root)
        XCTAssertNil(legacy.records.first?.workflow)
        XCTAssertEqual(legacy.records.first?.workflowName, "主视觉")
    }

    func testProjectStatsCountAllWorkflowsAndRuns() throws {
        let jobs = CanvasJobs(root: root)
        let page = try model(jobs: jobs)
        page.switchProject("P")
        XCTAssertTrue(page.apply(.addNodes([brief("a"), brief("b")])))
        page.newWorkflow()
        XCTAssertTrue(page.apply(.addNodes([brief("c")])))
        page.flushDrafts()
        var stats = ProjectCanvasStats.load(project: "P", folder: nil, dataRoot: root)
        XCTAssertEqual(stats.workflows, 2)
        XCTAssertEqual(stats.nodes, 3)
        XCTAssertEqual(stats.edges, 0)
        stats.addRuns(project: "P", jobs: jobs)
        XCTAssertEqual(stats.runs, 0)
        XCTAssertNil(stats.lastRun)
    }

    /// 绑定了项目文件夹的项目：工作流写进「工作流/」，统计卡片读文件夹里的全部工作流。
    func testFolderProjectStoresEachWorkflowInWorkflowsFolder() throws {
        let library = ProjectLibrary(locations: .scratch(root))
        let folder = try library.create(name: "多工作流", at: root.appendingPathComponent("folder"), id: "folder")
        var env = CanvasRunEnvironment.inert()
        env.historyDirectory = root.appendingPathComponent("history")
        let page = CanvasPageModel(environment: env, dataDirectory: root, jobs: CanvasJobs(root: root))
        defer { page.sessions.releaseLocks() }
        page.attach(library: library)
        page.switchProject("folder")
        XCTAssertTrue(page.apply(.addNodes([brief("a")])))
        page.newWorkflow()
        XCTAssertTrue(page.apply(.addNodes([brief("b"), brief("c")])))
        page.renameWorkflow(to: "延展")
        page.flushDrafts()
        XCTAssertEqual(Set(try folder.workflows().map(\.name)), ["主视觉", "延展"])
        XCTAssertEqual(Set(page.workflowNames), ["主视觉", "延展"])
        let stats = ProjectCanvasStats.load(project: "folder", folder: folder, dataRoot: root)
        XCTAssertEqual(stats.workflows, 2)
        XCTAssertEqual(stats.nodes, 3)
    }
}
