import AppKit
import Foundation
import SwiftUI
import LabsAlpha
import LabsGraphCore
import LabsGraphRunner
import XCTest
@testable import LabsDesign

/// 集成接线（2026-12-08）：画布页「模拟试跑」与「运行本节点」。网络一律回放，不触钥匙串。
@MainActor
final class CanvasRunControllerTests: XCTestCase {
    private var root: URL { (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() } }
    private var history: URL!

    override func setUp() async throws {
        history = root.appendingPathComponent("apps/macos/.build/integration-tmp/canvas-run-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: history)
    }

    private func replayEnvironment() throws -> CanvasRunEnvironment {
        let transport = try MockAlphaTransport(directory: root.appendingPathComponent("tests/fixtures/alpha/image"))
        let store = InMemoryCredentialStore([InMemoryCredentialStore.key(role: "generate", project: "4076"): ("wf-gen-1", .token("test"))])
        return CanvasRunEnvironment(projectId: { "4076" }, historyDirectory: history,
                                    liveTransport: { transport }, credentials: { store },
                                    executors: StandardExecutors.all)
    }

    private func briefToM1(_ model: CanvasPageModel) -> (brief: String, m1: String) {
        let brief = GraphNode(id: "b1", position: .zero, data: NodeData(defId: "io.brief", params: ["value": "2026 年会主视觉，主题「同行」。"]))
        let m1 = GraphNode(id: "m1", position: CGPoint(x: 300, y: 0), data: NodeData(defId: "M1", params: [:]))
        XCTAssertTrue(model.apply(.batch([.addNodes([brief, m1]),
                                          .connect(GraphEdge(id: "e1", source: "b1", sourceHandle: "text", target: "m1", targetHandle: "brief"))])))
        return ("b1", "m1")
    }

    private func waitIdle(_ model: CanvasPageModel) async throws {
        for _ in 0..<500 where model.runs.isRunning { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertFalse(model.runs.isRunning, "运行应在 5 秒内结束")
    }

    /// 工具栏「运行整图」：真实执行全部节点（这里用回放传输层代替网络），不再有模拟试跑（2026-12-09）。
    func testRunGraphExecutesLiveAndReports() async throws {
        let model = CanvasPageModel(environment: try replayEnvironment())
        let ids = briefToM1(model)
        model.runGraph()
        XCTAssertEqual(model.runs.activity, .live)
        try await waitIdle(model)
        XCTAssertEqual(model.runs.statuses[ids.m1], .done, model.runs.outputs[ids.m1]?.notes ?? "")
        XCTAssertTrue(model.notice?.text.hasPrefix("整图运行完成") == true, model.notice?.text ?? "")
        XCTAssertFalse(model.notice?.text.contains("模拟") == true)
    }

    func testRunNodeReplayWritesBackArchivesAndResolvesThumbnails() async throws {
        let model = CanvasPageModel(environment: try replayEnvironment())
        let ids = briefToM1(model)
        model.runNode(ids.m1)
        XCTAssertEqual(model.runs.activity, .node(ids.m1))
        try await waitIdle(model)
        let output = try XCTUnwrap(model.runs.outputs[ids.m1])
        XCTAssertEqual(output.status, .done)
        XCTAssertTrue(output.mock, "回放传输层的结果必须标模拟")
        // 结果写回节点参数（网页版 M1 的 value），可撤销。
        let node = try XCTUnwrap(model.document.nodes.first { $0.id == ids.m1 })
        XCTAssertTrue(node.data.params["value"]?.stringValue?.contains("\"real\":true") == true)
        // 候选图存档在历史目录，缩略图能从网页版路径解析回本机文件。
        let urls = output.result?["candidates"]?.arrayValue?.compactMap { $0["url"]?.stringValue } ?? []
        XCTAssertFalse(urls.isEmpty)
        for url in urls {
            let file = try XCTUnwrap(CanvasRunResult.localFile(for: url, history: history), url)
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), file.path)
            XCTAssertNotNil(CanvasRunResult.image(for: url, history: history))
        }
        XCTAssertNotNil(CanvasRunResult.archiveFolder(urls, history: history))
        model.undo()
        XCTAssertNil(model.document.nodes.first { $0.id == ids.m1 }?.data.params["value"], "写回可撤销")
    }

    func testInertEnvironmentFailsHonestly() async throws {
        let model = CanvasPageModel()
        let ids = briefToM1(model)
        model.runNode(ids.m1)
        try await waitIdle(model)
        let output = try XCTUnwrap(model.runs.outputs[ids.m1])
        XCTAssertEqual(output.status, .error)
        XCTAssertFalse(output.mock)
        XCTAssertEqual(model.notice?.text, output.notes, "失败原因以提示显示")
    }

    func testDeletingNodeClearsRunState() async throws {
        let model = CanvasPageModel(environment: try replayEnvironment())
        let ids = briefToM1(model)
        model.runGraph()
        try await waitIdle(model)
        XCTAssertNotNil(model.runs.statuses[ids.m1])
        model.apply(.removeNodes([ids.m1]))
        XCTAssertNil(model.runs.statuses[ids.m1])
        XCTAssertNil(model.runs.outputs[ids.m1])
    }

