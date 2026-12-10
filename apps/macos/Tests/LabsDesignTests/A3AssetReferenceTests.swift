import Foundation
import LabsGraphCore
import LabsGraphRunner
import LabsProjectStore
import XCTest
@testable import LabsDesign

@MainActor
final class A3AssetReferenceTests: XCTestCase {
    private static let png = [
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgmPYfAAIvAZZNYJLOAAAAAElFTkSuQmCC",
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgnPYfAAIyAZeq05yBAAAAAElFTkSuQmCC",
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgmvYfAAI1AZj5TJ4SAAAAAElFTkSuQmCC"
    ]
    private static var inline: String { "data:image/png;base64," + png[0] }

    private actor Capture: NodeExecutor {
        struct Call: Equatable {
            let parameter: JSONValue?
            let connected: [PortInput]
        }
        private(set) var calls: [Call] = []

        func run(node: GraphNode, inputs: [String: [PortInput]], context: RunContext) async throws -> NodeOutput {
            calls.append(Call(parameter: node.data.params["image"], connected: inputs["refs"] ?? []))
            return NodeOutput(status: .done, notes: "测试执行器，仅记录输入", mock: true)
        }
    }

    private var root: URL!
    private var model: CanvasPageModel?

    override func setUp() async throws {
        let package = (0..<3).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        root = package.appendingPathComponent(".build/a3-tmp/\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        model?.sessions.releaseLocks()
        model = nil
        CanvasBodyImageLoader.setAssetResolver(nil)
        // 运行结束后结果在后台归档进项目文件夹；归档可能还在写，删除失败时稍等重试。
        for attempt in 0..<40 {
            do { try FileManager.default.removeItem(at: root); return } catch where attempt < 39 {
                try await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private func fixture(assigned: Bool = true, attach: Bool = true) throws -> (CanvasPageModel, ProjectLibrary, ProjectFolder, Capture) {
        let library = ProjectLibrary(locations: .scratch(root))
        let project = try library.create(name: "当前项目", at: root.appendingPathComponent("current"), id: "current")
        let capture = Capture()
        var env = CanvasRunEnvironment.inert()
        env.historyDirectory = root.appendingPathComponent("history")
        env.executors = { ["generate": capture] }
        let model = CanvasPageModel(environment: env, dataDirectory: root, jobs: CanvasJobs(root: root))
        self.model = model
        if attach { model.attach(library: library) }
        if assigned { model.switchProject(project.manifest.id) }
        return (model, library, project, capture)
    }

    private func save(_ library: ProjectLibrary, to destination: AssetDestination, color: Int = 0) async throws -> AssetReference {
        let data = try XCTUnwrap(Data(base64Encoded: Self.png[color]))
        let saved = try await library.save(.init(payload: .data(data), mime: "image/png", suggestedName: "测试图 \(color)",
                                                origin: .upload(filename: nil), mock: false), to: destination)
        return .init(destination: destination, assetID: saved.record.id)
    }

    private func pick(_ refs: [AssetReference], model: CanvasPageModel, id: String = "pic") async throws {
        try await CanvasBodyAssetPicker.apply(refs, to: id, model: model, session: model.session)
    }

    private func node(_ id: String, _ definition: String, params: [String: JSONValue]) -> GraphNode {
        .init(id: id, position: .zero, data: .init(defId: definition, params: params))
    }

    private func images(_ model: CanvasPageModel) -> [JSONValue]? {
        model.document.nodes.first { $0.id == "pic" }?.data.params["images"]?.arrayValue
    }

    private func waitForFinish(_ model: CanvasPageModel) async throws {
        for _ in 0..<200 where model.runs.isRunning { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(model.runs.isRunning)
    }

    func testPickerWritesCurrentProjectCopiesAndCapsAtSix() async throws {
        let (model, library, project, _) = try fixture()
        let current = AssetDestination.project(project.manifest.id)
        let other = try library.create(name: "其他项目", at: root.appendingPathComponent("other"), id: "other")
        let local = try await save(library, to: current)
        let remote = try await save(library, to: .project(other.manifest.id), color: 1)
        let common = try await save(library, to: .library, color: 2)
        model.replaceDraft(.init(nodes: [node("pic", "io.image", params: [:])]))
        try await pick([local, remote, common], model: model)
        let copied = try project.assets.records().filter { $0.id != local.assetID }
        let remoteCopy = try XCTUnwrap(copied.first { $0.origin == .reference(projectID: other.manifest.id, projectName: "其他项目", assetID: remote.assetID) })
        let commonCopy = try XCTUnwrap(copied.first { $0.origin == .reference(projectID: nil, projectName: nil, assetID: common.assetID) })
        XCTAssertNotEqual(remoteCopy.id, remote.assetID)
        XCTAssertNotEqual(commonCopy.id, common.assetID)
        XCTAssertEqual(images(model), [local, .init(destination: current, assetID: remoteCopy.id), .init(destination: current, assetID: commonCopy.id)]
            .map { .string($0.string) })
        try await pick([local, remote, common], model: model)
        XCTAssertEqual(images(model)?.count, 6)
        do { try await pick([local], model: model); XCTFail("应拒绝第七张图") }
        catch { XCTAssertEqual(error.localizedDescription, "图片节点最多使用 6 张图，请先移除一张。") }
        XCTAssertEqual(images(model)?.count, 6)
    }

    func testUnassignedPickerWritesLibraryReference() async throws {
        let (model, library, _, _) = try fixture(assigned: false)
        let common = try await save(library, to: .library)
        model.replaceDraft(.init(nodes: [node("pic", "io.image", params: [:])]))
        try await pick([common], model: model)
        XCTAssertEqual(images(model), [.string("asset:library/\(common.assetID)")])
    }

    func testNodeAndGraphExecutionReceiveDataURLButPersistOriginalDraft() async throws {
        let (model, library, project, capture) = try fixture()
        let asset = try await save(library, to: .project(project.manifest.id))
        let graph = GraphDocument(nodes: [
            node("pic", "io.image", params: ["images": [.string(asset.string)]]),
            node("target", "M1", params: ["image": .string(asset.string)])
        ], edges: [.init(id: "e", source: "pic", sourceHandle: "image", target: "target", targetHandle: "refs")])
        model.replaceDraft(graph)
        for target in ["target", nil] as [String?] {
            let task = if let target { model.runs.runNode(target, in: model.document) }
            else { model.runs.runGraph(model.document) }
            await task?.value
            try await waitForFinish(model)
            XCTAssertEqual(model.runs.statuses["target"], .done)
        }
        let calls = await capture.calls
        XCTAssertEqual(calls.count, 2)
        for call in calls {
            XCTAssertEqual(call.parameter, .string(Self.inline))
            XCTAssertEqual(call.connected.first?.value, [.string(Self.inline)])
        }
        XCTAssertEqual(model.document, graph)
        var records: [JSONValue] = []
        for _ in 0..<200 {
            records = try project.readRuns()
            if records.count == 2 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(records.count, 2)
        for record in records {
            let draft = try GraphDocument(object: XCTUnwrap(record["draft"]?.objectValue))
            XCTAssertEqual(AssetReferenceExpansion.references(in: draft), [asset.string])
            XCTAssertEqual(draft.nodes, graph.nodes)
        }
    }

    func testResolutionFailureStopsRunAndKeepsOriginalMessage() async throws {
        let (model, library, _, capture) = try fixture()
        let reference = "asset:invalid"
        model.replaceDraft(.init(nodes: [node("target", "M1", params: ["image": .string(reference)])]))
        let realResolver = try XCTUnwrap(library.assetResolver?.dataURL)
        model.runs.resolveAsset = { value in
            XCTAssertFalse(Thread.isMainThread)
            return try realResolver(value)
        }
        await model.runs.runNode("target", in: model.document)?.value
        try await waitForFinish(model)
        let expected = "参考图「asset:invalid」找不到：无法识别素材引用格式。可在节点里重新选择。"
        XCTAssertEqual(model.notice?.text, expected)
        XCTAssertEqual(model.runs.statuses["target"], .error)
        XCTAssertEqual(model.runs.outputs["target"]?.notes, expected)
        model.runs.resolveAsset = nil
        await model.runs.runGraph(model.document)?.value
        try await waitForFinish(model)
        XCTAssertEqual(model.runs.statuses["target"], .error)
        XCTAssertEqual(model.notice?.text, "参考图「asset:invalid」找不到：项目存储不可用。可在节点里重新选择。")
        let calls = await capture.calls
        XCTAssertTrue(calls.isEmpty)
    }

    func testReferenceRunKeepsQueueFeedbackForUpstreamWithoutResults() async throws {
        let (model, library, _, _) = try fixture()
        let asset = try await save(library, to: .library)
        let doc = GraphDocument(nodes: [node("brief", "io.brief", params: [:]),
                                        node("target", "M1", params: ["image": .string(asset.string)])],
                                edges: [.init(id: "e", source: "brief", sourceHandle: "text", target: "target", targetHandle: "brief")])
        let runs = model.runs
        var queued: [String: RunStatus] = [:]
        runs.notify = { [weak runs] message in
            if message.hasPrefix("先运行上游：") { queued = runs?.statuses ?? [:] }
        }
        await runs.runNode("target", in: doc)?.value
        try await waitForFinish(model)
        XCTAssertEqual(queued, ["target": .queued, "brief": .queued])
        XCTAssertFalse(runs.statuses.values.contains(.queued))
    }

    func testResolverRejectsNonImageBytesAndFilesOver15MB() async throws {
        let (_, library, _, _) = try fixture()
        let asset = try await save(library, to: .library)
        let file = try await library.resolve(asset).url
        let resolve = try XCTUnwrap(library.assetResolver?.dataURL)
        try await Task.detached {
            try Data("不是图片".utf8).write(to: file)
            XCTAssertThrowsError(try resolve(asset.string)) {
                XCTAssertEqual($0.localizedDescription, "项目素材不是有效的图片。")
            }
            let handle = try FileHandle(forWritingTo: file)
            try handle.truncate(atOffset: 15_000_001)
            try handle.close()
            XCTAssertThrowsError(try resolve(asset.string)) {
                XCTAssertEqual($0.localizedDescription, "项目素材文件缺失或大小不受支持。")
            }
        }.value
    }

    func testThumbnailResolvesReferenceAndMissingAssetReturnsNil() async throws {
        let (_, library, _, _) = try fixture()
        let asset = try await save(library, to: .library)
        let picture = try XCTUnwrap(CanvasBodyPicture(value: ["dataUrl": .string(asset.string)], title: "参考图"))
        let loader = CanvasBodyImageLoader()
        let history = root.appendingPathComponent("history")
        let image = await loader.image(picture.source, history: history, pixels: 24)
        XCTAssertEqual(image?.width, 1)
        try library.collection(.library).trash(id: asset.assetID)
        let missing = await loader.image(picture.source, history: history, pixels: 24)
        XCTAssertNil(missing)
    }

    func testPortableExportExpandsReferencesWithoutChangingSavedWorkflow() async throws {
        let (model, library, project, _) = try fixture()
        let asset = try await save(library, to: .project(project.manifest.id))
        model.replaceDraft(.init(nodes: [node("pic", "io.image", params: ["images": [.string(asset.string)]])]))
        XCTAssertTrue(model.session.flush())
        let file = root.appendingPathComponent("export.json")
        try await model.exportWorkflow(to: file)
        XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("asset:"))
        XCTAssertEqual(try CanvasWorkflowFiles.read(file).nodes.first?.data.params["images"], [.string(Self.inline)])
        let original = try CanvasDraftSnapshot.read(project.readWorkflow(model.workflowName))
        XCTAssertEqual(original, model.document)
        XCTAssertEqual(AssetReferenceExpansion.references(in: original), [asset.string])

        let missing = "asset:library/ast_missing"
        model.updateParams("pic", patch: ["images": [.string(asset.string), .string(missing), .string(missing)]])
        try await model.exportWorkflow(to: file)
        XCTAssertEqual(try CanvasWorkflowFiles.read(file).nodes.first?.data.params["images"], [.string(Self.inline), .string(missing), .string(missing)])
        XCTAssertEqual(model.notice?.text, "有 1 张参考图无法读取，已保留引用")
    }

    func testLegacyInlineImageStillRunsAndDisplaysWithoutResolver() async throws {
        let (model, _, _, capture) = try fixture(assigned: false, attach: false)
        let image = await CanvasBodyImageLoader().image(.reference(Self.inline), history: root, pixels: 24)
        XCTAssertEqual(image?.width, 1)
        model.replaceDraft(.init(nodes: [node("target", "M1", params: ["image": .string(Self.inline)])]))
        XCTAssertNil(model.runs.resolveAsset)
        await model.runs.runNode("target", in: model.document)?.value
        try await waitForFinish(model)
        let calls = await capture.calls
        XCTAssertEqual(calls.first?.parameter, .string(Self.inline))
        XCTAssertEqual(model.runs.statuses["target"], .done)
    }
}
