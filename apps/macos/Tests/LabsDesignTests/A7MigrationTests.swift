import AppKit
import LabsProjectStore
import SwiftUI
import Vision
import XCTest
@testable import LabsDesign

@MainActor
final class A7MigrationTests: XCTestCase {
    private static let macos = (0..<3).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    private var root: URL!
    private let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgaDACAAE2ALPx0+9nAAAAAElFTkSuQmCC")!

    override func setUp() async throws {
        root = Self.macos.appendingPathComponent(".build/a7-tmp/ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: root) }

    func testBindingSheetAutomaticallyMigratesAndShowsResult() async throws {
        XCTAssertNil(LegacyMigrationSource.projectPagesLive)
        let fixture = try makeFixture(IDs: ["fixture-one"])
        let project = try XCTUnwrap(fixture.store.projects.first)
        let host = mount(NewProjectSheet(binding: project), using: fixture,
                         size: CGSize(width: Labs.sheetWidth, height: Labs.projectBindingSheetHeight))
        defer { host.orderOut(nil) }
        try await press("绑定", in: host)
        try await find("已迁入：画布 1 份、运行 1 次、产出 1 个文件、素材 1 个", in: host)
        try await find("查看迁入详情", in: host)
        try capture(host, as: "02-绑定后迁入完成")
        let folder = try fixture.library.folder(project.id)
        XCTAssertEqual(try folder.workflows().map(\.name), ["主视觉"])
        XCTAssertEqual(try folder.readRuns().count, 1)
        XCTAssertEqual(try folder.assets.records().map(\.mock), [true])
        XCTAssertEqual(fixture.store.projects.map(\.id), [project.id])
        try await press("查看", in: host)
        XCTAssertEqual(fixture.model.route, .project(project.id))
    }

    func testDetailShowsInventoryRetryAndLastMigration() async throws {
        let fixture = try makeFixture(IDs: ["fixture-one"])
        let id = try XCTUnwrap(fixture.store.projects.first?.id)
        let folder = try fixture.library.create(name: "年会主视觉（示例）", brief: "伪造的旧版数据，用于验证项目迁入。", id: id)
        let host = mount(ProjectDetailPage(projectID: id), using: fixture)
        defer { host.orderOut(nil) }
        try await find("旧版数据：可迁入 画布 1 份", in: host)
        try await find("迁入", in: host)
        try capture(host, as: "01-详情可迁入")
        try await press("迁入", in: host)
        try await find("已迁入：画布 1 份", in: host)
        try await find("上次迁入：", in: host)
        try await press("迁入", in: host)
        try await find("没有新增旧版数据。", in: host)
        XCTAssertEqual(try folder.workflows().count, 1)
        XCTAssertEqual(try folder.readRuns().count, 1)
    }

    func testBatchButtonBindsMultipleProjectsAndShowsSummary() async throws {
        let ids = ["fixture-one", "fixture-two"]
        let fixture = try makeFixture(IDs: ids)
        let parent = root.appendingPathComponent("伪造文档目录/已选父文件夹")
        let host = mount(ProjectsPage(chooseMigrationParent: { suggested in
            XCTAssertEqual(suggested, fixture.library.locations?.defaultParent)
            return parent
        }), using: fixture)
        defer { host.orderOut(nil) }
        try await press("迁入", in: host)
        try await find("全部迁入完成：成功 2 个，失败 0 个。", in: host)
        try capture(host, as: "03-全部迁入汇总")
        XCTAssertEqual(Set(fixture.store.projects.map(\.id)), Set(ids))
        XCTAssertEqual(fixture.store.projects.count, 2)
        let folders = try ids.map { try fixture.library.folder($0) }
        XCTAssertEqual(Set(folders.map { $0.root.lastPathComponent }), ["年会主视觉（示例）", "年会主视觉（示例） 2"])
        for folder in folders {
            XCTAssertEqual(folder.root.deletingLastPathComponent().path, parent.path)
            XCTAssertEqual(try folder.workflows().count, 1)
            XCTAssertEqual(try folder.readRuns().first?["projectId"]?.stringValue, folder.manifest.id)
        }
    }

    func testMigrationFailureKeepsExistingBindingAndShowsError() async throws {
        let fixture = try makeFixture(IDs: ["fixture-one"])
        let id = try XCTUnwrap(fixture.store.projects.first?.id)
        let folder = try fixture.library.create(name: "项目（示例）", id: id)
        let runs = folder.root.appendingPathComponent(".labs/runs.json")
        try Data("损坏的目标运行记录".utf8).write(to: runs)
        let model = LegacyMigrationModel()
        await model.migrate(folder, library: fixture.library, source: fixture.source)
        XCTAssertTrue(model.notice?.text.contains("项目仍已绑定，可在项目详情重试") == true)
        XCTAssertTrue(model.notice?.text.contains("项目运行记录无法读取") == true)
        XCTAssertEqual(fixture.store.projects.first?.status, .available)
        XCTAssertEqual(try Data(contentsOf: runs), Data("损坏的目标运行记录".utf8))
        try Data("[]".utf8).write(to: runs)
        await model.migrate(folder, library: fixture.library, source: fixture.source)
        XCTAssertEqual(try folder.readRuns().count, 1)
    }

    private struct Fixture {
        let library: ProjectLibrary
        let store: WorkspaceStore
        let model: AppModel
        let source: LegacyMigrationSource
    }

    private func makeFixture(IDs: [String]) throws -> Fixture {
        let legacy = root.appendingPathComponent("旧版原生（伪造）"), web = root.appendingPathComponent("旧版网页（伪造）")
        let projects = IDs.map { id in
            Project(id: id, name: "年会主视觉（示例）", brief: "伪造的旧版数据，用于验证项目迁入。", style: "editorial", updatedAt: nil,
                    sectionCount: 0, websiteVersion: 0, nodeCount: 0, edgeCount: 0, isSample: true)
        }
        let file = try write(JSONEncoder().encode(projects), "projects.json", in: legacy)
        var jobs: [[String: Any]] = [], assets: [[String: Any]] = []
        for id in IDs {
            _ = try write(Data(#"{"nodes":[],"edges":[]}"#.utf8), "canvas/\(id).json", in: legacy)
            _ = try write(png, "history/\(id)/x.png", in: legacy)
            _ = try write(Data("不是 JSON".utf8), "history/\(id)/meta.json", in: legacy)
            _ = try write(png, "assets/\(id).png", in: web)
            jobs.append(["id": "run-\(id)", "projectId": id, "name": "主视觉", "createdAt": "2026-12-09T12:22:00Z", "status": "done",
                         "mock": true, "historyIds": [id], "candidates": [["url": "/api/history/\(id)/x.png", "title": "海报"]]])
            assets.append(["id": id, "projectId": id, "name": "历史参考图", "adopted": true, "mock": true, "mime": "image/png"])
        }
        _ = try write(JSONSerialization.data(withJSONObject: jobs), "jobs.json", in: legacy)
        _ = try write(JSONSerialization.data(withJSONObject: ["projects": IDs.map { ["id": $0] }, "assets": assets]), "workspace.json", in: web)
        let library = ProjectLibrary(locations: .scratch(root))
        let store = WorkspaceStore(projects: [], isSample: false, localFile: file)
        store.attach(library)
        return Fixture(library: library, store: store, model: AppModel(), source: .init(dataRoot: legacy, webRoots: [web]))
    }

    private func write(_ data: Data, _ path: String, in directory: URL) throws -> URL {
        let file = directory.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file)
        return file
    }

    private func mount<V: View>(_ view: V, using fixture: Fixture, size: CGSize = .init(width: 1220, height: 860)) -> NSWindow {
        let content = view.environmentObject(fixture.library).environmentObject(fixture.store).environmentObject(fixture.model)
            .environment(\.legacyMigrationSource, fixture.source).environment(\.colorScheme, .light)
            .environment(\.locale, Locale(identifier: "zh_CN")).frame(width: size.width, height: size.height)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: content)
        window.makeKeyAndOrderFront(nil)
        return window
    }

    private struct VisibleText {
        let value: String
        let bounds: CGRect
    }

    @discardableResult
    private func find(_ text: String, in window: NSWindow) async throws -> VisibleText {
        let view = try XCTUnwrap(window.contentView)
        var visible: [VisibleText] = []
        let expected = normalize(text)
        for _ in 0..<12 {
            try await Task.sleep(for: .milliseconds(100))
            let bitmap = try render(view)
            let image = try XCTUnwrap(bitmap.cgImage)
            visible = try await Task.detached(priority: .utility) {
                let request = VNRecognizeTextRequest()
                request.recognitionLanguages = ["zh-Hans", "en-US"]
                request.recognitionLevel = .accurate
                try VNImageRequestHandler(cgImage: image).perform([request])
                return (request.results ?? []).compactMap { observation in
                    observation.topCandidates(1).first.map { VisibleText(value: $0.string, bounds: observation.boundingBox) }
                }
            }.value
            // 绑定表单的标题与提交按钮同名；取下方的提交按钮。
            // 按钮名只有两个字，容易被说明文字包含（OCR 还会把按钮图标读成前缀字符）：取文字最短的匹配，同长取下方的。
            let candidates = visible.filter { normalize($0.value).contains(expected) }
            if let match = candidates.min(by: { (normalize($0.value).count, $0.bounds.midY) < (normalize($1.value).count, $1.bounds.midY) }) {
                return match
            }
        }
        return try XCTUnwrap(nil, "离屏视图中未找到「\(text)」；实际：\(visible.map(\.value))")
    }

    /// 文字识别常把孤立的「迁」读成「迂」（两个字的按钮没有上下文），比较前统一。
    private func normalize(_ value: String) -> String {
        String(value.filter { $0.isLetter || $0.isNumber }).replacingOccurrences(of: "迂", with: "迁")
    }

    private func press(_ title: String, in window: NSWindow) async throws {
        let button = try await find(title, in: window)
        let view = try XCTUnwrap(window.contentView)
        let x = button.bounds.midX * view.bounds.width
        let y = (view.isFlipped ? 1 - button.bounds.midY : button.bounds.midY) * view.bounds.height
        let point = view.convert(CGPoint(x: x, y: y), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                         context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            window.sendEvent(event)
        }
    }

    private func render(_ view: NSView) throws -> NSBitmapImageRep {
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }

    private func capture(_ window: NSWindow, as evidence: String) throws {
        let view = try XCTUnwrap(window.contentView)
        let bitmap = try render(view)
        XCTAssertEqual(bitmap.size, view.bounds.size)
        if ProcessInfo.processInfo.environment["LABS_A7_EVIDENCE"] == "1" {
            let path = Self.macos.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs/evidence/A7/\(evidence).png")
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: path, options: .atomic)
        }
    }
}