    func testAccountFallbackMatchesAccessChecker() {
        let session = "abcdEFGH1234"
        let tokens = InMemoryCredentialStore([InMemoryCredentialStore.key(role: "fusion", project: "4076"): ("9001", .token("t"))])
        let loggedIn = AccountFallbackCredentialStore(tokens: tokens, session: { session })
        XCTAssertEqual(loggedIn.credential(role: "fusion", project: "4076")?.workflowId, "9001", "导入的令牌优先")
        let fallback = loggedIn.credential(role: "canvas", project: "4076")
        XCTAssertEqual(fallback?.workflowId, AlphaAccessRoles.defaultWorkflows["4076"]?["canvas"])
        XCTAssertEqual(fallback?.credential, .account(session: session))
        XCTAssertNil(loggedIn.credential(role: "generate", project: "4336"), "4336 没有 generate 默认工作流")
        // generate 经 RoleCredentials 回退到 canvas 统一工作流，与设置页检查一致。
        let resolved = RoleCredentials.resolve(role: "generate", project: "4076", store: loggedIn)
        XCTAssertEqual(resolved?.workflowId, AlphaAccessRoles.defaultWorkflows["4076"]?["canvas"])
        XCTAssertEqual(resolved?.unified, true)

        let signedOut = AccountFallbackCredentialStore(tokens: tokens, session: { nil })
        XCTAssertNil(signedOut.credential(role: "canvas", project: "4076"))
        let invalid = AccountFallbackCredentialStore(tokens: tokens, session: { "bad;cookie" })
        XCTAssertNil(invalid.credential(role: "canvas", project: "4076"))
    }

    func testLocalFileRejectsEscapes() {
        let base: URL = history
        XCTAssertEqual(CanvasRunResult.localFile(for: "/api/history/run-1/cand-1.png", history: base)?.lastPathComponent, "cand-1.png")
        XCTAssertNil(CanvasRunResult.localFile(for: "/api/history/../secret.png", history: base))
        XCTAssertNil(CanvasRunResult.localFile(for: "/api/history/run-1/%2E%2E/x.png", history: base))
        XCTAssertNil(CanvasRunResult.localFile(for: "/api/file/123?workflowId=1", history: base))
        XCTAssertNil(CanvasRunResult.localFile(for: "https://example.com/a.png", history: base))
    }
}

/// 回归（2026-12-08 冒烟发现）：运行中切到其他侧栏页再回来，图和运行结果都丢了。
/// 画布模型改由 RootView 持有；页面销毁后运行结果仍落回同一模型，重建页面看到同一张图。
@MainActor
final class CanvasPageLifetimeTests: XCTestCase {
    private var root: URL { (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() } }

    func testRootViewOwnsCanvasModel() {
        let child = Mirror(reflecting: RootView()).children.first { $0.label == "_canvasModel" }
        XCTAssertTrue(child.map { $0.value is StateObject<CanvasPageModel> } ?? false, "画布模型必须由 RootView 以 @StateObject 持有")
    }

    func testRunFinishesAfterPageIsGone() async throws {
        let history = root.appendingPathComponent("apps/macos/.build/integration-tmp/lifetime-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: history) }
        let transport = try MockAlphaTransport(directory: root.appendingPathComponent("tests/fixtures/alpha/image"))
        let store = InMemoryCredentialStore([InMemoryCredentialStore.key(role: "generate", project: "4076"): ("wf-gen-1", .token("test"))])
        let model = CanvasPageModel(environment: CanvasRunEnvironment(
            projectId: { "4076" }, historyDirectory: history, liveTransport: { transport },
            credentials: { store }, executors: StandardExecutors.all))
        var host: NSHostingView<CanvasPage>? = NSHostingView(rootView: CanvasPage(model: model))
        host?.frame = CGRect(x: 0, y: 0, width: 1280, height: 800)
        host?.layoutSubtreeIfNeeded()
        let brief = GraphNode(id: "b1", position: .zero, data: NodeData(defId: "io.brief", params: ["value": "需求"]))
        let m1 = GraphNode(id: "m1", position: CGPoint(x: 300, y: 0), data: NodeData(defId: "M1", params: [:]))
        model.apply(.batch([.addNodes([brief, m1]),
                            .connect(GraphEdge(id: "e1", source: "b1", sourceHandle: "text", target: "m1", targetHandle: "brief"))]))
        model.runNode("m1")
        host = nil   // 切走页面
        for _ in 0..<500 where model.runs.isRunning { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(model.runs.outputs["m1"]?.status, .done, "离开页面后运行结果仍落回模型")
        let back = NSHostingView(rootView: CanvasPage(model: model))
        back.frame = CGRect(x: 0, y: 0, width: 1280, height: 800)
        back.layoutSubtreeIfNeeded()
        XCTAssertEqual(model.document.nodes.count, 2, "回到画布看到同一张图")
    }
}
