import AppKit
import LabsAlpha
import LabsGraphCanvas
import LabsGraphCore
import LabsGraphRunner
import SwiftUI
import XCTest
@testable import LabsDesign

@MainActor
final class CanvasIntegrationJobsTests: XCTestCase {
    private var root: URL!
    private var history: URL { root.appendingPathComponent("history", isDirectory: true) }
    private var jobsFile: URL { root.appendingPathComponent("canvas/jobs.json") }
    private static var repository: URL {
        (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    }

    override func setUp() async throws {
        root = CanvasDataDirectory.testScratch.appendingPathComponent("jobs-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: root) }

    func testNodeAndSimulateAndLiveGraphRegisterThroughRunner() async throws {
        let jobs = CanvasJobs(root: root)
        let model = try buildModel(jobs: jobs)
        model.switchProject("A")
        let draft = try makeGraph(model)
        model.runNode("m1")
        let running = try XCTUnwrap(jobs.records.first)
        XCTAssertEqual(running.status, .running)
        XCTAssertEqual(running.projectId, "A")
        XCTAssertEqual(running.draft.document, draft)
        XCTAssertEqual(running.currentNode, "m1")
        let original = model.runs
        model.switchProject("B") // 原项目后台收尾；同名节点不会被跨项目回写。
        model.apply(.addNodes([draft.nodes[1]]))
        try await idle(original)
        let ended = try XCTUnwrap(jobs.record(running.id))
        XCTAssertEqual(ended.status, .review)
        XCTAssertEqual(ended.mode, .node)
        XCTAssertTrue(ended.mock, "回放单节点仍须标记模拟")
        XCTAssertEqual(ended.alphaProjectId, "4076")
        XCTAssertEqual(ended.nodes.map(\.id), ["m1"])
        XCTAssertEqual(ended.completed, ["m1"])
        XCTAssertNotNil(ended.finishedAt)
        XCTAssertNotNil(ended.durationMs)
        XCTAssertNil(ended.error)
        XCTAssertFalse(ended.historyIds.isEmpty)
        XCTAssertFalse(ended.candidates.isEmpty)
        XCTAssertTrue(ended.candidates.allSatisfy { $0.url.hasPrefix("/api/history/") })
        XCTAssertFalse(CanvasArchiveReference.missing(in: ended, history: history))
        XCTAssertNotNil(ended.outputs["m1"]?.result?["candidates"])
        XCTAssertNil(model.document.nodes[0].data.params["value"])
        model.switchProject("A")
        XCTAssertNotNil(model.document.nodes[1].data.params["value"])
        model.simulate()
        XCTAssertEqual(jobs.records.first?.status, .running)
        XCTAssertEqual(jobs.records.first?.mock, true)
        try await idle(model.runs)
        let simulation = try XCTUnwrap(jobs.records.first)
        XCTAssertEqual(simulation.mode, .simulate)
        XCTAssertEqual(simulation.status, .review)
        XCTAssertEqual(simulation.nodes.map(\.id), ["brief", "m1"])
        XCTAssertEqual(simulation.outputs["m1"]?.mock, true)
        XCTAssertTrue(simulation.historyIds.isEmpty)
        XCTAssertTrue(simulation.candidates.isEmpty)
        XCTAssertNotNil(model.runs.runGraph(model.document, mode: .live))
        try await idle(model.runs)
        XCTAssertEqual(jobs.records.first?.mode, .live)
        XCTAssertEqual(jobs.records.first?.status, .review)
        XCTAssertEqual(jobs.records.first?.mock, true)

        let stored = try XCTUnwrap(JSONValue.parse(Data(contentsOf: jobsFile)).arrayValue)
        XCTAssertEqual(stored.count, 3)
        XCTAssertEqual(Set(try XCTUnwrap(stored[0].objectValue).keys), Set([
            "id", "name", "projectId", "version", "source", "status", "inputs", "nodes", "currentNode", "completed", "createdAt",
            "mode", "finishedAt", "durationMs", "error", "mock", "alphaProjectId", "historyIds", "candidates", "outputs", "draft"
        ]))
        XCTAssertEqual(stored[0]["version"], .null)
        XCTAssertEqual(stored[0]["source"], "canvas")
        XCTAssertEqual(stored[0]["draft"]?["schemaVersion"], 1)
        XCTAssertNotNil(stored[0]["createdAt"]?.stringValue)
    }

    func testLimitDropsOldestAndRestartMarksRunningInterrupted() throws {
        var time = Date(timeIntervalSince1970: 2_000_000_000)
        let seeded = (0..<500).map { _ -> CanvasJob in
            time += 1
            var job = CanvasJob(project: "seed", mode: .node, nodeID: "seed", document: GraphDocument(nodes: [CanvasIntegrationDraftTests.brief("seed")]), alphaProject: "4076", now: time)
            job.status = .done
            job.stop(at: time)
            return job
        }
        try FileManager.default.createDirectory(at: jobsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = CanvasDraftSnapshot.encoder
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(seeded).write(to: jobsFile)
        let jobs = CanvasJobs(root: root, now: { time + 1 })
        let runningID = jobs.start(.init(mode: .simulate, nodeID: nil, document: .init(), alphaProject: "4076"),
                                   project: nil, history: history)
        XCTAssertEqual(jobs.records.count, 500)
        XCTAssertEqual(jobs.records.first?.projectId, "unassigned")
        XCTAssertEqual(jobs.records.last?.id, seeded[1].id)
        XCTAssertNil(jobs.record(seeded[0].id))
        let restarted = CanvasJobs(root: root)
        XCTAssertEqual(restarted.records.count, 500)
        let interrupted = try XCTUnwrap(restarted.record(runningID))
        XCTAssertEqual(interrupted.status, .interrupted)
        XCTAssertEqual(interrupted.error, "应用退出时运行未完成")
        XCTAssertNil(interrupted.durationMs, "不能把应用关闭期间计成运行耗时")
        XCTAssertEqual(CanvasJobs(root: root).record(runningID)?.status, .interrupted, "启动修正必须落盘")
    }

    func testNavigateRehydratesResultsAndOffersUndoableRestoreOnlyWhenNeeded() async throws {
        let recording = CanvasJobs(root: root)
        let original = try buildModel(jobs: recording)
        original.switchProject("A")
        let runDraft = try makeGraph(original)
        original.runNode("m1")
        try await idle(original.runs)
        let panned = Viewport(x: -5000, y: -3000, zoom: 0.25)
        let originalView = GraphCanvasView(registry: NodeCatalog.standard)
        original.attach(originalView)
        original.canvas(originalView, viewportChanged: panned)
        original.flushDrafts()
        let job = try XCTUnwrap(recording.records.first)
        let jobs = CanvasJobs(root: root)
        let model = try buildModel(jobs: jobs)
        model.switchProject("B")
        model.apply(.addNodes([CanvasIntegrationDraftTests.brief("foreign")]))
        let canvas = GraphCanvasView(registry: NodeCatalog.standard)
        canvas.frame = CGRect(x: 0, y: 0, width: 800, height: 700)
        model.attach(canvas)
        let app = AppModel()
        app.route = .tasks
        app.openCanvas(.record(job.id))
        XCTAssertEqual(app.route, .canvas)
        model.navigate(try XCTUnwrap(app.canvasRequest?.target))
        XCTAssertEqual(model.projectID, "A")
        XCTAssertEqual(model.selection, ["m1"])
        XCTAssertEqual(model.runs.outputs["m1"], job.outputs["m1"]?.value)
        XCTAssertEqual(model.replay?.state, .showing)
        XCTAssertFalse(model.replay?.missingArchive ?? true)
        model.revealRunNode(in: canvas)
        XCTAssertGreaterThanOrEqual(canvas.viewport.zoom, 0.5, "定位时节点体必须可见")
        let node = try XCTUnwrap(model.document.nodes.first { $0.id == "m1" })
        XCTAssertTrue(canvas.bounds.contains(canvas.viewPoint(fromCanvas: canvas.frame(of: node).origin)))
        XCTAssertEqual(model.document.viewport, panned, "定位不应改动草稿视口")
        XCTAssertNotEqual(model.document, runDraft, "选择现有节点时不能静默用运行快照覆盖参数")

        let candidate = try XCTUnwrap(job.candidates.first)
        let file = try XCTUnwrap(CanvasBodyImageLoader.historyFile(candidate.url, history: history))
        try FileManager.default.removeItem(at: file)
        model.navigate(.record(job.id))
        XCTAssertTrue(model.replay?.missingArchive == true)
        XCTAssertTrue(model.runs.outputs["m1"]?.notes?.contains("存档文件不存在") == true)

        model.apply(.removeNodes(["m1"]))
        let edited = model.document
        model.navigate(.record(job.id))
        XCTAssertEqual(model.document, edited)
        XCTAssertEqual(model.replay?.state, .graphChanged)
        XCTAssertTrue(model.selection.isEmpty)
        model.restoreRunDraft()
        XCTAssertEqual(model.document, runDraft)
        XCTAssertEqual(model.selection, ["m1"])
        model.undo()
        XCTAssertEqual(model.document, edited)
        model.switchProject("B")
        XCTAssertEqual(model.document.nodes.map(\.id), ["foreign"])
    }

    /// 用户反馈（2026-12-09）：从任务记录进入画板只有当前节点有内容。应像 sea flow 画板一样
    /// 保留整条工作流各节点的最近结果，再高亮进入的节点；重新打开项目时也带回结果。
    func testOpeningNodeRecordKeepsWholeWorkflowResults() async throws {
        let recording = CanvasJobs(root: root)
        let original = try buildModel(jobs: recording)
        original.switchProject("A")
        _ = try makeGraph(original)
        original.runNode("brief")
        try await idle(original.runs)
        original.runNode("m1")
        try await idle(original.runs)
        original.flushDrafts()
        XCTAssertEqual(recording.records.count, 2)
        let briefOutput = try XCTUnwrap(recording.records.last?.outputs["brief"]).value
        let m1Job = try XCTUnwrap(recording.records.first)
        XCTAssertEqual(m1Job.focusNode, "m1")

        let reopened = try buildModel(jobs: CanvasJobs(root: root))
        reopened.switchProject("A")
        XCTAssertEqual(reopened.runs.outputs["brief"], briefOutput, "打开项目时带回各节点最近结果")
        XCTAssertNotNil(reopened.runs.outputs["m1"])

        let model = try buildModel(jobs: CanvasJobs(root: root))
        model.navigate(.record(m1Job.id))
        XCTAssertEqual(model.projectID, "A")
        XCTAssertEqual(model.selection, ["m1"], "只高亮进入的节点")
        XCTAssertEqual(model.runs.outputs["m1"], m1Job.outputs["m1"]?.value)
        XCTAssertEqual(model.runs.outputs["brief"], briefOutput, "其它节点保留最近结果，不再清空")
    }

    func testTaskRecordsGroupByProjectWorkflowAndApp() throws {
        let jobs = CanvasJobs(root: root)
        let graph = GraphDocument(nodes: [CanvasIntegrationDraftTests.brief("brief")])
        let start = CanvasRunStart(mode: .node, nodeID: "brief", document: graph, alphaProject: "4076")
        jobs.start(start, project: "A", history: history, captureArchive: false)
        jobs.start(start, project: "B", history: history, captureArchive: false)
        jobs.start(start, project: "A", history: history, captureArchive: false)
        jobs.start(.init(mode: .live, nodeID: nil, document: graph, alphaProject: "4076"), project: "A", history: history,
                   app: .init(id: "app1", name: "海报", version: 2), captureArchive: false)
        let groups = AppsTaskRecords.groups(jobs.records)
        XCTAssertEqual(groups.map(\.id), ["app:app1", "canvas:A", "canvas:B"], "组按最近一次运行排序")
        XCTAssertEqual(groups[1].records.count, 2)
        XCTAssertTrue(groups[0].isApp)
    }

    func testSnapshotsAndRouteConsumptionWithInjectedProjects() async throws {
        _ = NSApplication.shared
        let jobs = CanvasJobs(root: root, now: { Date(timeIntervalSince1970: 1_796_729_113) })
        let saved = try buildModel(jobs: jobs)
        saved.switchProject("A")
        _ = try makeGraph(saved)
        saved.simulate()
        try await idle(saved.runs)
        saved.runNode("m1")
        try await idle(saved.runs)
        saved.flushDrafts()
        let id = try XCTUnwrap(jobs.records.first?.id)
        let projects = [project("A", "品牌开放日", example: true), project("B", "设计系统升级", example: false)]
        let app = AppModel()
        app.route = .tasks

        try await render("01-任务记录", view: TasksPage(projectsOverride: projects, jobs: jobs).environmentObject(app))
        let model = try buildModel(jobs: jobs)
        app.openCanvas(.project("A"))
        let view = CanvasPage(model: model, initialInspector: true)
            .modifier(CanvasWorkspaceBinding(canvas: model, projectsOverride: projects)).environmentObject(app)
        try await render("02-保存状态与项目", view: view) {
            XCTAssertNil(app.canvasRequest)
            XCTAssertEqual(model.projectID, "A")
            XCTAssertEqual(model.projectLabel, "品牌开放日（示例）")
            XCTAssertTrue(model.saveStatus.label.hasPrefix("已保存 "))
        }
        app.openCanvas(.record(id))
        try await render("03-打开运行记录", view: view) {
            XCTAssertNil(app.canvasRequest)
            XCTAssertEqual(model.selection, ["m1"])
            XCTAssertEqual(model.runs.outputs["m1"]?.mock, true)
            XCTAssertTrue(model.replay?.missingArchive == false)
        }
    }

    private func buildModel(jobs: CanvasJobs) throws -> CanvasPageModel {
        let transport = try MockAlphaTransport(directory: Self.repository.appendingPathComponent("tests/fixtures/alpha/image"))
        let credentials = InMemoryCredentialStore([InMemoryCredentialStore.key(role: "generate", project: "4076"): ("wf-gen-1", .token("test"))])
        return CanvasPageModel(environment: .init(projectId: { "4076" }, historyDirectory: history,
                                                   liveTransport: { transport }, credentials: { credentials },
                                                   executors: StandardExecutors.all), dataDirectory: root, jobs: jobs)
    }

    private func makeGraph(_ model: CanvasPageModel) throws -> GraphDocument {
        let brief = CanvasIntegrationDraftTests.brief("brief", value: "品牌开放日主视觉，主题「同行」。")
        let m1 = GraphNode(id: "m1", position: CGPoint(x: 355, y: 84), style: NodeStyle(width: 280), data: NodeData(defId: "M1"))
        let edge = GraphEdge(id: "e", source: "brief", sourceHandle: "text", target: "m1", targetHandle: "brief")
        XCTAssertTrue(model.apply(.batch([.addNodes([brief, m1]), .connect(edge)])))
        return model.document
    }

    private func idle(_ runner: CanvasRunController) async throws {
        for _ in 0..<500 where runner.isRunning { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(runner.isRunning)
    }

    private func project(_ id: String, _ name: String, example: Bool) -> Project {
        Project(id: id, name: name, brief: "", style: "editorial", updatedAt: nil, sectionCount: 0,
                websiteVersion: 0, nodeCount: 0, edgeCount: 0, isSample: example)
    }

    private func render<V: View>(_ name: String, view: V, assert: () -> Void = {}) async throws {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .light).environment(\.locale, Locale(identifier: "zh_CN")))
        let window = NSWindow(contentRect: CGRect(x: -4000, y: -4000, width: 1320, height: 800),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(500))
        host.layoutSubtreeIfNeeded()
        assert()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        XCTAssertEqual(bitmap.size.width, 1320)
        if ProcessInfo.processInfo.environment["PC08_SNAPSHOTS"] == "1" {
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: Self.repository.appendingPathComponent("docs/evidence/PC08/\(name).png"), options: .atomic)
        }
    }
}
