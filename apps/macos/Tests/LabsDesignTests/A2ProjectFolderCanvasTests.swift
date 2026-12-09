import Foundation
import LabsAlpha
import LabsGraphCore
import LabsGraphRunner
import LabsProjectStore
import XCTest
@testable import LabsDesign

/// A2（docs/20 §3）：已绑定文件夹的项目，画布写进「工作流/主视觉.json」，运行结果归档到「产出/」与 runs.json。
@MainActor
final class A2ProjectFolderCanvasTests: XCTestCase {
    private static let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    private var root: URL!

    override func setUp() async throws {
        root = CanvasDataDirectory.testScratch.appendingPathComponent("a2-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: root) }

    private func model(_ library: ProjectLibrary) throws -> CanvasPageModel {
        let alpha = try MockAlphaTransport(directory: Self.repo.appendingPathComponent("tests/fixtures/alpha/image"))
        let credentials = InMemoryCredentialStore([InMemoryCredentialStore.key(role: "generate", project: "4076"): ("wf-gen-1", .token("test"))])
        let data = root.appendingPathComponent("data", isDirectory: true)
        let environment = CanvasRunEnvironment(projectId: { "4076" }, historyDirectory: data.appendingPathComponent("history", isDirectory: true),
                                               liveTransport: { alpha }, credentials: { credentials }, executors: StandardExecutors.all)
        let model = CanvasPageModel(environment: environment, dataDirectory: data, jobs: CanvasJobs(root: data))
        model.attach(library: library)
        return model
    }

    private func brief(_ id: String, _ text: String) -> GraphNode {
        var node = NodeCatalog.makeNode(definitionID: "io.brief", position: .zero)
        node.id = id
        node.data.params["value"] = .string(text)
        return node
    }

    func testBoundProjectSavesWorkflowIntoFolderAndLegacyDraftIsRead() async throws {
        let library = ProjectLibrary(locations: .scratch(root))
        // 先在数据目录留一份旧草稿：绑定后首次打开读它，保存时写进项目文件夹。
        let legacy = CanvasDraftFiles(root: root.appendingPathComponent("data", isDirectory: true))
        try legacy.save(GraphDocument(nodes: [brief("old", "旧草稿")]), for: "p1")
        let folder = try library.create(name: "年会", id: "p1")
        let model = try model(library)
        model.switchProject("p1")
        XCTAssertEqual(model.document.nodes.map(\.id), ["old"], "没有工作流文件时读数据目录里的旧草稿")
        model.apply(.addNodes([brief("new", "新内容")]))
        XCTAssertTrue(model.session.flush())
        let saved = try CanvasDraftSnapshot.read(folder.readWorkflow("主视觉"))
        XCTAssertEqual(Set(saved.nodes.map(\.id)), ["old", "new"])
        XCTAssertEqual(try legacy.load("p1").document.nodes.map(\.id), ["old"], "旧草稿不被改动")

        // 重新打开：读项目文件夹里的工作流。
        model.sessions.releaseLocks()
        let reopened = try self.model(library)
        reopened.switchProject("p1")
        XCTAssertEqual(Set(reopened.document.nodes.map(\.id)), ["old", "new"])
        reopened.sessions.releaseLocks()
    }

    func testLockedProjectOpensReadOnly() throws {
        let library = ProjectLibrary(locations: .scratch(root))
        let folder = try library.create(name: "占用", id: "p2")
        try CanvasProjectFolderBridge.save(GraphDocument(nodes: [brief("a", "内容")]), as: "主视觉", to: folder)
        // 伪造另一台机器刚刚写下的锁。
        let lock = folder.root.appendingPathComponent(".labs/.lock")
        try Data(#"{"pid":1,"host":"另一台电脑","startedAt":"2026-12-09T00:00:00Z"}"#.utf8).write(to: lock)
        let model = try model(library)
        model.switchProject("p2")
        XCTAssertEqual(model.document.nodes.map(\.id), ["a"], "被占用时仍显示画布")
        guard case .failure(let reason) = model.saveStatus else { return XCTFail("应提示不保存") }
        XCTAssertTrue(reason.contains("另一台电脑") && reason.contains("改动不会保存"), reason)
        model.apply(.addNodes([brief("b", "x")]))
        XCTAssertFalse(model.session.flush())
        XCTAssertEqual(try CanvasDraftSnapshot.read(folder.readWorkflow("主视觉")).nodes.map(\.id), ["a"])
    }

    func testRunArchivesOutputsAndRecord() async throws {
        let library = ProjectLibrary(locations: .scratch(root))
        let folder = try library.create(name: "归档", id: "p3")
        let model = try model(library)
        model.switchProject("p3")
        var m1 = NodeCatalog.makeNode(definitionID: "M1", position: CGPoint(x: 400, y: 0))
        m1.id = "m1"
        model.apply(.batch([.addNodes([brief("b", "年会主视觉"), m1]),
                            .connect(GraphEdge(id: "e", source: "b", sourceHandle: "text", target: "m1", targetHandle: "brief"))]))
        model.runNode("m1")
        for _ in 0..<300 where model.runs.isRunning { try await Task.sleep(for: .milliseconds(10)) }
        var runs: [JSONValue] = []
        for _ in 0..<200 {
            runs = try folder.readRuns()
            if !runs.isEmpty { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let run = try XCTUnwrap(runs.first)
        XCTAssertEqual(run["projectId"]?.stringValue, "p3")
        let output = try XCTUnwrap(run["outputFolder"]?.stringValue)
        XCTAssertTrue(output.hasPrefix("产出/"), output)
        let images = try FileManager.default.contentsOfDirectory(atPath: folder.root.appendingPathComponent(output).path)
        XCTAssertFalse(images.isEmpty, "候选图复制进了产出文件夹")
        XCTAssertTrue(images.allSatisfy { $0.hasSuffix(".png") || $0.hasSuffix(".jpg") || $0.hasSuffix(".webp") }, "\(images)")
        let meta = folder.root.appendingPathComponent(".labs/history/\(run["id"]?.stringValue ?? "")/meta.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: meta.path))
        model.sessions.releaseLocks()
    }

    func testUnboundProjectStillUsesDataDirectory() throws {
        let library = ProjectLibrary(locations: .scratch(root))
        let model = try model(library)
        model.switchProject("loose")
        model.apply(.addNodes([brief("x", "未绑定")]))
        XCTAssertTrue(model.session.flush())
        let legacy = CanvasDraftFiles(root: root.appendingPathComponent("data", isDirectory: true))
        XCTAssertEqual(try legacy.load("loose").document.nodes.map(\.id), ["x"])
    }
}
