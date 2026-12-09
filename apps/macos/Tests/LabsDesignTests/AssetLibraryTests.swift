import AppKit
import ImageIO
import LabsProjectStore
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import LabsDesign

@MainActor
final class AssetLibraryTests: XCTestCase {
    private var root: URL!
    private var library: ProjectLibrary!
    private static let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }

    override func setUp() async throws {
        root = CanvasDataDirectory.testScratch.appendingPathComponent("a5-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        library = ProjectLibrary(locations: .scratch(root))
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: root) }

    @discardableResult
    private func store(_ name: String, to destination: AssetDestination, origin: AssetOrigin, side: Int = 4,
                       mock: Bool = false) async throws -> AssetRecord {
        try await library.save(.init(payload: .data(ProjectLibraryTests.png(side)), mime: "image/png", suggestedName: name,
                                     origin: origin, mock: mock), to: destination).record
    }

    func testOverviewProjectScopeKindOriginAndSearch() async throws {
        let a = try library.create(name: "年会主视觉").manifest.id
        let b = try library.create(name: "专题发布").manifest.id
        let run = AssetOrigin.canvasRun(projectID: a, workflow: "海报", runID: "r1", nodeID: "m1")
        let first = try await store("Azure 海报", to: .project(a), origin: run, mock: true)
        let second = try await store("外部参考", to: .project(b), origin: .legacyImport(source: "旧工作区", legacyID: "01"))
        let third = try await store("品牌标志", to: .library, origin: .upload(filename: "品牌标志.png"))
        let other = try await library.save(.init(payload: .data(Data("{}".utf8)), mime: "application/json", suggestedName: "配套文档",
                                                origin: .upload(filename: "配套文档.json"), mock: false), to: .library).record
        let snapshot = await AssetLibraryAccess.load(library)
        let byID = Dictionary(uniqueKeysWithValues: snapshot.entries.map { ($0.record.id, $0.owner.name) })
        XCTAssertEqual(byID, [first.id: "年会主视觉", second.id: "专题发布", third.id: "公共素材库", other.id: "公共素材库"])
        XCTAssertEqual(snapshot.activeCount, 4)
        XCTAssertEqual(snapshot.projectCount, 2)
        func filter(_ scope: AssetLibraryScope = .all, _ kind: AssetLibraryKind = .all,
                    _ origin: AssetLibraryOrigin = .all, _ query: String = "") -> Set<String> {
            Set(snapshot.filtered(scope: scope, kind: kind, origin: origin, search: query).map(\.record.id))
        }
        let model = AppModel()
        model.assetScope = .project(a)
        let initialScope = AssetLibraryScope(destination: model.assetScope)
        XCTAssertEqual(filter(initialScope), [first.id])
        XCTAssertEqual(filter(.collection(.library), .other), [other.id])
        XCTAssertEqual(filter(.all, .image), [first.id, second.id, third.id])
        XCTAssertEqual(filter(.all, .all, .migration), [second.id])
        XCTAssertEqual(filter(.all, .all, .upload), [third.id, other.id])
        XCTAssertEqual(filter(.all, .image, .run, "  aZURE "), [first.id])
        XCTAssertEqual(filter(.all, .all, .all, "专题"), [second.id])
        XCTAssertTrue(filter(.trash).isEmpty)
        XCTAssertEqual(snapshot.entries.first { $0.record.id == first.id }?.title, "Azure 海报", "不再区分模拟（2026-12-09）")
        XCTAssertEqual(AssetLibraryAccess.importDestination(for: initialScope, in: library), .project(a))
        XCTAssertEqual(AssetLibraryAccess.importDestination(for: .all, in: library), .library)
        XCTAssertEqual(AssetLibraryAccess.importDestination(for: .trash, in: library), .library)
    }

    func testSelectionToggleRangeAndPruning() {
        let ids: [AssetReference] = (0..<5).map { .init(destination: .library, assetID: "\($0)") }
        var selection = AssetLibrarySelection()
        selection.select(ids[1], ordered: ids, command: false, shift: false)
        selection.select(ids[3], ordered: ids, command: false, shift: true)
        XCTAssertEqual(selection.ids, Set(ids[1...3]))
        selection.select(ids[2], ordered: ids, command: true, shift: false)
        XCTAssertEqual(selection.ids, [ids[1], ids[3]])
        selection.select(ids[4], ordered: ids, command: true, shift: true)
        XCTAssertEqual(selection.ids, Set(ids[1...4]))
        selection.retain([ids[0], ids[3]])
        XCTAssertEqual(selection.ids, [ids[3]])
        XCTAssertNil(selection.anchor)
    }

    func testMixedImportAndDroppedFiles() async throws {
        let id = try library.create(name: "导入").manifest.id
        let good = root.appendingPathComponent("参考图.PNG")
        let bad = root.appendingPathComponent("不支持.txt")
        let huge = root.appendingPathComponent("超限.png")
        try ProjectLibraryTests.png().write(to: good)
        try Data("文本".utf8).write(to: bad)
        try Data(count: 15_000_001).write(to: huge)
        let urls = [good, good, bad, huge]
        let report = await AssetLibraryAccess.importFiles(urls, to: .project(id), in: library)
        XCTAssertEqual(report.summary, "已导入 1 个，1 个已存在，2 个失败")
        XCTAssertTrue(report.failures[0].contains("不支持"))
        XCTAssertTrue(report.failures[1].contains("超过上限"))
        let record = try XCTUnwrap(library.collection(.project(id)).records().first)
        XCTAssertEqual(record.origin, .upload(filename: "参考图.PNG"))
        XCTAssertEqual(record.name, "参考图")
        XCTAssertFalse(record.mock)
        XCTAssertTrue(FileManager.default.fileExists(atPath: good.path), "导入只复制，不移动原文件")

        let providers = urls.map { url in
            let provider = NSItemProvider()
            provider.registerDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier, visibility: .all) { completion in
                completion(url.dataRepresentation, nil)
                return nil
            }
            return provider
        }
        let dropped = await AssetLibraryDroppedFiles(providers + [NSItemProvider()]).importFiles(to: .library, in: library)
        XCTAssertEqual(dropped.added, report.added)
        XCTAssertEqual(dropped.duplicates, report.duplicates)
        XCTAssertEqual(dropped.failures, report.failures + ["无法读取拖入的文件位置。"])
        XCTAssertEqual(try library.collection(.library).records().first?.sha256, record.sha256)
    }

    func testEditReferencesCopyTrashRestoreAndPurge() async throws {
        let a = try library.create(name: "来源项目")
        let b = try library.create(name: "目标项目")
        let source = AssetDestination.project(a.manifest.id), target = AssetDestination.project(b.manifest.id)
        let record = try await store("初稿", to: source, origin: .upload(filename: "初稿.png"), mock: true)
        let ref = AssetReference(destination: source, assetID: record.id)
        try a.writeWorkflow("主流程", data: JSONEncoder().encode(["image": ref.string]))
        var snapshot = await AssetLibraryAccess.load(library)
        let oldEntry = try XCTUnwrap(snapshot.entries.first)
        XCTAssertEqual(try oldEntry.workflows(), ["主流程"])
        let revision = library.assetRevision
        try await AssetLibraryAccess.change(oldEntry, .metadata(name: "改名后", tags: ["品牌", "主视觉"]), in: library)
        XCTAssertGreaterThan(library.assetRevision, revision)
        snapshot = await AssetLibraryAccess.load(library)
        let entry = try XCTUnwrap(snapshot.filtered(scope: .all, kind: .all, origin: .all, search: "品牌").first)
        XCTAssertEqual(entry.record.name, "改名后")
        XCTAssertEqual(entry.record.tags, ["品牌", "主视觉"])
        for destination in [target, .library] {
            let copied = try await AssetLibraryAccess.copy(entry, to: destination, in: library)
            XCTAssertEqual(copied.record.origin, .reference(projectID: a.manifest.id, projectName: "来源项目", assetID: record.id))
            XCTAssertEqual(copied.record.sha256, record.sha256)
            XCTAssertTrue(copied.record.mock)
            XCTAssertFalse(copied.alreadyExisted)
            let duplicate = try await AssetLibraryAccess.copy(entry, to: destination, in: library)
            XCTAssertTrue(duplicate.alreadyExisted)
        }
        try await AssetLibraryAccess.change(entry, .trash, in: library)
        snapshot = await AssetLibraryAccess.load(library)
        XCTAssertEqual(snapshot.activeCount, 2)
        let trash = try XCTUnwrap(snapshot.filtered(scope: .trash, kind: .all, origin: .all, search: "").first)
        XCTAssertEqual(trash.id, ref)
        try await AssetLibraryAccess.change(trash, .restore, in: library)
        XCTAssertNotNil(try a.assets.record(id: record.id))
        XCTAssertNil(try a.assets.record(id: record.id)?.trashedAt)
        let now = Date()
        try a.assets.trash(id: record.id, now: now.addingTimeInterval(-31 * 86_400))
        let recent = try await store("仍可恢复", to: source, origin: .upload(filename: nil), side: 5)
        try a.assets.trash(id: recent.id, now: now)
        let count = try await AssetLibraryAccess.purge(entry.owner, before: now.addingTimeInterval(-30 * 86_400), in: library)
        XCTAssertEqual(count, 1)
        XCTAssertNil(try a.assets.record(id: record.id))
        XCTAssertNotNil(try a.assets.record(id: recent.id)?.trashedAt)
        XCTAssertEqual(try b.assets.records().first?.sha256, record.sha256, "原项目删除后副本仍独立存在")

        let publicRecord = try await store("公共图片", to: .library, origin: .upload(filename: "公共图片.png"), side: 6)
        snapshot = await AssetLibraryAccess.load(library)
        let publicEntry = try XCTUnwrap(snapshot.entries.first { $0.record.id == publicRecord.id })
        let fromPublic = try await AssetLibraryAccess.copy(publicEntry, to: target, in: library)
        XCTAssertEqual(fromPublic.record.origin, .reference(projectID: nil, projectName: nil, assetID: publicRecord.id))
        snapshot = await AssetLibraryAccess.load(library)
        let references = snapshot.filtered(scope: .all, kind: .image, origin: .reference, search: "")
        XCTAssertEqual(references.count, 3)
    }

    func testReadOnlyAndMissingFolderCanBeSelectedButNotWritten() async throws {
        let ro = try library.create(name: "新版本项目")
        let roDestination = AssetDestination.project(ro.manifest.id)
        let record = try await store("参考", to: roDestination, origin: .upload(filename: nil))
        try ro.updateManifest { $0.formatVersion += 1 }
        try library.open(folder: ro.root)
        let removed = try library.create(name: "外接盘项目")
        try FileManager.default.removeItem(at: removed.root)
        library.reload()
        let roItem = try XCTUnwrap(library.items.first { $0.id == ro.manifest.id })
        let missing = try XCTUnwrap(library.items.first { $0.id == removed.manifest.id })
        XCTAssertEqual(AssetLibraryAccess.status(roItem)?.label, "只读")
        XCTAssertEqual(AssetLibraryAccess.status(missing)?.label, "找不到文件夹")
        XCTAssertFalse(AssetLibraryAccess.canWrite(roDestination, in: library))
        XCTAssertFalse(AssetLibraryAccess.canWrite(.project(missing.id), in: library))
        let snapshot = await AssetLibraryAccess.load(library)
        XCTAssertTrue(snapshot.errors.isEmpty, "缺失项目不尝试读取登记表")
        let entry = try XCTUnwrap(snapshot.entries.first)
        XCTAssertEqual(entry.record.id, record.id)
        XCTAssertFalse(entry.owner.canWrite)
        do {
            try await AssetLibraryAccess.change(entry, .trash, in: library)
            XCTFail("只读素材不能移入废纸篓")
        } catch { XCTAssertEqual((error as? ProjectStoreError)?.code, .locked) }
    }

    func testPageSnapshots() async throws {
        let app = AppModel()
        app.route = .assets
        let projectA = try library.create(name: "年会主视觉")
        let projectB = try library.create(name: "品牌更新")
        let a = projectA.manifest.id, b = projectB.manifest.id
        let avatars = Self.repo.appendingPathComponent("apps/macos/Sources/LabsGraphRunner/Resources/illustrations/avatars")
        @discardableResult
        func saveArtwork(_ file: String, _ name: String, _ target: AssetDestination, _ origin: AssetOrigin,
                         mock: Bool = false) async throws -> AssetSaveResult {
            try await library.save(.init(payload: .file(avatars.appendingPathComponent(file)), mime: "image/png", suggestedName: name,
                                         origin: origin, mock: mock), to: target)
        }
        let run = AssetOrigin.canvasRun(projectID: a, workflow: "海报探索", runID: "run-a5", nodeID: "m1")
        let featured = try await saveArtwork("1.avatar_Robert.png", "人物肖像 · 方案一", .project(a), run, mock: true)
        let ref = AssetReference(destination: .project(a), assetID: featured.record.id)
        try projectA.assets.setTags(id: ref.assetID, ["人物", "海报"])
        try projectA.writeWorkflow("海报延展", data: JSONEncoder().encode(["reference": ref.string]))
        try await saveArtwork("5.avatar_William.png", "提案插画", .project(b), .legacyImport(source: "旧工作区", legacyID: "brand"))
        try await saveArtwork("7.avatar_ Anna.png", "人物参考", .library, .upload(filename: "人物参考.png"))
        try await saveArtwork("8.avatar_Aisha.png", "品牌人物", .project(b), .upload(filename: "品牌人物.png"))
        try await saveArtwork("9.avatar_Cora.png", "插画参考", .library, .upload(filename: "插画参考.png"))
        let expired = try await saveArtwork("4.avatar_Charles.png", "过期稿件", .project(b), .upload(filename: "稿件.png"))
        try projectB.assets.trash(id: expired.record.id, now: Date().addingTimeInterval(-31 * 86_400))
        let removed = try library.create(name: "外接盘项目")
        try FileManager.default.removeItem(at: removed.root)
        library.reload()

        try await render("01-全部", page: AssetsPage(), app: app, library: library)
        try await render("02-详情", page: AssetsPage(selection: .init(ids: [ref], anchor: ref)), app: app, library: library)
        let trashRef = AssetReference(destination: .project(b), assetID: expired.record.id)
        try await render("03-废纸篓", page: AssetsPage(selection: .init(ids: [trashRef], anchor: trashRef), showsTrash: true), app: app, library: library)
        let empty = ProjectLibrary(locations: .scratch(root.appendingPathComponent("empty", isDirectory: true)))
        try await render("04-空态", page: AssetsPage(), app: app, library: empty)
        app.assetScope = .project(removed.manifest.id)
        try await render("05-找不到文件夹", page: AssetsPage(), app: app, library: library)
        try projectA.updateManifest { $0.formatVersion += 1 }
        try library.open(folder: projectA.root)
        app.assetScope = .project(a)
        try await render("06-只读", page: AssetsPage(selection: .init(ids: [ref], anchor: ref)), app: app, library: library)
    }

    private func render(_ name: String, page: AssetsPage, app: AppModel, library: ProjectLibrary) async throws {
        let size = CGSize(width: 1440, height: 960)
        let view = HStack(spacing: 0) {
            SidebarView()
            Rectangle().fill(Labs.hairline).frame(width: Labs.hairlineWidth)
            page
        }
        .environmentObject(WorkspaceStore(projects: []))
        .environmentObject(app).environmentObject(library)
        .environment(\.colorScheme, .light).environment(\.locale, Locale(identifier: "zh_CN"))
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        for _ in 0..<5 {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
        }
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        XCTAssertEqual(bitmap.size, size)
        if ProcessInfo.processInfo.environment["LABS_A5_SNAPSHOTS"] == "1" {
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: Self.repo.appendingPathComponent("docs/evidence/A5/\(name).png"), options: .atomic)
        }
    }
}
