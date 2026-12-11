import AppKit
import LabsProjectStore
import LabsWebCapture
import LabsWebsiteCore
import UniformTypeIdentifiers
import XCTest
@testable import LabsDesign

@MainActor
final class WC06ArchiveTests: XCTestCase {
    func testImportDeduplicatesAndArchivesWithoutDiscardingExistingTags() throws {
        let fixture = try WC06Fixture()
        defer { fixture.clean() }
        let archive = WebsiteAssetArchive(project: fixture.project, enabled: true)
        let file = try fixture.image("展览", seed: 84)
        let first = try archive.importFile(file, group: "主视觉")
        XCTAssertEqual(first.origin, .upload(filename: "展览.png"))
        XCTAssertFalse(first.mock)
        XCTAssertEqual(first.tags, ["网站分组:主视觉"])
        try fixture.folder.assets.setTags(id: first.id, ["外部标签", "网站分组:主视觉"])
        let duplicate = fixture.directory.appendingPathComponent("副本.png")
        try FileManager.default.copyItem(at: file, to: duplicate)
        let second = try archive.importFile(duplicate, group: "产品")
        XCTAssertEqual(second.id, first.id)
        XCTAssertEqual(second.tags, ["外部标签", "网站分组:主视觉", "网站分组:产品"])
        XCTAssertEqual(try fixture.folder.assets.records().count, 1)
        fixture.model.refreshImages()
        XCTAssertEqual(fixture.model.images.map(\.id), [first.id])
        XCTAssertThrowsError(try archive.importFile(fixture.directory, group: "其它"))
    }

    func testGroupFiltersIncludeElementAndItemReferencesAndMoveOnlyChangesWebsiteTags() throws {
        let fixture = try WC06Fixture()
        defer { fixture.clean() }
        let archive = WebsiteAssetArchive(project: fixture.project, enabled: true)
        let a = try archive.importFile(fixture.image("画面", seed: 42), group: "主视觉")
        let b = try archive.importFile(fixture.image("插画", seed: 112), group: nil)
        let c = try archive.importFile(fixture.image("标签", seed: 186), group: "人物")
        try fixture.folder.assets.setTags(id: a.id, ["网站分组:主视觉", "评审", "网站分组:人物"])
        fixture.model.refreshImages()
        let images = fixture.model.images
        let refA = try XCTUnwrap(images.first { $0.id == a.id }).reference
        let refB = try XCTUnwrap(images.first { $0.id == b.id }).reference
        let draft = WebsiteDraft(blocks: [.init(id: "blk_00000001", preset: "gallery", name: "图集", layout: .init(), elements: [
            .init(id: "el_00000001", kind: .image, asset: refA),
            .init(id: "el_00000002", kind: .items, items: [.init(id: "itm_00000001", asset: refB), .init(id: "itm_00000002", asset: refA)]),
        ])])
        func ids(_ bucket: WebsiteAssetArchive.Bucket) -> Set<String> {
            Set(WebsiteAssetArchive.images(images, in: bucket, draft: draft).map(\.id))
        }
        XCTAssertEqual(ids(.group("人物")), [a.id, c.id])
        XCTAssertEqual(ids(.unfiled), [b.id])
        XCTAssertEqual(ids(.used), [a.id, b.id])
        try archive.move(id: a.id, to: "产品")
        XCTAssertEqual(try fixture.folder.assets.record(id: a.id)?.tags, ["评审", "网站分组:产品"])
        try archive.move(id: a.id, to: nil, removing: "产品")
        XCTAssertEqual(try fixture.folder.assets.record(id: a.id)?.tags, ["评审"])
    }

