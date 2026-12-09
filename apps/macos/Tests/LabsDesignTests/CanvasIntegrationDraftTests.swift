import AppKit
import LabsAlpha
import LabsGraphCanvas
import LabsGraphCore
import LabsGraphRunner
import XCTest
@testable import LabsDesign

@MainActor
final class CanvasIntegrationDraftTests: XCTestCase {
    private var root: URL!
    private var files: CanvasDraftFiles { CanvasDraftFiles(root: root) }

    override func setUp() async throws {
        root = CanvasDataDirectory.testScratch.appendingPathComponent("draft-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: root) }

    /// 用户反馈（2026-12-09）：移动画布就触发保存太频繁。只平移/缩放不显示「保存中」，5 秒内不写盘，退出时照样写。
    func testViewportOnlyChangesSaveQuietlyAndLazily() async throws {
        let model = CanvasPageModel(dataDirectory: root)
        let view = GraphCanvasView(registry: NodeCatalog.standard)
        model.attach(view)
        let main = try files.file(for: nil)
        model.apply(.addNodes([Self.brief("a")]))
        try await waitForSave(model)
        let written = try Data(contentsOf: main)
        let status = model.saveStatus
        for step in 1...10 { view.pan(by: CGPoint(x: step, y: 0)) }
        view.setZoom(0.8, anchor: .zero)
        XCTAssertEqual(model.saveStatus, status, "平移缩放不显示保存中")
        try await Task.sleep(for: .milliseconds(800))
        XCTAssertEqual(try Data(contentsOf: main), written, "停手不到 5 秒不写盘")
        NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
        XCTAssertEqual(try files.load(nil).document.viewport?.zoom, 0.8, "退出时视口照样保存")
    }

    func testDebounceAndViewportSaveAndSynchronousQuitFlush() async throws {
        let model = CanvasPageModel(dataDirectory: root)
        let view = GraphCanvasView(registry: NodeCatalog.standard)
        model.attach(view)
        let main = try files.file(for: nil)
        model.apply(.addNodes([Self.brief("a")]))
        XCTAssertEqual(model.saveStatus, .saving)
        XCTAssertFalse(FileManager.default.fileExists(atPath: main.path))
        try await Task.sleep(for: .milliseconds(100))
        view.setZoom(1.5, anchor: .zero)
        XCTAssertEqual(model.document.viewport?.zoom, 1.5)
        // 此时防抖必须仍未写盘（从最新的视口事件计时）。
        XCTAssertFalse(FileManager.default.fileExists(atPath: main.path))
        try await waitForSave(model)
        XCTAssertEqual(try files.load(nil).document, model.document)
        XCTAssertFalse(FileManager.default.fileExists(atPath: main.appendingPathExtension("bak").path))
        model.bodyEdits.change(.init(id: "a", key: "value"), to: "退出前仍在输入")
        NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
        XCTAssertEqual(try files.load(nil).document.nodes.first?.data.params["value"], "退出前仍在输入")
        XCTAssertNil(try CanvasDraftSnapshot.read(Data(contentsOf: main.appendingPathExtension("bak"))).nodes.first?.data.params["value"])
    }

    func testDraftRecoveryKeepsTwoDamagedFilesAndKeepsValidBackup() throws {
        let first = GraphDocument(nodes: [Self.brief("a")])
        let second = GraphDocument(nodes: [Self.brief("b")])
        try files.save(first, for: "qa")
        try files.save(second, for: "qa")
        let main = try files.file(for: "qa"), backup = main.appendingPathExtension("bak")
        try Data("坏主档".utf8).write(to: main)
        let fallback = try files.load("qa")
        XCTAssertEqual(fallback.document, first)
        XCTAssertTrue(fallback.notice?.contains("上一版") == true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: main.path))
        try files.save(second, for: "qa")
        XCTAssertEqual(try CanvasDraftSnapshot.read(Data(contentsOf: backup)), first, "不能把坏主档转成备份")
        try Data("坏主档二".utf8).write(to: main)
        try Data("坏备份".utf8).write(to: backup)
        let empty = try files.load("qa")
        XCTAssertEqual(empty.document, GraphDocument())
        XCTAssertTrue(empty.notice?.contains("空画布") == true)
        let folder = main.deletingLastPathComponent()
        let quarantined = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        XCTAssertEqual(Set(try quarantined.map { try String(contentsOf: $0, encoding: .utf8) }), ["坏主档", "坏主档二", "坏备份"])
    }

    func testFutureVersionIsNotReplacedByBackupOrAutosave() throws {
        try files.save(GraphDocument(nodes: [Self.brief("old")]), for: nil)
        try files.save(GraphDocument(nodes: [Self.brief("new")]), for: nil)
        let main = try files.file(for: nil)
        let bytes = Data(#"{"schemaVersion":2,"nodes":[],"edges":[]}"#.utf8)
        try bytes.write(to: main)
        XCTAssertThrowsError(try files.load(nil)) { XCTAssertTrue($0.localizedDescription.contains("高于当前支持")) }
        let model = CanvasPageModel(dataDirectory: root)
        XCTAssertTrue(model.notice?.text.contains("原文件未改动") == true)
        model.apply(.addNodes([Self.brief("scratch")]))
        model.flushDrafts()
        XCTAssertEqual(try Data(contentsOf: main), bytes)
        XCTAssertTrue(model.saveStatus.label.contains("保存失败"))
    }

    func testInterruptedChildWriteKeepsLastCompleteDraft() async throws {
        let old = GraphDocument(nodes: [Self.brief("complete")])
        try files.save(old, for: nil)
        let main = try files.file(for: nil)
        let staged = main.deletingLastPathComponent().appendingPathComponent(".interrupted-write")
        let ready = main.deletingLastPathComponent().appendingPathComponent(".child-ready")
        let input = Pipe(), child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sh")
        // 模拟原子替换的两个阶段，在临时文件只写了半份、未 rename 时终止进程。
        child.arguments = ["-c", "printf '%s' '{\"nodes\":[' > \"$1\"; : > \"$2\"; read -r go; mv \"$1\" \"$3\"", "pc08", staged.path, ready.path, main.path]
        child.standardInput = input
        try child.run()
        defer { if child.isRunning { child.terminate(); child.waitUntilExit() } }
        for _ in 0..<100 where !FileManager.default.fileExists(atPath: ready.path) {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: ready.path))
        child.terminate()
        child.waitUntilExit()
        XCTAssertEqual(child.terminationReason, .uncaughtSignal)
        XCTAssertEqual(try String(contentsOf: staged, encoding: .utf8), #"{"nodes":["#)
        XCTAssertEqual(try files.load(nil).document, old)
    }

    func testWebDraftRoundTripStripsOnlyRuntimeState() throws {
        let repository = CanvasDataDirectory.testScratch.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        struct Row: Decodable { let id: String; let draft: JSONValue }
        let fixture = repository.appendingPathComponent("tests/fixtures/graph/templates.json")
        let samples = try JSONDecoder().decode([Row].self, from: Data(contentsOf: fixture))
        XCTAssertFalse(samples.isEmpty)
        for sample in samples {
            var expected = try XCTUnwrap(sample.draft.objectValue)
            expected["schemaVersion"] = 1
            let graph = try CanvasDraftSnapshot.read(JSONEncoder().encode(sample.draft))
            XCTAssertEqual(try JSONValue.parse(CanvasDraftSnapshot.write(graph)), .object(expected), sample.id)
        }
        let web = Data(#"""
        {"nodes":[{"id":"from","type":"sea","position":{"x":1,"y":2,"future":12},"data":{"defId":"io.brief","params":{"future":[null,true]},"bypass":false,"newData":true,"status":"done","output":{"fake":true}},"style":{"width":230,"newStyle":"值"},"newNode":"值","selected":true},{"id":"to","type":"sea","position":{"x":3,"y":4},"data":{"defId":"io.output","params":{},"bypass":false}}],"edges":[{"id":"e","source":"from","target":"to","sourceHandle":null,"targetHandle":"result","type":"default","animated":true,"selected":true}],"viewport":{"x":-1,"y":8,"zoom":1.4,"newViewport":true},"newDocument":{"enabled":true}}
        """#.utf8)
        let next = try CanvasDraftSnapshot.read(web)
        let written = try JSONValue.parse(CanvasDraftSnapshot.write(next))
        var expected = try XCTUnwrap(JSONValue.parse(web).objectValue)
        expected["schemaVersion"] = 1
        var nodes = try XCTUnwrap(expected["nodes"]?.arrayValue)
        var node = try XCTUnwrap(nodes[0].objectValue)
        node.removeValue(forKey: "selected")
        var data = try XCTUnwrap(node["data"]?.objectValue)
        data.removeValue(forKey: "status"); data.removeValue(forKey: "output")
        node["data"] = .object(data); nodes[0] = .object(node); expected["nodes"] = .array(nodes)
        var edge = try XCTUnwrap(expected["edges"]?.arrayValue?.first?.objectValue)
        edge.removeValue(forKey: "selected"); expected["edges"] = [.object(edge)]
        XCTAssertEqual(written, .object(expected))
    }

    func testProjectSwitchFlushesBeforeTargetLoadAndKeepsUndoSeparate() throws {
        let model = CanvasPageModel(dataDirectory: root)
        try files.save(GraphDocument(nodes: [Self.brief("first-B")]), for: "B")
        model.switchProject("A")
        model.apply(.addNodes([Self.brief("from-A")]))
        XCTAssertTrue(model.canUndo)
        XCTAssertFalse(FileManager.default.fileExists(atPath: try files.file(for: "A").path))
        model.switchProject("B")
        XCTAssertEqual(try files.load("A").document.nodes.map(\.id), ["from-A"])
        XCTAssertEqual(model.document.nodes.map(\.id), ["first-B"])
        XCTAssertFalse(model.canUndo)
        model.apply(.addNodes([Self.brief("second-B")]))
        model.switchProject("A")
        XCTAssertEqual(model.document.nodes.map(\.id), ["from-A"])
        model.undo()
        XCTAssertTrue(model.document.nodes.isEmpty)
        model.switchProject("B")
        XCTAssertEqual(model.document.nodes.map(\.id), ["first-B", "second-B"])
        model.undo()
        XCTAssertEqual(model.document.nodes.map(\.id), ["first-B"])
        XCTAssertEqual(try files.load(nil).document, GraphDocument())
    }

    func testImportExportUndoAndChineseValidationErrors() async throws {
        let model = CanvasPageModel(dataDirectory: root)
        let imported = root.appendingPathComponent("web.json"), output = root.appendingPathComponent("export.json")
        let graph = GraphDocument(nodes: [Self.brief("imported")], viewport: Viewport(x: 3, y: 7, zoom: 1.8), extra: ["future": "保留"])
        try CanvasWorkflowFiles.write(graph, to: imported)
        model.apply(.addNodes([Self.brief("mine")]))
        let before = model.document
        try model.importWorkflow(from: imported)
        XCTAssertEqual(model.document, graph)
        try await model.exportWorkflow(to: output)
        XCTAssertEqual(try CanvasWorkflowFiles.read(output), graph)
        model.undo()
        XCTAssertEqual(model.document, before)
        model.redo()
        XCTAssertEqual(model.document, graph)
        try Data("{oops".utf8).write(to: imported)
        XCTAssertThrowsError(try model.importWorkflow(from: imported)) { XCTAssertEqual($0.localizedDescription, "不是有效的 JSON。") }
        try Data(#"{"nodes": [], "edges": "错误"}"#.utf8).write(to: imported)
        XCTAssertThrowsError(try model.importWorkflow(from: imported)) { XCTAssertTrue($0.localizedDescription.contains("必须为数组")) }
        XCTAssertEqual(model.document, graph, "失败的导入不覆写当前草稿")
    }

    func testInvalidProjectAndSymlinkStayInsideDataDirectory() throws {
        XCTAssertThrowsError(try files.file(for: "../escape"))
        XCTAssertThrowsError(try files.file(for: "jobs"))
        XCTAssertThrowsError(try files.file(for: "UNASSIGNED"))
        let main = try files.file(for: nil)
        let target = root.appendingPathComponent("unrelated.json")
        try Data("不应覆盖".utf8).write(to: target)
        try FileManager.default.createDirectory(at: main.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: main, withDestinationURL: target)
        XCTAssertThrowsError(try files.load(nil))
        XCTAssertThrowsError(try files.save(GraphDocument(), for: nil))
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), "不应覆盖")
    }

    static func brief(_ id: String, value: String? = nil) -> GraphNode {
        GraphNode(id: id, position: CGPoint(x: 34, y: 84), data: NodeData(defId: "io.brief", params: value.map { ["value": .string($0)] } ?? [:]))
    }

    private func waitForSave(_ model: CanvasPageModel) async throws {
        for _ in 0..<100 where model.saveStatus == .saving { try await Task.sleep(for: .milliseconds(10)) }
        guard case .saved = model.saveStatus else { return XCTFail(model.saveStatus.label) }
    }
}
