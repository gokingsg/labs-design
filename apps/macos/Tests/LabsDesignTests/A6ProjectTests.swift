import Foundation
import LabsProjectStore
import XCTest
@testable import LabsDesign

@MainActor
final class A6ProjectTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = CanvasDataDirectory.testScratch.appendingPathComponent("A6-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: root) }

    static func legacy(id: String = "legacy", name: String = "旧版项目", sample: Bool = false) -> Project {
        Project(id: id, name: name, brief: "旧需求", style: "editorial", updatedAt: nil, sectionCount: 3,
                websiteVersion: 0, nodeCount: 2, edgeCount: 1, isSample: sample)
    }

    func testMergeObservesIndexAndPrefersManifestOverNativeAndWeb() throws {
        let localFile = root.appendingPathComponent("projects.json")
        let webFile = root.appendingPathComponent("workspace.json")
        let legacyData = try JSONEncoder().encode([Self.legacy(), Self.legacy(name: "重复旧项目")])
        try legacyData.write(to: localFile)
        let webData = Data(#"{"projects":[{"id":"legacy","name":"网页同 ID 项目"},{"id":"web","name":"网页独立项目"}]}"#.utf8)
        try webData.write(to: webFile)
        let sample = Self.legacy(id: "sample", sample: true)
        let store = WorkspaceStore(projects: [sample], localFile: localFile, webFiles: [webFile])
        let library = ProjectLibrary(locations: .scratch(root))
        store.attach(library)
        XCTAssertEqual(Set(store.projects.map(\.name)), ["旧版项目", "网页独立项目"])
        XCTAssertEqual(store.projects.map(\.folderStatus), [.unbound, .unbound])
        let folder = try library.create(name: "文件夹项目", brief: "文件夹需求", style: "system", id: "legacy")
        let merged = try XCTUnwrap(store.projects.first)
        XCTAssertEqual(store.projects.count, 2)
        XCTAssertEqual(merged.id, "legacy")
        XCTAssertEqual(merged.name, "文件夹项目")
        XCTAssertEqual(merged.brief, "文件夹需求")
        XCTAssertEqual(merged.style, "system")
        XCTAssertEqual(merged.folder?.path, folder.root.path)
        XCTAssertEqual(merged.folderStatus, .available)
        XCTAssertNotNil(merged.createdAt)
        XCTAssertEqual(try Data(contentsOf: localFile), legacyData)
        XCTAssertEqual(try Data(contentsOf: webFile), webData)
        try folder.updateManifest { $0.name = "更新清单名称" }
        library.reload()
        XCTAssertEqual(store.projects.first?.name, "更新清单名称")
        try FileManager.default.removeItem(at: folder.root)
        library.reload()
        XCTAssertEqual(store.projects.first?.folderStatus, .missing)
        XCTAssertEqual(store.projects.first?.name, "文件夹项目", "文件夹缺失时使用索引中的名称")
        XCTAssertNil(store.projects.first?.folder)
    }

    func testSamplesOnlyWhenNoOtherSource() throws {
        let sample = Self.legacy(id: "sample", sample: true)
        let store = WorkspaceStore(projects: [sample, sample])
        let library = ProjectLibrary(locations: .scratch(root))
        store.attach(library)
        XCTAssertEqual(store.projects, [sample])
        XCTAssertTrue(store.isSample)
        let folder = try library.create(name: "真实项目")
        XCTAssertEqual(store.projects.map(\.id), [folder.manifest.id])
        XCTAssertFalse(store.isSample)
        try library.remove(id: folder.manifest.id)
        XCTAssertEqual(store.projects, [sample])
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.root.path))
    }

    func testFormDefaultCustomDuplicateAndDestinationRaceWithoutLegacyWrite() async throws {
        let library = ProjectLibrary(locations: .scratch(root))
        let legacyFile = root.appendingPathComponent("projects.json")
        let store = WorkspaceStore(projects: [], localFile: legacyFile)
        store.attach(library)
        let form = ProjectFolderForm()
        let location = ProjectFolderForm.Location(name: "品牌开放日", parent: nil)
        await form.updateLocation(location, library: library)
        XCTAssertEqual(form.destination(for: location), library.locations?.defaultParent.appendingPathComponent("品牌开放日", isDirectory: true))
        let first = try XCTUnwrap(form.submit(location, brief: "需求", style: "dark", bindingID: nil, library: library))
        XCTAssertEqual(store.projects.first?.id, first.id)
        await form.updateLocation(location, library: library)
        XCTAssertEqual(form.destination(for: location)?.lastPathComponent, "品牌开放日 2")

        let parent = root.appendingPathComponent("自选目录", isDirectory: true)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let custom = ProjectFolderForm.Location(name: "品牌开放日", parent: parent)
        await form.updateLocation(custom, library: library)
        XCTAssertNil(form.destination(for: location))
        let destination = try XCTUnwrap(form.destination(for: custom))
        XCTAssertEqual(destination.deletingLastPathComponent(), parent)
        XCTAssertEqual(destination.lastPathComponent, "品牌开放日")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        try Data("保留我".utf8).write(to: destination.appendingPathComponent("保留.txt"))
        XCTAssertNil(form.submit(custom, brief: "需求", style: "editorial", bindingID: nil, library: library), "失败不会发出完成结果，因此表单保持打开")
        XCTAssertEqual(form.error, "项目文件夹必须为空：\(destination.path)")
        XCTAssertEqual(store.projects.count, 1)
        await form.updateLocation(custom, library: library)
        XCTAssertEqual(form.destination(for: custom)?.lastPathComponent, "品牌开放日 2")
        XCTAssertNotNil(form.submit(custom, brief: "需求", style: "editorial", bindingID: nil, library: library))
        XCTAssertNil(form.error)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyFile.path))
    }

    func testOpenRelocateAndRemoveNeverDeletesProject() throws {
        let library = ProjectLibrary(locations: .scratch(root))
        let external = ProjectLibrary(locations: .scratch(root.appendingPathComponent("其他工作区")))
        let folder = try external.create(name: "打开已有项目")
        let actions = ProjectActions()
        XCTAssertNil(actions.open(root, library: library))
        XCTAssertEqual(actions.error, "这个文件夹不是 Labs Design 项目（缺少 .labs/project.json）")
        XCTAssertEqual(actions.open(folder.root, library: library), folder.manifest.id)
        XCTAssertNil(actions.error)
        let store = WorkspaceStore(projects: [])
        store.attach(library)
        let id = folder.manifest.id
        let wrong = try external.create(name: "另一项目")
        let relocated = root.appendingPathComponent("备份恢复位置", isDirectory: true)
        try FileManager.default.copyItem(at: folder.root, to: relocated)
        try FileManager.default.removeItem(at: folder.root)
        library.reload()
        XCTAssertEqual(store.projects.first?.status, .missing)
        actions.relocate(id, to: wrong.root, library: library)
        XCTAssertThrowsError(try library.relocate(id: id, to: wrong.root)) { XCTAssertEqual(actions.error, $0.localizedDescription) }
        XCTAssertEqual(store.projects.first?.status, .missing)
        actions.relocate(id, to: relocated, library: library)
        XCTAssertNil(actions.error)
        let project = try XCTUnwrap(store.projects.first)
        XCTAssertEqual(project.id, id)
        XCTAssertEqual(project.status, .available)
        XCTAssertEqual(project.folder, relocated)
        actions.remove(project, library: library)
        XCTAssertTrue(store.projects.isEmpty)
        XCTAssertEqual(try ProjectFolder.open(relocated).manifest.id, id)
    }

    func testBindPreservesLegacyIDAndExposesReadOnlyOnReopen() async throws {
        let old = Self.legacy()
        let locations = ProjectLibrary.Locations.scratch(root)
        let library = ProjectLibrary(locations: locations)
        let store = WorkspaceStore(projects: [old])
        store.attach(library)
        let form = ProjectFolderForm()
        let location = ProjectFolderForm.Location(name: old.name, parent: nil)
        await form.updateLocation(location, library: library)
        XCTAssertEqual(form.submit(location, brief: old.brief, style: old.style, bindingID: old.id, library: library)?.id, old.id)
        XCTAssertEqual(store.projects.map(\.id), [old.id])
        XCTAssertEqual(store.projects.first?.folderStatus, .available)
        XCTAssertEqual(store.projects.first?.nodeCount, old.nodeCount)
        try library.folder(old.id).updateManifest { $0.formatVersion = ProjectLayout.formatVersion + 1 }
        store.attach(ProjectLibrary(locations: locations))
        XCTAssertEqual(store.projects.first?.folderStatus, .readOnly)
    }
}