    func testGroupRenameAndDeleteWriteTagsBeforeDraftAndPreserveUndoHistory() throws {
        let observation = WC06GroupWrites()
        let fixture = try WC06Fixture(store: FileWebsiteStore { data, url in try observation.write(data, url) })
        defer { fixture.clean() }
        let archive = WebsiteAssetArchive(project: fixture.project, enabled: true)
        let record = try archive.importFile(fixture.image("测试", seed: 30), group: "主视觉")
        try fixture.folder.assets.setTags(id: record.id, ["评审", "网站分组:主视觉"])
        fixture.model.refreshImages()
        XCTAssertTrue(fixture.model.addAssetGroup("备选"))
        XCTAssertTrue(fixture.model.setAssetGroups(fixture.model.draft.assetGroups.reversed()))
        XCTAssertEqual(fixture.model.draft.assetGroups.first, "备选")
        XCTAssertFalse(fixture.model.canUndo)
        XCTAssertTrue(fixture.model.apply(.insertBlock(preset: "nav", at: 0)))
        XCTAssertTrue(fixture.model.renameAssetGroup("主视觉", to: "首屏"))
        XCTAssertEqual(fixture.model.images.first?.groups, ["首屏"])
        fixture.model.flushSave()
        XCTAssertTrue(fixture.model.removeAssetGroup("首屏"))
        fixture.model.flushSave()
        XCTAssertEqual(observation.observations(), [
            .init(groups: ["备选", "其它", "产品", "人物", "图标与标识", "首屏"], tags: ["评审", "网站分组:首屏"]),
            .init(groups: ["备选", "其它", "产品", "人物", "图标与标识"], tags: ["评审"]),
        ])
        fixture.model.undo()
        XCTAssertTrue(fixture.model.draft.blocks.isEmpty)
        XCTAssertFalse(fixture.model.canUndo)
        XCTAssertEqual(fixture.model.draft.assetGroups.first, "备选")
        XCTAssertFalse(fixture.model.draft.assetGroups.contains("首屏"))
        fixture.model.redo()
        XCTAssertEqual(fixture.model.draft.blocks.count, 1)
        XCTAssertEqual(try fixture.folder.assets.record(id: record.id)?.tags, ["评审"])
        XCTAssertNil(WebsiteAssetArchive.groupName(String(repeating: "名", count: 21)))
    }

    func testReadOnlyRefusesImportMoveAndGroupOperations() throws {
        let fixture = try WC06Fixture(writable: false)
        defer { fixture.clean() }
        let archive = WebsiteAssetArchive(project: fixture.project, enabled: false)
        let file = try fixture.image("只读", seed: 14)
        XCTAssertTrue(fixture.model.readOnly)
        XCTAssertThrowsError(try archive.importFile(file, group: "主视觉"))
        XCTAssertThrowsError(try archive.move(id: "ast_0000000000000000", to: "主视觉"))
        XCTAssertFalse(fixture.model.addAssetGroup("新增"))
        XCTAssertFalse(fixture.model.setAssetGroups([]))
        XCTAssertFalse(fixture.model.renameAssetGroup("主视觉", to: "其它"))
        XCTAssertFalse(fixture.model.removeAssetGroup("主视觉"))
        XCTAssertEqual(fixture.model.draft.assetGroups, WebsiteDraft.defaultAssetGroups)
        XCTAssertTrue(try fixture.folder.assets.records().isEmpty)
    }

    func testCaptureSaveUsesProjectScreenshotsWithCaptureOrigin() throws {
        let fixture = try WC06Fixture()
        defer { fixture.clean() }
        let capture = try fixture.capture()
        let root = fixture.project.root
        XCTAssertEqual(try FileCaptureStore().list(.project(root: root)), [capture])
        let reference = try WebsiteCaptureReference.load(capture, root: root)
        let archive = WebsiteAssetArchive(project: fixture.project, enabled: true)
        for viewport in CaptureViewport.allCases {
            let item = try XCTUnwrap(reference.screenshots[viewport])
            let record = try archive.saveCapture(item, group: "其它")
            XCTAssertEqual(record.origin, .capture(url: capture.url))
            XCTAssertTrue(record.mock)
            XCTAssertEqual(record.tags, ["网站分组:其它"])
        }
        fixture.model.refreshImages()
        XCTAssertEqual(fixture.model.images.count, 2)
    }
}

