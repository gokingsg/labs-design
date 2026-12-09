import AppKit
import LabsGraphCore
import LabsProjectStore
import SwiftUI
import XCTest
@testable import LabsDesign

@MainActor
final class A4AssetsTests: XCTestCase {
    private static let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }

    @MainActor
    private struct Fixture {
        let root: URL
        let library: ProjectLibrary
        let model: CanvasPageModel
        let project: ProjectFolder
        let other: ProjectFolder

        var current: AssetDestination { .project(project.manifest.id) }
        var external: AssetDestination { .project(other.manifest.id) }
        var projectID: String { project.manifest.id }

        func addNode() throws -> GraphNode {
            let node = NodeCatalog.makeNode(definitionID: "io.image", position: .zero)
            XCTAssertTrue(model.apply(.addNodes([node])))
            return node
        }

        func save(_ draft: AssetDraft, to destination: AssetDestination) async throws -> AssetReference {
            let result = try await library.save(draft, to: destination)
            return AssetReference(destination: destination, assetID: result.record.id)
        }

        func pick(_ references: [AssetReference], for node: GraphNode) async throws {
            try await CanvasBodyAssetPicker.apply(references, to: node.id, model: model, session: model.session)
        }

        func records(_ destination: AssetDestination) async throws -> [AssetRecord] {
            let collection = try library.collection(destination)
            return try await Task.detached { try collection.records() }.value
        }

        func params(_ node: GraphNode) throws -> [String: JSONValue] {
            try XCTUnwrap(model.document.nodes.first { $0.id == node.id }?.data.params)
        }
    }

    private func setupFixture(assigned: Bool = true) throws -> Fixture {
        let root = CanvasDataDirectory.testScratch.appendingPathComponent("a4-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        let library = ProjectLibrary(locations: .scratch(root))
        let project = try library.create(name: "品牌开放日", at: root.appendingPathComponent("brand"), id: "brand")
        let other = try library.create(name: "年会主视觉", at: root.appendingPathComponent("event"), id: "event")
        let model = CanvasPageModel(dataDirectory: root)
        model.attach(library: library)
        if assigned { model.switchProject(project.manifest.id) }
        return Fixture(root: root, library: library, model: model, project: project, other: other)
    }

    private func draft(_ image: String = "Cloud.Outdoor.Scenary.Front_1.00.png", title: String = "云朵",
                       origin: AssetOrigin = .upload(filename: nil), mock: Bool = false) -> AssetDraft {
        let folder = Self.repo.appendingPathComponent("apps/macos/Sources/LabsGraphRunner/Resources/styles/png/Outdoor")
        return AssetDraft(payload: .file(folder.appendingPathComponent(image)), mime: "image/png",
                          suggestedName: title, origin: origin, mock: mock)
    }

    func testSaveFlowSupportsAllDestinationsAndDeduplication() async throws {
        let f = try setupFixture()
        let draft = draft(origin: .canvasRun(projectID: f.projectID, workflow: f.model.workflowName, runID: "run", nodeID: "m1"), mock: true)
        let build: @Sendable () -> AssetDraft = {
            XCTAssertFalse(Thread.isMainThread, "组装草稿不能阻塞主线程")
            return draft
        }
        let current = try await LibrarySaveFlow.save(build, to: f.current, library: f.library)
        XCTAssertEqual(current, "已保存到「品牌开放日」的素材")
        let duplicate = try await LibrarySaveFlow.save(build, to: f.current, library: f.library)
        XCTAssertEqual(duplicate, "已在「品牌开放日」的素材中")
        let common = try await LibrarySaveFlow.save(build, to: .library, library: f.library)
        XCTAssertEqual(common, "已保存到公共素材库")
        let duplicateCommon = try await LibrarySaveFlow.save(build, to: .library, library: f.library)
        XCTAssertEqual(duplicateCommon, "已在公共素材库中")
        let other = try await LibrarySaveFlow.save(build, to: f.external, library: f.library)
        XCTAssertEqual(other, "已保存到「年会主视觉」的素材")
        for destination in [f.current, f.external, .library] {
            let records = try await f.records(destination)
            XCTAssertEqual(records.count, 1)
            XCTAssertEqual(records.first?.origin, draft.origin)
            XCTAssertEqual(records.first?.mock, true)
            XCTAssertTrue(try XCTUnwrap(records.first).path.hasPrefix(AssetFolder.picked.rawValue + "/"))
        }
    }

    func testSavingToMissingOrUnboundProjectNeverFallsBackToPublicLibrary() async throws {
        let f = try setupFixture()
        try FileManager.default.removeItem(at: f.other.root)
        f.library.reload()
        let draft = draft()
        for id in [f.other.manifest.id, "unbound"] {
            let destination = AssetDestination.project(id)
            do {
                _ = try await LibrarySaveFlow.save({ draft }, to: destination, library: f.library)
                XCTFail("不应保存到不可用项目")
            } catch let error as ProjectStoreError {
                XCTAssertEqual(error.code, .missingFolder)
                XCTAssertThrowsError(try f.library.folder(id)) { XCTAssertEqual($0.localizedDescription, error.localizedDescription) }
            }
        }
        let records = try await f.records(.library)
        XCTAssertTrue(records.isEmpty)
    }

    func testCurrentListingIgnoresTrashAndNonImagesAndCanFillNode() async throws {
        let f = try setupFixture()
        let local = try await f.save(draft(), to: f.current)
        let trash = try await f.save(draft("Moon.Outdoor.Scenary.Front_1.00.png", title: "月亮"), to: f.current)
        try f.project.assets.trash(id: trash.assetID)
        _ = try await f.save(.init(payload: .data(Data("{}".utf8)), mime: "application/json", suggestedName: "参数", origin: .upload(filename: nil), mock: false), to: f.current)
        let listing = try await AssetPickerFlow.load(f.current, into: f.projectID, library: f.library)
        XCTAssertEqual(listing.records.map(\.id), [local.assetID])
        XCTAssertTrue(AssetPickerSource.upload.matches(try XCTUnwrap(listing.records.first).origin))
        XCTAssertFalse(AssetPickerSource.run.matches(try XCTUnwrap(listing.records.first).origin))
        let node = try f.addNode()
        try await f.pick([local], for: node)
        let value = try XCTUnwrap(try f.params(node)["images"]?.arrayValue?.first?.stringValue)
        XCTAssertEqual(value, local.string)
        XCTAssertEqual(try f.params(node)["value"], .null)
    }

    func testReferencesFromOtherProjectAndPublicLibraryAreCopiedBeforeUse() async throws {
        let f = try setupFixture()
        let other = try await f.save(draft(mock: true), to: f.external)
        let common = try await f.save(draft("Moon.Outdoor.Scenary.Front_1.00.png", title: "月亮"), to: .library)
        let node = try f.addNode()
        try await f.pick([other, common], for: node)
        let copies = try await f.records(f.current)
        XCTAssertEqual(copies.count, 2)
        let otherCopy = try XCTUnwrap(copies.first { $0.name == "云朵" })
        XCTAssertEqual(otherCopy.origin, .reference(projectID: f.other.manifest.id, projectName: "年会主视觉", assetID: other.assetID))
        XCTAssertTrue(otherCopy.mock)
        let commonCopy = try XCTUnwrap(copies.first { $0.name == "月亮" })
        XCTAssertEqual(commonCopy.origin, .reference(projectID: nil, projectName: nil, assetID: common.assetID))
        XCTAssertFalse(commonCopy.mock)
        XCTAssertTrue(copies.allSatisfy { $0.path.hasPrefix(AssetFolder.linked.rawValue + "/") })
        // 删除来源后仍可读取本项目副本，而且节点中两张图按选择顺序写入。
        try f.other.assets.trash(id: other.assetID)
        try f.library.collection(.library).trash(id: common.assetID)
        let references = [otherCopy, commonCopy].map { AssetReference(destination: f.current, assetID: $0.id) }
        let picks = try await AssetPickerFlow.materialize(references, into: f.projectID, existingCount: 0, library: f.library)
        XCTAssertEqual(picks.map(\.reference), references)
        let local = try await Task.detached { try picks.map { try $0.dataURL() } }.value
        XCTAssertEqual(try f.params(node)["images"]?.arrayValue, references.map { .string($0.string) })
        XCTAssertTrue(local.allSatisfy { $0.hasPrefix("data:image/png;base64,") })
    }

    func testSixImageLimitWithLegacyValueAndLiveNodeValidation() async throws {
        let f = try setupFixture()
        let node = try f.addNode()
        let one = "data:image/png;base64,AA=="
        f.model.updateParams(node.id, patch: ["value": .object(["url": .string(one)])])
        try CanvasBodyAssetPicker.apply(Array(repeating: one, count: 5), to: node.id, model: f.model)
        XCTAssertEqual(try f.params(node)["images"]?.arrayValue?.count, 6)
        XCTAssertThrowsError(try CanvasBodyAssetPicker.apply(one, to: node.id, model: f.model))
        XCTAssertEqual(try f.params(node)["images"]?.arrayValue?.count, 6)
        let common = try await f.save(draft(), to: .library)
        do {
            try await f.pick([common], for: node)
            XCTFail("没有剩余容量时，不能复制公共素材")
        } catch { XCTAssertTrue(error.localizedDescription.contains("最多使用 6 张图")) }
        let copies = try await f.records(f.current)
        XCTAssertTrue(copies.isEmpty)
    }

    func testUnassignedCanvasUsesOnlyPublicLibrary() async throws {
        let f = try setupFixture(assigned: false)
        let outside = try await f.save(draft(), to: f.external)
        let common = try await f.save(draft(), to: .library)
        let node = try f.addNode()
        XCTAssertNil(f.model.projectID)
        let listing = try await AssetPickerFlow.load(.library, into: nil, library: f.library)
        XCTAssertEqual(listing.records.map(\.id), [common.assetID])
        do {
            try await f.pick([outside], for: node)
            XCTFail("未归属画布不应从其他项目选择")
        } catch { XCTAssertEqual(error.localizedDescription, "请先在画布工具栏选择一个项目") }
        try await f.pick([common], for: node)
        XCTAssertEqual(try f.params(node)["images"]?.arrayValue?.count, 1)
        let unchanged = try await f.records(.library)
        XCTAssertEqual(unchanged.map(\.id), [common.assetID])
    }

    func testMissingCurrentFolderKeepsOriginalErrorOnAllTabs() async throws {
        let f = try setupFixture()
        try FileManager.default.removeItem(at: f.project.root)
        f.library.reload()
        let original: String
        do { _ = try f.library.folder(f.projectID); return XCTFail("应报告当前项目文件夹缺失") }
        catch { original = error.localizedDescription }
        for destination in [f.current, f.external, .library] {
            do { _ = try await AssetPickerFlow.load(destination, into: f.projectID, library: f.library); XCTFail("应进入文件夹错误态") }
            catch {
                XCTAssertTrue(error is AssetPickerFlow.ProjectFolderIssue)
                XCTAssertEqual(error.localizedDescription, original)
            }
        }
    }

    func testArchiveDraftUsesOriginalFileNameFallbackAndRunMetadata() async throws {
        let f = try setupFixture(assigned: false)
        let (history, entry) = try makeArchive(f)
        let context = CanvasAssetSaveContext(library: f.library, projectID: nil, workflow: f.model.workflowName, nodeID: "m1", mock: true)
        let button = context.button(history: history, runID: entry.id, filename: "cand-1.png", title: nil) { _ in }
        XCTAssertEqual(button.defaultDestination, .library)
        let message = try await LibrarySaveFlow.save(button.draft, to: button.defaultDestination, library: f.library)
        XCTAssertEqual(message, "已保存到公共素材库")
        let records = try await f.records(.library)
        let record = try XCTUnwrap(records.first)
        XCTAssertEqual(record.name, "cand-1")
        XCTAssertEqual(record.mime, "image/png")
        XCTAssertEqual(record.origin, .canvasRun(projectID: "unassigned", workflow: f.model.workflowName, runID: entry.id, nodeID: "m1"))
        XCTAssertTrue(record.mock)
    }

    func testOffscreenSaveControlsInPreviewAndHistory() async throws {
        let f = try setupFixture()
        let (history, entry) = try makeArchive(f)
        let context = CanvasAssetSaveContext(library: f.library, projectID: f.projectID, workflow: f.model.workflowName, nodeID: "m1", mock: true,
                                             titles: CanvasAssetSaveContext.candidateTitles(entry.item))
        let selection = CanvasBodyLightbox.Selection(images: CanvasBodyResult(entry.item).candidates, index: 0, label: "模拟", plan: nil,
                                                     exports: [.init(id: entry.id, filename: "cand-1.png")], assetSaveContext: context)
        let preview = CanvasBodyLightbox(selection: selection, history: history)
        try await capture(preview, name: "01-结果预览", expectSaveControl: true)
        let dialog = CanvasBodyHistoryDialog(model: f.model, initialListing: .init(entries: [entry]))
        // 2026-12-09 起按用户要求：运行历史列表不再直接显示导出/保存，只在预览窗口（上面的 01）里提供。
        try await capture(dialog, name: "02-运行历史", expectSaveControl: false)
    }

    func testOffscreenPickerTabsAndMissingFolder() async throws {
        let f = try setupFixture()
        let current = try await f.save(draft(title: "云层轮廓", origin: .canvasRun(projectID: f.projectID, workflow: "M1", runID: "run", nodeID: "m1"), mock: true), to: f.current)
        _ = try await f.save(draft("Moon.Outdoor.Scenary.Front_1.00.png", title: "月亮"), to: f.current)
        let outside = try await f.save(draft("Bicycle.Outdoor.Transport.Side90_1.00.png", title: "展区自行车", mock: true), to: f.external)
        let common = try await f.save(draft("Beach umbrella.Outdoor.Scenary.Front_1.00.png", title: "户外遮阳伞", mock: true), to: .library)
        for (tab, reference, name) in [
            (AssetPickerSheet.Tab.current, current, "03-本项目素材"),
            (.other, outside, "04-其他项目"),
            (.library, common, "05-公共素材库")
        ] {
            let sheet = AssetPickerSheet(library: f.library, projectID: f.projectID, existingCount: 2, initialTab: tab,
                                         initialOtherProjectID: f.other.manifest.id, initialSelection: [reference]) { _ in }
            try await capture(sheet, name: name)
        }
        try FileManager.default.removeItem(at: f.project.root)
        f.library.reload()
        let sheet = CanvasBodyAssetPicker(model: f.model, id: try f.addNode().id)
        try await capture(sheet, name: "06-当前项目文件夹缺失")
    }

    private func makeArchive(_ f: Fixture) throws -> (URL, CanvasBodyHistoryEntry) {
        let history = f.model.runs.environment.historyDirectory
        let id = "a4-run"
        let folder = history.appendingPathComponent(id, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard case let .file(image) = draft().payload else { throw CanvasFileError("缺少测试素材") }
        try FileManager.default.copyItem(at: image, to: folder.appendingPathComponent("cand-1.png"))
        let meta: JSONValue = ["id": .string(id), "kind": "m1", "at": "2026-12-09T12:20:00Z", "mock": true,
                               "title": "品牌主视觉试跑", "candidates": [["file": "cand-1.png", "title": "云层轮廓"]]]
        try JSONEncoder().encode(meta).write(to: folder.appendingPathComponent("meta.json"))
        let entry = CanvasBodyHistoryArchive.read(id: id, history: history, knownMock: nil)
        XCTAssertTrue(entry.problems.isEmpty, entry.problems.joined(separator: "\n"))
        return (history, entry)
    }

    private func capture(_ view: some View, name: String, expectSaveControl: Bool = false) async throws {
        var mountedTitle: String?
        let root = view.environment(\.colorScheme, .light).environment(\.locale, Locale(identifier: "zh_CN"))
            .onPreferenceChange(LibrarySaveControlTitle.self) { mountedTitle = $0 }
        let host = NSHostingView(rootView: root)
        let size = CGSize(width: Labs.sheetWidth, height: Labs.settingsHeight)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        if expectSaveControl {
            for _ in 0..<50 where mountedTitle == nil {
                try await Task.sleep(for: .milliseconds(30))
                host.layoutSubtreeIfNeeded()
            }
        }
        // 让后台缩略图任务完成，且先实际离屏绘制，再检查视图树。
        try await Task.sleep(for: .milliseconds(400))
        host.layoutSubtreeIfNeeded()
        let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        if expectSaveControl { XCTAssertEqual(mountedTitle, "保存到素材库", "\(name) 没有挂载保存按钮") }
        else { XCTAssertNil(mountedTitle, "\(name) 不应直接显示保存按钮") }
        XCTAssertEqual(image.size.width, size.width)
        if ProcessInfo.processInfo.environment["LABS_A4_EVIDENCE"] == "1" {
            let folder = Self.repo.appendingPathComponent("docs/evidence/A4", isDirectory: true)
            let png = try XCTUnwrap(image.representation(using: .png, properties: [:]))
            try png.write(to: folder.appendingPathComponent(name + ".png"), options: .atomic)
        }
    }
}
