import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
import LabsProjectStore
@testable import LabsDesign

/// docs/20 应用接线：只用临时目录，不碰真实的 ~/Documents 与数据目录。
@MainActor
final class ProjectLibraryTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = CanvasDataDirectory.testScratch.appendingPathComponent("library-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: root) }

    static func png(_ side: Int = 4) throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.8, green: 0.2, blue: 0.1, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        let data = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }

    func testLiveLocationsAreOffInTests() {
        XCTAssertNil(ProjectLibrary.Locations.live)
        XCTAssertFalse(ProjectLibrary(locations: nil).isAvailable)
    }

    func testCreateDefaultFolderSaveAndReference() async throws {
        let library = ProjectLibrary(locations: .scratch(root))
        let a = try library.create(name: "年会主视觉")
        XCTAssertEqual(a.root.lastPathComponent, "年会主视觉")
        XCTAssertEqual(a.root.deletingLastPathComponent().lastPathComponent, "Labs Design")
        let b = try library.create(name: "年会主视觉")
        XCTAssertEqual(b.root.lastPathComponent, "年会主视觉 2", "重名项目文件夹加序号")
        XCTAssertEqual(Set(library.items.map(\.id)), [a.manifest.id, b.manifest.id])

        let draft = AssetDraft(payload: .data(try Self.png()), mime: "image/png", suggestedName: "围桌团圆",
                               origin: .canvasRun(projectID: a.manifest.id, workflow: "主视觉", runID: "r1", nodeID: "m1"), mock: false)
        let revision = library.assetRevision
        let saved = try await library.save(draft, to: .project(a.manifest.id))
        XCTAssertEqual(saved.record.path, "素材/选用/围桌团圆.png")
        XCTAssertGreaterThan(library.assetRevision, revision)
        let again = try await library.save(draft, to: .project(a.manifest.id))
        XCTAssertTrue(again.alreadyExisted)

        let copied = try await library.importReference(AssetReference(destination: .project(a.manifest.id), assetID: saved.record.id),
                                                 into: b.manifest.id)
        XCTAssertEqual(copied.record.path, "素材/引用/围桌团圆.png")
        XCTAssertEqual(try library.collection(.project(b.manifest.id)).records().count, 1)
        let shared = try await library.save(draft, to: .library)
        let resolved = try await library.resolve(AssetReference(destination: .library, assetID: shared.record.id))
        XCTAssertEqual(resolved.record.sha256, saved.record.sha256)
    }

    func testMissingFolderAndReopen() throws {
        let library = ProjectLibrary(locations: .scratch(root))
        let folder = try library.create(name: "移动测试")
        let id = folder.manifest.id
        let elsewhere = root.appendingPathComponent("别处/移动测试", isDirectory: true)
        try FileManager.default.createDirectory(at: elsewhere.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: folder.root, to: elsewhere)
        library.reload()
        XCTAssertEqual(library.items.first?.status, .available, "书签找回被移动的项目文件夹")
        try FileManager.default.removeItem(at: elsewhere)
        let fresh = ProjectLibrary(locations: .scratch(root))
        XCTAssertEqual(fresh.items.first?.status, .missing)
        XCTAssertThrowsError(try fresh.folder(id)) { XCTAssertEqual(($0 as? ProjectStoreError)?.code, .missingFolder) }
        try fresh.remove(id: id)
        XCTAssertTrue(fresh.items.isEmpty)
    }
}