private final class WC06GroupWrites: @unchecked Sendable {
    struct Observation: Equatable { let groups: [String]; let tags: [String] }
    private let lock = NSLock()
    private var seen: [Observation] = []

    func write(_ data: Data, _ url: URL) throws {
        if url.lastPathComponent == "website.json" {
            let tags = try WebsiteJSON.decoder().decode([AssetRecord].self, from: Data(contentsOf:
                url.deletingLastPathComponent().appendingPathComponent("assets.json"))).first?.tags ?? []
            let draft = try WebsiteJSON.decoder().decode(WebsiteDraft.self, from: data)
            lock.withLock { seen.append(.init(groups: draft.assetGroups, tags: tags)) }
        }
        try data.write(to: url, options: .atomic)
    }

    func observations() -> [Observation] { lock.withLock { seen } }
}

@MainActor
final class WC06CatalogTests: XCTestCase {
    func testPresetClassificationAndSearch() {
        let sections = WebsiteDrawerCatalog.presets("")
        XCTAssertEqual(sections.map(\.title), BlockPresets.categories)
        XCTAssertEqual(sections.flatMap(\.entries).count, 15)
        XCTAssertEqual(WebsiteDrawerCatalog.presets(" 首屏 ").flatMap(\.entries).map(\.id), ["hero-center", "hero-split"])
        XCTAssertEqual(WebsiteDrawerCatalog.presets("GALLERY").flatMap(\.entries).map(\.id), ["gallery"])
        XCTAssertTrue(WebsiteDrawerCatalog.presets("不存在的模板").isEmpty)
    }

    func testStyleClassificationAndSearch() {
        let sections = WebsiteDrawerCatalog.styles("")
        XCTAssertEqual(sections.map(\.title), ["内置", "网页", "应用", "小程序"])
        XCTAssertEqual(sections.flatMap(\.entries).count, 53)
        XCTAssertEqual(WebsiteDrawerCatalog.styles("小程序").map(\.title), ["小程序"])
        XCTAssertTrue(WebsiteDrawerCatalog.styles(" noto sans sc ").flatMap(\.entries).contains { $0.id == "ant-design-web" })
        XCTAssertTrue(WebsiteDrawerCatalog.styles("不存在的风格").isEmpty)
    }

    func testPayloadProviderKeepsPlainTextAndOutlineDoesNotAcceptAssetType() async throws {
        let asset = "asset:p1/ast_0123456789abcdef"
        for (payload, type, expected) in [
            (WebsiteDragPayload.asset(asset), WebsiteDrawerDrag.asset, asset),
            (.preset("hero-split"), WebsiteDrawerDrag.preset, "labs-website-preset:hero-split"),
        ] {
            let provider = WebsiteDrawerDrag.provider(payload)
            let text = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: NSString.self) { value, _ in continuation.resume(returning: value as? String) }
            }
            XCTAssertEqual(text, expected)
            XCTAssertEqual(WebsiteDragPayload(expected), payload)
            XCTAssertTrue(provider.hasItemConformingToTypeIdentifier(type.identifier))
            if payload == .asset(asset) {
                XCTAssertFalse(provider.hasItemConformingToTypeIdentifier(WebsiteDrawerDrag.preset.identifier))
                XCTAssertFalse(provider.hasItemConformingToTypeIdentifier(WebsiteDrawerDrag.outline.identifier))
            }
        }
        XCTAssertEqual(WebsiteOutlinePanel.moveIndex(from: 0, gap: 3), 2)
        XCTAssertEqual(WebsiteOutlinePanel.moveIndex(from: 2, gap: 0), 0)
        XCTAssertEqual(WebsiteOutlinePanel.moveIndex(from: 2, gap: 3), 2)
    }
}
