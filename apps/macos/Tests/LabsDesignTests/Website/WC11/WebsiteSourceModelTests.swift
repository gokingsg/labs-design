import AppKit
import XCTest
import LabsProjectStore
import LabsWebsiteCore
@testable import LabsDesign

/// WC11：网站来源的模型契约（替身存储 / 采集 / 推断），以及按阶段切换的抽屉与来源拖放。
@MainActor
final class WebsiteSourceModelTests: XCTestCase {
    private struct NoPipeline: WebsitePipelining {
        func generate(_ draft: WebsiteDraft, project: WebsiteProject,
                      progress: @escaping @MainActor (WebsiteRenderProgress) -> Void) async throws -> WebsiteVersionRecord {
            throw WebsiteError("未调用")
        }
    }
    private struct NoExporter: WebsiteExporting {
        func export(_ version: WebsiteVersionRecord, _ project: WebsiteProject) throws -> WebsiteExportRecord { throw WebsiteError("未调用") }
    }

    /// 内存来源存储：save 把文件写到临时目录。
    private final class MemoryStore: WebsiteSourceStoring, @unchecked Sendable {
        var saved: [WebsiteSource] = []
        let root: URL
        init(root: URL) { self.root = root }
        func list(_ project: WebsiteProject) throws -> [WebsiteSource] { saved }
        func save(_ extraction: WebsiteSourceExtraction, record: WebsiteSourceRecord, screenshot: Data?, thumbnail: Data?,
                  _ project: WebsiteProject) throws -> WebsiteSource {
            let folder = root.appendingPathComponent(record.id, isDirectory: true)
            for (path, data) in extraction.files {
                let url = folder.appendingPathComponent(path)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url)
            }
            let source = WebsiteSource(record: record, kit: extraction.kit, folder: folder)
            saved.insert(source, at: 0)
            return source
        }
        func delete(_ sourceID: String, _ project: WebsiteProject) throws { saved.removeAll { $0.record.id == sourceID } }
    }

    private final class FakeCapturer: WebsiteSourceCapturing {
        let store: MemoryStore
        let extraction: WebsiteSourceExtraction
        var steps: [WebsiteSourceProgress] = []
        init(store: MemoryStore, extraction: WebsiteSourceExtraction) { self.store = store; self.extraction = extraction }
        func capture(_ url: URL, project: WebsiteProject,
                     progress: @escaping @MainActor (WebsiteSourceProgress) -> Void) async throws -> WebsiteSource {
            for step in [WebsiteSourceProgress.loading, .capturing, .extracting, .saving] { progress(step); steps.append(step) }
            let record = WebsiteSourceRecord(id: "src_0001", url: url.absoluteString, finalURL: url.absoluteString, title: "示例网页",
                                             capturedAt: Date(), status: .complete,
                                             counts: .init(texts: extraction.kit.texts.count, icons: extraction.kit.icons.count,
                                                           images: extraction.kit.images.count, colors: extraction.kit.colors.count))
            return try store.save(extraction, record: record, screenshot: nil, thumbnail: nil, project)
        }
    }

    /// 推断替身：首屏一个标题 + 一张图（待填）。
    private struct FakeInferrer: WebsiteWireframeInferring {
        func infer(_ kit: WebsiteSourceKit, ids: inout WebsiteIDGenerator) -> WebsiteInference {
            var block = BlockPresets.makeBlock("hero-split", ids: &ids)!
            let heading = block.elements.firstIndex { $0.kind == .heading }!
            block.elements[heading].text = kit.texts.first?.text ?? ""
            let image = block.elements.first { $0.kind == .image }!
            return WebsiteInference(blocks: [block], pendingImages: ["\(block.id)/\(image.id)": "img_1"], notes: ["测试推断"])
        }
    }

    private func png(_ color: NSColor) throws -> Data {
        let image = NSImage(size: CGSize(width: 64, height: 48))
        image.lockFocus(); color.setFill(); NSRect(x: 0, y: 0, width: 64, height: 48).fill(); image.unlockFocus()
        return try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(image.tiffRepresentation))?.representation(using: .png, properties: [:]))
    }

    private func setUp() throws -> (WebsiteCanvasModel, WebsiteProject, MemoryStore, FakeCapturer) {
        let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let temp = package.appendingPathComponent(".build/wc11-tmp/\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: temp) }
        let folder = try ProjectFolder.create(at: temp.appendingPathComponent("项目"), name: "来源")
        let project = WebsiteProject(id: folder.manifest.id, name: folder.manifest.name, root: folder.root, style: nil, writable: true)
        let svg = Data(##"<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><circle cx="12" cy="12" r="10" fill="#1A73E8"/></svg>"##.utf8)
        let kit = WebsiteSourceKit(
            texts: [SourceText(id: "txt_1", role: .heading, level: 1, text: "采集来的标题"),
                    SourceText(id: "txt_2", role: .button, text: "立即开始", href: "https://example.com/start")],
            icons: [SourceIcon(id: "ico_1", file: "icons/a.svg", mime: "image/svg+xml", width: 24, height: 24, label: "圆点")],
            images: [SourceImage(id: "img_1", file: "images/b.png", mime: "image/png", width: 640, height: 480, alt: "主图", bytes: 100)],
            colors: [SourceColor(hex: "#1A73E8", role: .accent, share: 0.1)])
        let extraction = WebsiteSourceExtraction(title: "示例网页", kit: kit,
                                                 files: ["icons/a.svg": svg, "images/b.png": try png(.systemTeal)])
        let store = MemoryStore(root: temp.appendingPathComponent("sources"))
        let capturer = FakeCapturer(store: store, extraction: extraction)
        let model = WebsiteCanvasModel(store: FileWebsiteStore(), pipeline: { NoPipeline() }, exporter: NoExporter(),
                                       ids: .sequential(), sources: store, capturer: { capturer }, inferrer: FakeInferrer())
        model.saveDelay = .zero
        model.open(project)
        return (model, project, store, capturer)
    }

    func testDrawerPanelsFollowStage() throws {
        let (model, _, _, _) = try setUp()
        XCTAssertEqual(model.drawerPanels, [.blocks, .references])
        XCTAssertNil(model.drawer)

        model.stage = .content
        XCTAssertEqual(model.drawerPanels, [.assets, .references])
        XCTAssertNil(model.drawer, "收起时切换阶段不展开")

        model.drawer = .references
        model.stage = .wireframe
        XCTAssertEqual(model.drawer, .references, "仍可用时保留")

        model.drawer = .blocks
        model.stage = .content
        XCTAssertEqual(model.drawer, .assets, "不可用时切到第一个面板")
        model.stage = .design
        XCTAssertEqual(model.drawerPanels, [.styles, .assets])
        XCTAssertEqual(model.drawer, .assets)
        model.stage = .delivery
        XCTAssertTrue(model.drawerPanels.isEmpty)
        XCTAssertNil(model.drawer, "没有面板时收起")
        model.stage = .wireframe
        XCTAssertNil(model.drawer, "离开交付阶段不自动展开")
        XCTAssertFalse(WebsiteCanvasModel.DrawerPanel.allCases.map(\.title).contains("大纲"))
    }

    func testCaptureStartFromSourceAndImport() async throws {
        let (model, project, store, capturer) = try setUp()
        XCTAssertTrue(model.canCaptureSources)
        let captured = await model.captureSource(URL(string: "https://example.com")!)
        let source = try XCTUnwrap(captured)
        XCTAssertEqual(capturer.steps, [.loading, .capturing, .extracting, .saving])
        XCTAssertEqual(model.sources.map(\.record.id), ["src_0001"])
        XCTAssertEqual(model.sourceState, .idle)

        // 推断白模：一步可撤销，图片存进项目素材并填回引用。
        XCTAssertTrue(model.startFromSource(source.record.id))
        let hero = try XCTUnwrap(model.draft.blocks.first)
        XCTAssertEqual(hero.elements.first { $0.kind == .heading }?.text, "采集来的标题")
        let reference = try XCTUnwrap(hero.elements.first { $0.kind == .image }?.asset)
        XCTAssertNotNil(model.image(for: reference), "推断用到的图片应已存进项目素材")
        XCTAssertEqual(model.stage, .wireframe)
        model.undo()
        XCTAssertTrue(model.draft.blocks.isEmpty)
        model.redo()

        // SVG 图标转 PNG 后入库。
        let icon = try XCTUnwrap(model.importSourceImage(source: source.record.id, item: "ico_1"))
        XCTAssertEqual(model.image(for: icon)?.record.mime, "image/png")

        // 删除来源不影响已入库素材。
        XCTAssertTrue(model.deleteSource(source.record.id))
        XCTAssertTrue(store.saved.isEmpty)
        XCTAssertNotNil(model.image(for: reference))
        _ = project
    }

    func testSourceDropsOnCanvas() async throws {
        let (model, _, _, _) = try setUp()
        let captured = await model.captureSource(URL(string: "https://example.com")!)
        let source = try XCTUnwrap(captured)
        let id = source.record.id
        XCTAssertTrue(model.apply(.insertBlock(preset: "hero-split", at: 0)))
        let block = try XCTUnwrap(model.draft.blocks.first)
        let heading = try XCTUnwrap(block.elements.first { $0.kind == .heading })
        let button = try XCTUnwrap(block.elements.first { $0.kind == .button })
        let image = try XCTUnwrap(block.elements.first { $0.kind == .image })
        model.stage = .content

        func payload(_ kind: WebsiteDragPayload.SourceItemKind, _ item: String) -> String {
            WebsiteDragPayload.source(sourceID: id, kind: kind, item: item).string
        }
        XCTAssertEqual(WebsiteDragPayload(payload(.text, "txt_1")), .source(sourceID: id, kind: .text, item: "txt_1"))
        XCTAssertTrue(WebsiteCanvasDrop.apply(payload(.text, "txt_1"), to: .text(block: block.id, element: heading.id), model: model))
        XCTAssertEqual(model.block(block.id)?.elements.first { $0.id == heading.id }?.text, "采集来的标题")
        XCTAssertTrue(WebsiteCanvasDrop.apply(payload(.text, "txt_2"), to: .text(block: block.id, element: button.id), model: model))
        let updated = model.block(block.id)?.elements.first { $0.id == button.id }
        XCTAssertEqual(updated?.text, "立即开始")
        XCTAssertEqual(updated?.href, "https://example.com/start")
        XCTAssertTrue(WebsiteCanvasDrop.apply(payload(.image, "img_1"), to: .image(block: block.id, element: image.id), model: model))
        XCTAssertNotNil(model.image(for: model.block(block.id)?.elements.first { $0.id == image.id }?.asset))
        XCTAssertTrue(model.apply(.insertBlock(preset: "text", at: 1)))
        let textBlock = try XCTUnwrap(model.selectedBlock)
        XCTAssertFalse(WebsiteCanvasDrop.apply(payload(.icon, "ico_1"), to: .blockEdge(textBlock.id, after: true), model: model))
        XCTAssertEqual(model.images.count, 1, "结构插入位不导入素材")
        XCTAssertTrue(WebsiteCanvasDrop.apply(payload(.icon, "ico_1"), to: .block(textBlock.id), model: model))
        XCTAssertNotNil(model.image(for: model.block(textBlock.id)?.elements.first { $0.kind == .image }?.asset))
        // 图片不能落到文字上，配色不能拖到画板，设计阶段不接收。
        XCTAssertFalse(WebsiteCanvasDrop.apply(payload(.image, "img_1"), to: .text(block: block.id, element: heading.id), model: model))
        XCTAssertFalse(WebsiteCanvasDrop.apply(payload(.color, "#1A73E8"), to: .image(block: block.id, element: image.id), model: model))
        model.stage = .design
        XCTAssertFalse(WebsiteCanvasDrop.apply(payload(.text, "txt_1"), to: .text(block: block.id, element: heading.id), model: model))
    }

    func testSourcesUnavailableWithoutDependencies() throws {
        let model = WebsiteCanvasModel(store: FileWebsiteStore(), pipeline: { NoPipeline() }, exporter: NoExporter())
        XCTAssertFalse(model.canCaptureSources)
        XCTAssertFalse(model.canInferWireframe)
    }
}
