import AppKit
import LabsProjectStore
import LabsWebsiteCore
import XCTest
@testable import LabsDesign

@MainActor
struct WC05Fixture {
    let project: WebsiteProject
    let model: WebsiteCanvasModel
    let library: ProjectLibrary

    init(test: XCTestCase, writable: Bool = true, projectID: String = "00000000-0000-0000-0000-000000000005") throws {
        let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let scratch = package.appendingPathComponent(".build/wc05-tmp/\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        test.addTeardownBlock { try FileManager.default.removeItem(at: scratch) }
        let folder = try ProjectFolder.create(at: scratch.appendingPathComponent("项目"), name: "设计开放日（验收项目）",
                                              id: projectID)
        library = ProjectLibrary(locations: .scratch(scratch))
        if writable { try library.open(folder: folder.root) }
        project = WebsiteProject(id: folder.manifest.id, name: folder.manifest.name, root: folder.root,
                                 style: folder.manifest.style, writable: writable)
        model = WebsiteCanvasModel(store: FileWebsiteStore(), pipeline: { WC05TestPipeline() }, exporter: WC05TestExporter(), ids: .sequential())
        model.saveDelay = .zero
        model.open(project)
    }

    func basic() throws -> WebsiteBlock {
        // 使用互不重叠的可复现序列，便于在同一草稿上继续添加元素。
        var ids = WebsiteIDGenerator.sequential(start: 100)
        XCTAssertTrue(model.apply(.replaceBlocks(BlockPresets.basicWireframe(ids: &ids))))
        model.select(block: nil)
        model.flushSave()
        return try XCTUnwrap(model.draft.blocks.first { $0.preset == "hero-split" })
    }

    func insert(_ preset: String) throws -> WebsiteBlock {
        XCTAssertTrue(model.apply(.insertBlock(preset: preset, at: model.draft.blocks.count)))
        return try XCTUnwrap(model.selectedBlock)
    }

    func asset(index: Int = 0) throws -> String {
        let context = try XCTUnwrap(CGContext(data: nil, width: 320, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        // 纯本地验收图：抽象几何色块，便于分辨缩略图和图片占位。
        context.setFillColor(red: 0.10, green: 0.24, blue: 0.42 + Double(index) / 20, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 320, height: 200))
        context.setFillColor(red: 0.55, green: 0.81, blue: 0.77, alpha: 1)
        context.fillEllipse(in: CGRect(x: 25, y: 40, width: 122, height: 122))
        context.setFillColor(red: 0.98, green: 0.72, blue: 0.45, alpha: 1)
        context.fill(CGRect(x: 155, y: 40, width: 122, height: 122))
        let image = try XCTUnwrap(context.makeImage())
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        let collection = try AssetCollection(root: project.root)
        let record = try collection.add(.init(payload: .data(png), mime: "image/png", suggestedName: "验收素材 \(index + 1)",
                                              origin: .upload(filename: nil), mock: false)).record
        model.refreshImages()
        return AssetReference(destination: .project(project.id), assetID: record.id).string
    }
}

private struct WC05TestPipeline: WebsitePipelining {
    func generate(_ draft: WebsiteDraft, project: WebsiteProject,
                  progress: @escaping @MainActor (WebsiteRenderProgress) -> Void) async throws -> WebsiteVersionRecord {
        XCTFail("白模编辑测试不得生成站点")
        throw WebsiteError("测试替身不生成")
    }
}

private struct WC05TestExporter: WebsiteExporting {
    func export(_ version: WebsiteVersionRecord, _ project: WebsiteProject) throws -> WebsiteExportRecord {
        XCTFail("白模编辑测试不得导出站点")
        throw WebsiteError("测试替身不导出")
    }
}
