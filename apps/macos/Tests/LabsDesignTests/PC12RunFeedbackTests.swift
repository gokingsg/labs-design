import LabsAlpha
import LabsGraphCore
import LabsGraphRunner
import XCTest
@testable import LabsDesign

/// 用户实测（2026-12-09）：点 M1「生成本节点」像没反应，再点一次正好点到「取消」，整次运行被取消。
/// 现在点击后本节点与要补跑的上游立刻标为排队中，结束后不残留。
@MainActor
final class PC12RunFeedbackTests: XCTestCase {
    private static let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }

    func testQueuedImmediatelyAndClearedAfterRun() async throws {
        let root = CanvasDataDirectory.testScratch.appendingPathComponent("pc12-feedback-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let alpha = try MockAlphaTransport(directory: Self.repo.appendingPathComponent("tests/fixtures/alpha/image"))
        let credentials = InMemoryCredentialStore([InMemoryCredentialStore.key(role: "generate", project: "4076"): ("wf-gen-1", .token("test"))])
        let environment = CanvasRunEnvironment(projectId: { "4076" }, historyDirectory: root.appendingPathComponent("history", isDirectory: true),
                                               liveTransport: { alpha }, credentials: { credentials }, executors: StandardExecutors.all)
        let model = CanvasPageModel(environment: environment, dataDirectory: root, jobs: CanvasJobs(root: root))
        var brief = NodeCatalog.makeNode(definitionID: "io.brief", position: .zero)
        brief.id = "brief"
        var m1 = NodeCatalog.makeNode(definitionID: "M1", position: CGPoint(x: 400, y: 0))
        m1.id = "m1"
        model.apply(.batch([.addNodes([brief, m1]),
                            .connect(GraphEdge(id: "e1", source: "brief", sourceHandle: "text", target: "m1", targetHandle: "brief"))]))
        var notices: [String] = []
        model.runs.notify = { notices.append($0) }

        model.runNode("m1")
        XCTAssertEqual(model.runs.statuses["brief"], .queued, "上游立刻显示排队中")
        XCTAssertEqual(model.runs.statuses["m1"], .queued, "本节点立刻显示排队中，不像没反应")
        XCTAssertTrue(notices.first?.contains("先运行上游") == true, "提示先跑哪些上游")
        for _ in 0..<300 where model.runs.isRunning { try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(model.runs.statuses.values.contains(.queued), "结束后不残留排队中")
    }
}
