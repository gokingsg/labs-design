import AppKit
import LabsGraphCore
import LabsProjectStore
import SwiftUI
import XCTest
@testable import LabsDesign

@MainActor
final class A6ProjectSnapshotTests: XCTestCase {
    private static let repo = (0..<5).reduce(URL(fileURLWithPath: #filePath)) { url, _ in url.deletingLastPathComponent() }
    private var root: URL!

    override func setUp() async throws {
        root = CanvasDataDirectory.testScratch.appendingPathComponent("A6-快照-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: root) }

    func testProjectPagesAndDetails() async throws {
        let locations = ProjectLibrary.Locations.scratch(root)
        let library = ProjectLibrary(locations: locations)
        let folder = try library.create(name: "周末出行视觉", brief: "为周末出行活动准备主视觉、路线图与视觉参考。", style: "system")
        let missing = try library.create(name: "归档项目")
        let unbound = A6ProjectTests.legacy(name: "旧版活动项目")
        let readOnly = try library.create(name: "高版本项目")
        try readOnly.updateManifest { $0.formatVersion += 1 }
        try FileManager.default.removeItem(at: missing.root)
        let viewLibrary = ProjectLibrary(locations: locations)
        let store = WorkspaceStore(projects: [unbound])
        store.attach(viewLibrary)
        let model = AppModel()
        let run = try folder.makeOutputFolder(startedAt: Date(timeIntervalSince1970: 1_797_288_600), title: "路线图候选", mock: true)
        let bus = try fixture("Bus.Outdoor.Transport.Side90_1.00.png")
        let hill = try fixture("Moutain.Outdoor.Scenary.Front_1.00.png")
        _ = try folder.writeOutput(bus, suggestedName: "接驳巴士", mime: "image/png", in: run)
        _ = try folder.writeOutput(hill, suggestedName: "山地路线", mime: "image/png", in: run)
        let projectID = folder.manifest.id
        _ = try await viewLibrary.save(.init(payload: .data(bus), mime: "image/png", suggestedName: "车辆造型参考", origin: .upload(filename: nil), mock: false), to: .project(projectID))
        _ = try await viewLibrary.save(.init(payload: .data(hill), mime: "image/png", suggestedName: "模拟景观候选", origin: .canvasRun(projectID: projectID, workflow: "主视觉", runID: "fixture", nodeID: "fixture"), mock: true), to: .project(projectID))
        _ = try folder.createWorkflow(suggestedName: "主视觉", data: CanvasDraftSnapshot.write(GraphDocument()))

        func view<V: View>(_ page: V) -> some View {
            page.environmentObject(store).environmentObject(model).environmentObject(viewLibrary)
                .environment(\.colorScheme, .light).environment(\.locale, Locale(identifier: "zh_CN"))
        }

        let actions = ProjectActions()
        let detail = ProjectDetailPage(projectID: projectID)
        let available = try XCTUnwrap(store.projects.first { $0.id == projectID })
        let unavailable = try XCTUnwrap(store.projects.first { $0.id == missing.manifest.id })
        let legacy = try XCTUnwrap(store.projects.first { $0.id == unbound.id })
        let newer = try XCTUnwrap(store.projects.first { $0.id == readOnly.manifest.id })
        let newerFolder = try viewLibrary.folder(newer.id)

        try await render(view(NewProjectSheet(initialName: "周末出行视觉")), size: CGSize(width: Labs.sheetWidth, height: Labs.projectCreationSheetHeight),
                         evidence: "01-新建项目")
        try await render(view(ProjectsPage()), evidence: "02-我的项目")
        for (section, labels, evidence): (ProjectDetailSection, [String], String?) in [
            (.overview, ["项目文件夹", "创建时间", "更新时间", "可用"], nil),
            (.workflows, ["项目工作流", "主视觉"], "03-项目详情-工作流"),
            (.outputs, ["运行产出", "路线图候选"], "04-项目详情-产出"),
            (.assets, ["项目素材", "在资产中管理", "车辆造型参考", "模拟景观候选"], "05-项目详情-素材")
        ] {
            let result = Result { try ProjectDetailData.load(section, folder: folder) }
            let tree = treeStrings(detail.sectionContent(available, section: section, result: result, actions: actions))
            assertContains(labels, in: tree)
            if let evidence { try await render(view(ProjectDetailPage(projectID: projectID, initialSection: section)), evidence: evidence) }
        }
        for section in ProjectDetailSection.allCases {
            let missingTree = treeStrings(detail.sectionContent(unavailable, section: section, result: nil, actions: actions))
            let unboundTree = treeStrings(detail.sectionContent(legacy, section: section, result: nil, actions: actions))
            assertContains(["找不到项目文件夹", "ProjectFolderActions"], in: missingTree)
            assertContains(["未绑定文件夹", "ProjectFolderActions"], in: unboundTree)
        }
        try await render(view(ProjectDetailPage(projectID: missing.manifest.id)), evidence: "06-项目详情-文件夹缺失")
        for (section, text): (ProjectDetailSection, String) in [(.workflows, "还没有工作流"), (.outputs, "运行专业画布后"), (.assets, "暂无项目素材")] {
            let result = Result { try ProjectDetailData.load(section, folder: newerFolder) }
            let tree = treeStrings(detail.sectionContent(newer, section: section, result: result, actions: actions))
            assertContains([text], in: tree)
            XCTAssertFalse(tree.contains { $0.contains("在资产中管理") })
        }
    }

    func testReadOnlyOutputListingSkipsSymlinksAndOrdersRuns() throws {
        let library = ProjectLibrary(locations: .scratch(root))
        let folder = try library.create(name: "产出目录测试")
        let stamp = Date(timeIntervalSince1970: 1_797_288_600)
        let old = try folder.makeOutputFolder(startedAt: stamp, title: "较旧", mock: false)
        let latest = try folder.makeOutputFolder(startedAt: stamp.addingTimeInterval(7200), title: "较新", mock: true)
        let image = try folder.writeOutput(fixture("Bus.Outdoor.Transport.Side90_1.00.png"), suggestedName: "可见图片", mime: "image/png", in: latest)
        let outputRoot = latest.deletingLastPathComponent()
        try FileManager.default.createSymbolicLink(at: outputRoot.appendingPathComponent("链接目录"), withDestinationURL: old)
        try FileManager.default.createSymbolicLink(at: latest.appendingPathComponent("链接图片.png"), withDestinationURL: image)
        let runs = try ProjectDetailData.outputs(in: folder.root)
        XCTAssertEqual(runs.map(\.url.path), [latest.path, old.path])
        XCTAssertEqual(runs.map(\.mock), [true, false])
        XCTAssertEqual(try ProjectDetailData.images(in: XCTUnwrap(runs.first), root: folder.root).map(\.path), [image.path])
        XCTAssertNotNil(ProjectDetailData.outputThumbnail(image, in: try XCTUnwrap(runs.first), root: folder.root))
        XCTAssertNil(ProjectDetailData.outputThumbnail(latest.appendingPathComponent("链接图片.png"), in: try XCTUnwrap(runs.first), root: folder.root))
        try FileManager.default.moveItem(at: outputRoot, to: root.appendingPathComponent("改名产出"))
        try FileManager.default.createSymbolicLink(at: outputRoot, withDestinationURL: root.appendingPathComponent("改名产出"))
        XCTAssertEqual(try ProjectDetailData.outputs(in: folder.root).count, 0)
    }

    func testAssetPreviewFindsMovedFileWithoutWritingRegistry() async throws {
        let library = ProjectLibrary(locations: .scratch(root))
        let folder = try library.create(name: "只读预览测试")
        let id = folder.manifest.id
        let saved = try await library.save(.init(payload: .data(fixture("Bus.Outdoor.Transport.Side90_1.00.png")),
                                                 mime: "image/png", suggestedName: "参考", origin: .upload(filename: nil), mock: true),
                                           to: .project(id))
        let original = try folder.assets.fileURL(for: saved.record)
        let relocated = original.deletingLastPathComponent().appendingPathComponent("移动后的素材.png")
        try FileManager.default.moveItem(at: original, to: relocated)
        guard case .assets(let assets)? = try ProjectDetailData.load(.assets, folder: folder) else { return XCTFail("素材区未返回素材") }
        XCTAssertEqual(assets.records.map(\.id), [saved.record.id])
        XCTAssertEqual(assets.records.map(\.mock), [true])
        XCTAssertEqual(try assets.previewFiles.fileURL(for: saved.record).path, relocated.path)
        XCTAssertEqual(try folder.assets.record(id: saved.record.id)?.path, saved.record.path, "预览不改写素材登记")
    }

    private func fixture(_ filename: String) throws -> Data {
        try Data(contentsOf: Self.repo.appendingPathComponent("apps/macos/Sources/LabsGraphRunner/Resources/styles/png/Outdoor/\(filename)"))
    }

    private func render<V: View>(_ view: V, size: CGSize = CGSize(width: 1220, height: 860), evidence: String) async throws {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        // 让 SwiftUI 的任务加载列表与缩略图，再从实际渲染的视图截取证据。
        try await Task.sleep(for: .milliseconds(550))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        XCTAssertEqual(bitmap.size, size)
        if ProcessInfo.processInfo.environment["LABS_A6_EVIDENCE"] == "1" {
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: Self.repo.appendingPathComponent("docs/evidence/A6/\(evidence).png"), options: .atomic)
        }
    }

    /// 遍历详情实际使用的 SwiftUI 值树（不依赖系统辅助功能授权或激活应用）。
    private func treeStrings(_ value: Any, depth: Int = 0) -> [String] {
        guard depth < 24 else { return [] }
        if let text = value as? String { return [text] }
        if let url = value as? URL { return [url.lastPathComponent] }
        if value is ProjectFolderActions { return ["ProjectFolderActions"] }
        let mirror = Mirror(reflecting: value)
        guard mirror.displayStyle != .class else { return [] }
        return mirror.children.flatMap { treeStrings($0.value, depth: depth + 1) }
    }

    private func assertContains(_ expected: [String], in tree: [String], file: StaticString = #filePath, line: UInt = #line) {
        for text in expected {
            XCTAssertTrue(tree.contains { $0.contains(text) }, "缺少「\(text)」；视图树：\(tree)", file: file, line: line)
        }
    }
}
