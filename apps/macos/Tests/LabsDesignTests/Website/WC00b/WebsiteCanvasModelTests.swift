import XCTest
import LabsProjectStore
import LabsWebsiteCore
@testable import LabsDesign

/// WC00b：界面模型的编辑、撤销重做、保存、只读、生成门禁与恢复（真实 WebsiteEditor 与 FileWebsiteStore）。
@MainActor
final class WebsiteCanvasModelTests: XCTestCase {
    private final class FakePipeline: WebsitePipelining {
        var calls = 0
        var result: Result<WebsiteVersionRecord, Error>
        init(_ result: Result<WebsiteVersionRecord, Error>) { self.result = result }
        func generate(_ draft: WebsiteDraft, project: WebsiteProject,
                      progress: @escaping @MainActor (WebsiteRenderProgress) -> Void) async throws -> WebsiteVersionRecord {
            calls += 1
            progress(.rendering(width: 1440))
            return try result.get()
        }
    }

    private struct FakeExporter: WebsiteExporting {
        func export(_ version: WebsiteVersionRecord, _ project: WebsiteProject) throws -> WebsiteExportRecord {
            throw WebsiteError("有 1 项检查未通过")
        }
    }

    private func project(writable: Bool = true) throws -> WebsiteProject {
        let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let temp = package.appendingPathComponent(".build/wc00b-tmp/\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: temp) }
        let folder = try ProjectFolder.create(at: temp.appendingPathComponent("项目"), name: "网站模型")
        return WebsiteProject(id: folder.manifest.id, name: folder.manifest.name, root: folder.root, style: "green",
                              writable: writable)
    }

    private func model(_ given: FakePipeline? = nil) -> WebsiteCanvasModel {
        let pipeline = given ?? FakePipeline(.failure(WebsiteError("未调用")))
        let model = WebsiteCanvasModel(store: FileWebsiteStore(), pipeline: { pipeline }, exporter: FakeExporter(),
                                       ids: .sequential())
        model.saveDelay = .zero
        return model
    }

    func testEditUndoRedoAndSelection() throws {
        let model = model()
        model.open(try project())
        XCTAssertTrue(model.draft.blocks.isEmpty)
        XCTAssertEqual(model.style?.id, "green")

        XCTAssertTrue(model.apply(.insertBlock(preset: "hero-split", at: 0)))
        let block = try XCTUnwrap(model.draft.blocks.first)
        XCTAssertEqual(model.selection.block, block.id)
        XCTAssertTrue(model.apply(.addElement(block: block.id, kind: .button, at: nil)))
        let added = try XCTUnwrap(model.selection.element)
        XCTAssertEqual(model.selectedElement?.kind, .button)
        var layout = block.layout; layout.align = .center
        XCTAssertTrue(model.apply(.setLayout(block.id, layout)))
        XCTAssertEqual(model.selectedBlock?.layout.align, .center)

        model.undo()
        XCTAssertEqual(model.selectedBlock?.layout.align, .leading)
        model.undo()
        XCTAssertNil(model.selectedBlock?.elements.first { $0.id == added })
        XCTAssertNil(model.selection.element, "撤销后不存在的元素不再选中")
        XCTAssertEqual(model.selection.block, block.id)
        model.redo(); model.redo()
        XCTAssertEqual(model.selectedBlock?.layout.align, .center)
        XCTAssertFalse(model.canRedo)

        XCTAssertFalse(model.apply(.removeBlock("blk_missing")))
        XCTAssertNotNil(model.lastError)
        model.clearError()
    }

    func testUndoKeepsFortySteps() throws {
        let model = model()
        model.open(try project())
        model.apply(.insertBlock(preset: "text", at: 0))
        let id = try XCTUnwrap(model.draft.blocks.first?.id)
        for index in 0..<50 { model.apply(.renameBlock(id, name: "名称 \(index)")) }
        var steps = 0
        while model.canUndo { model.undo(); steps += 1 }
        XCTAssertEqual(steps, WebsiteLimits.undoSteps)
        XCTAssertEqual(model.draft.blocks.first?.name, "名称 9")
    }

    func testAutosaveAndReopen() async throws {
        let project = try project()
        let model = model()
        model.open(project)
        model.apply(.insertBlock(preset: "cta", at: 0))
        XCTAssertTrue(model.hasUnsavedChanges)
        for _ in 0..<50 where model.hasUnsavedChanges { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertFalse(model.hasUnsavedChanges)

        let reopened = self.model()
        reopened.open(project)
        XCTAssertEqual(reopened.draft.blocks.map(\.preset), ["cta"])
        XCTAssertFalse(reopened.canUndo)
    }

    func testReadOnlyRejectsEdits() throws {
        let model = model()
        model.open(try project(writable: false))
        XCTAssertFalse(model.canEdit)
        XCTAssertFalse(model.apply(.insertBlock(preset: "nav", at: 0)))
        XCTAssertEqual(model.lastError, "项目为只读，无法编辑网站。")
    }

    func testGenerateBlockedByIssuesThenRuns() async throws {
        let project = try project()
        let record = WebsiteVersionRecord(id: "v1-0000abcd", version: 1, runID: "0000abcd", createdAt: Date(), style: "green",
                                          blockCount: 1, widths: [1440, 375], checks: [], folder: "产出/网站/v1-0000abcd",
                                          snapshot: nil)
        let pipeline = FakePipeline(.success(record))
        let model = model(pipeline)
        model.open(project)
        model.apply(.insertBlock(preset: "text", at: 0))
        XCTAssertFalse(model.blockingIssues.isEmpty, "空白区块应有待补问题")
        await model.generate()
        XCTAssertEqual(pipeline.calls, 0)
        guard case .failed(let message) = model.renderState else { return XCTFail("应提示补全") }
        XCTAssertTrue(message.contains("需要补全"))

        let block = try XCTUnwrap(model.draft.blocks.first)
        for var element in block.elements {
            element.text = element.kind == .heading ? "关于活动" : "一天时间，看见团队这一年的设计。"
            model.apply(.updateElement(block: block.id, element))
        }
        XCTAssertTrue(model.blockingIssues.isEmpty, "\(model.blockingIssues)")
        await model.generate()
        XCTAssertEqual(pipeline.calls, 1)
        XCTAssertEqual(model.renderState, .finished("v1-0000abcd"))
        XCTAssertEqual(model.stage, .design)
    }

    func testExportFailureSurfacesError() throws {
        let model = model()
        model.open(try project())
        let record = WebsiteVersionRecord(id: "v1-0000abcd", version: 1, runID: "0000abcd", createdAt: Date(), style: "green",
                                          blockCount: 1, widths: [1440], checks: [], folder: "产出/网站/v1-0000abcd",
                                          snapshot: nil)
        XCTAssertNil(model.export(record))
        XCTAssertEqual(model.lastError, "请修正当前草稿并保存匹配的设计版本。")
        let store = FileWebsiteStore()
        let project = try XCTUnwrap(model.project)
        let slot = try store.reserveRender(project)
        let current = WebsiteVersionRecord(id: slot.finalURL.lastPathComponent, version: slot.version, runID: slot.runID,
                                           createdAt: Date(), style: "green", blockCount: 0, widths: [1440],
                                           checks: [], folder: slot.folder, snapshot: model.draft)
        _ = try store.commitRender(slot, record: current, project)
        model.reloadRecords()
        XCTAssertNil(model.export(try XCTUnwrap(model.currentVersion)))
        XCTAssertEqual(model.lastError, "有 1 项检查未通过")
    }

    func testRestoreVersionIsUndoable() throws {
        let project = try project()
        let store = FileWebsiteStore()
        let model = model()
        model.open(project)
        model.apply(.insertBlock(preset: "faq", at: 0))
        model.flushSave()
        let saved = model.draft

        let slot = try store.reserveRender(project)
        let record = WebsiteVersionRecord(id: slot.finalURL.lastPathComponent, version: slot.version, runID: slot.runID,
                                          createdAt: Date(), style: "green", blockCount: 1, widths: [1440, 375], checks: [],
                                          folder: slot.folder, snapshot: saved)
        _ = try store.commitRender(slot, record: record, project)
        model.reloadRecords()
        XCTAssertEqual(model.currentVersion?.version, 1)

        model.apply(.insertBlock(preset: "cta", at: 1))
        XCTAssertNil(model.currentVersion, "草稿改动后版本不再是当前版本")
        model.restore(record.id)
        XCTAssertEqual(model.draft.blocks.map(\.preset), ["faq"])
        XCTAssertEqual(model.currentVersion?.version, 1)
        model.undo()
        XCTAssertEqual(model.draft.blocks.map(\.preset), ["faq", "cta"])
    }

    func testAssetGroupsStayOutOfUndoHistory() throws {
        let project = try project()
        let folder = try ProjectFolder.open(project.root)
        let model = model()
        model.open(project)
        let image = try folder.assets.add(AssetDraft(payload: .data(Self.onePixelPNG), mime: "image/png", suggestedName: "图",
                                                     origin: .upload(filename: nil), mock: false))
        try folder.assets.setTags(id: image.record.id, ["网站分组:人物", "其它标签"])
        model.refreshImages()

        model.apply(.insertBlock(preset: "text", at: 0))
        XCTAssertTrue(model.renameAssetGroup("人物", to: "嘉宾"))
        XCTAssertEqual(model.draft.assetGroups, ["主视觉", "图标与标识", "嘉宾", "产品", "其它"])
        XCTAssertEqual(model.images.first?.groups, ["嘉宾"])
        XCTAssertEqual(Set(model.images.first?.record.tags ?? []), ["网站分组:嘉宾", "其它标签"])

        model.undo()
        XCTAssertTrue(model.draft.blocks.isEmpty, "撤销的是插入区块")
        XCTAssertEqual(model.draft.assetGroups, ["主视觉", "图标与标识", "嘉宾", "产品", "其它"], "分组不随撤销回退")
        XCTAssertFalse(model.canUndo)

        XCTAssertTrue(model.removeAssetGroup("嘉宾"))
        XCTAssertFalse(model.draft.assetGroups.contains("嘉宾"))
        XCTAssertEqual(model.images.first?.groups, [])
        XCTAssertTrue(model.addAssetGroup("场地"))
        XCTAssertEqual(model.draft.assetGroups.last, "场地")
        XCTAssertFalse(model.canUndo, "分组操作不进撤销历史")
    }

    private static let onePixelPNG = Data(base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!
}
