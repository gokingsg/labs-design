import AppKit
import LabsAlpha
import LabsGraphCanvas
import LabsGraphCore
import LabsGraphRunner
import XCTest
@testable import LabsDesign

/// PC12 跨模块端到端（离线回放，不调用真实平台）：
/// 新建 → 模板 → 编辑 → 单节点运行 → 任务记录 → 模拟重启后草稿与记录仍在 → 点记录回到画布并恢复结果
/// → 发布 → 应用库运行 → 任务记录同时有画布运行与应用运行，且都标「模拟」。
@MainActor
final class PC12EndToEndTests: XCTestCase {
    private static let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    private var root: URL!

    override func setUp() async throws {
        root = CanvasDataDirectory.testScratch.appendingPathComponent("pc12-e2e-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: root) }

    private func environment() throws -> (CanvasRunEnvironment, MockAlphaTransport) {
        let alpha = try MockAlphaTransport(directory: Self.repo.appendingPathComponent("tests/fixtures/alpha/image"))
        let credentials = InMemoryCredentialStore([
            InMemoryCredentialStore.key(role: "generate", project: "4076"): ("wf-gen-1", .token("test")),
            InMemoryCredentialStore.key(role: "refine", project: "4076"): ("wf-ref-1", .token("test")),
        ])
        return (CanvasRunEnvironment(projectId: { "4076" }, historyDirectory: root.appendingPathComponent("history", isDirectory: true),
                                     liveTransport: { alpha }, credentials: { credentials }, executors: StandardExecutors.all), alpha)
    }

    private func idle(_ runs: CanvasRunController) async throws {
        for _ in 0..<500 where runs.isRunning { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(runs.isRunning, "回放运行应在 5 秒内结束")
    }

    func testCanvasToAppLibraryChainSurvivesRestart() async throws {
        let (environment, alpha) = try environment()
        let brief = "2026 年会主视觉，主题「同行」，云海与晨光。"

        // 1. 新建 → 模板 → 编辑 Brief → 运行 M1。
        let firstJobs = CanvasJobs(root: root)
        let first = CanvasPageModel(environment: environment, dataDirectory: root, jobs: firstJobs)
        first.switchProject("pc12")
        let template = try XCTUnwrap(GraphTemplates.template("labs-kv"))
        first.insertTemplate(template)
        let briefNode = try XCTUnwrap(first.document.nodes.first { $0.data.defId == "io.brief" })
        let m1 = try XCTUnwrap(first.document.nodes.first { $0.data.defId == "M1" })
        first.updateParams(briefNode.id, patch: ["value": .string(brief)])
        first.runNode(m1.id)
        try await idle(first.runs)
        let output = try XCTUnwrap(first.runs.outputs[m1.id])
        XCTAssertTrue([.done, .review].contains(output.status), output.notes ?? "")
        XCTAssertTrue(output.mock, "回放结果必须标模拟")
        XCTAssertEqual(alpha.calls.filter { $0.operation == "run" }.map(\.workflowId), ["wf-gen-1"])
        let canvasJob = try XCTUnwrap(firstJobs.records.first)
        XCTAssertEqual(canvasJob.projectId, "pc12")
        XCTAssertTrue(canvasJob.mock)
        XCTAssertNil(canvasJob.app)
        first.flushDrafts()
        let saved = first.document

        // 2. 模拟重启：新的模型和记录对象只从数据目录读取。
        let jobs = CanvasJobs(root: root)
        let second = CanvasPageModel(environment: environment, dataDirectory: root, jobs: jobs)
        second.switchProject("pc12")
        XCTAssertEqual(second.document.nodes.map(\.id), saved.nodes.map(\.id), "重启后草稿仍在")
        XCTAssertEqual(second.document.nodes.first { $0.id == briefNode.id }?.data.params["value"], .string(brief), "编辑内容已落盘")
        XCTAssertNotNil(jobs.record(canvasJob.id), "重启后任务记录仍在")
        // 2026-12-09 起按用户要求：与 sea flow 画板一致，重开项目带回各节点最近结果（模拟标记随之保留）。
        XCTAssertEqual(second.runs.outputs[m1.id], canvasJob.outputs[m1.id]?.value, "重启后带回各节点最近结果")
        XCTAssertEqual(second.runs.outputs[m1.id]?.mock, true)

        // 3. 任务记录 → 回到画布并恢复该次结果。
        second.switchProject(nil)
        let app = AppModel()
        app.route = .tasks
        app.openCanvas(.record(canvasJob.id))
        XCTAssertEqual(app.route, .canvas)
        second.navigate(try XCTUnwrap(app.canvasRequest?.target))
        XCTAssertEqual(second.projectID, "pc12")
        XCTAssertEqual(second.selection, [m1.id])
        XCTAssertEqual(second.runs.outputs[m1.id]?.mock, true)
        XCTAssertEqual(second.replay?.state, .showing)
        XCTAssertFalse(second.replay?.missingArchive ?? true)

        // 4. 发布 → 应用库运行（回放）→ 任务记录登记应用名与版本。
        let library = AppsLibraryModel(root: root, environment: environment, records: jobs)
        let release = try await library.publish(id: nil, name: template.name, description: "PC12 离线回放验收。",
                                                graph: PublishedGraph(second.document))
        XCTAssertEqual(release.version, 1)
        for field in release.definition.fields where field.required {
            library.inputs[field.key] = .string(field.key.hasSuffix(".instruction") ? "主标题改成「同行 2026」" : brief)
        }
        let submitted = await library.run(labsProject: "pc12", requestID: "pc12-e2e")
        let queued = try XCTUnwrap(submitted, library.issue ?? "")
        for _ in 0..<400 where jobs.record(queued.id)?.finishedAt == nil { try await Task.sleep(for: .milliseconds(20)) }
        let appJob = try XCTUnwrap(jobs.record(queued.id))
        XCTAssertEqual(appJob.app?.name, template.name)
        XCTAssertEqual(appJob.app?.version, 1)
        XCTAssertTrue(appJob.mock, "应用库回放运行必须标模拟")
        XCTAssertNotNil(appJob.finishedAt)
        XCTAssertEqual(Set(jobs.records.map(\.id)), [canvasJob.id, appJob.id], "任务记录同时有画布运行与应用运行")

        // 5. 应用记录再次重启后仍可读，点开去应用库而不是画布。
        let reloaded = CanvasJobs(root: root)
        XCTAssertEqual(reloaded.record(appJob.id)?.app, appJob.app)
        let navigation = AppModel()
        TasksPage.openRecord(try XCTUnwrap(reloaded.record(appJob.id)), navigation: navigation, apps: { library })
        XCTAssertEqual(navigation.route, .apps)
    }
}
