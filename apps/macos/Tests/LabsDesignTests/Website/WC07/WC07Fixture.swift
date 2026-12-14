import AppKit
import LabsProjectStore
import LabsWebsiteCore
import XCTest
@testable import LabsDesign

@MainActor final class WC07Fixture {
    let project: WebsiteProject
    let folder: ProjectFolder
    let store = FileWebsiteStore()
    let model: WebsiteCanvasModel
    let pipeline: WC07Pipeline
    let blockID = "blk_00000001"
    let headingID = "el_00000002"
    let buttonID = "el_00000005"
    let imageID = "el_00000006"
    let groupID = "el_00000007"
    let imageReference: String
    let date = Date(timeIntervalSince1970: 1_800_000_000)

    init(blockedExport: Bool = false, includeWarning: Bool = true) throws {
        let source = URL(fileURLWithPath: #filePath)
        let package = (0..<5).reduce(source) { url, _ in url.deletingLastPathComponent() }
        let scratch = package.appendingPathComponent(".build/wc07-tmp", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let root = scratch.appendingPathComponent(UUID().uuidString)
        folder = try ProjectFolder.create(at: root, name: "设计开放日", id: "wc07-project", now: date)
        project = WebsiteProject(id: folder.manifest.id, name: folder.manifest.name, root: folder.root, style: "editorial", writable: true)
        let image = try folder.assets.add(AssetDraft(payload: .data(Self.png(width: 128, height: 84)), mime: "image/png",
                                                   suggestedName: "展览主视觉", origin: .upload(filename: nil), mock: true), now: date).record
        try folder.assets.setTags(id: image.id, [WebsiteAssetGroupTag.tag("主视觉")])
        _ = try folder.assets.add(AssetDraft(payload: .data(Self.png(width: 96, height: 64)), mime: "image/png",
                                             suggestedName: "展览备选", origin: .upload(filename: nil), mock: true), now: date)
        imageReference = AssetReference(destination: .project(project.id), assetID: image.id).string
        let elements = [
            BlockElement(id: headingID, kind: .heading, variant: "h1", text: "设计开放日"),
            BlockElement(id: "el_00000003", kind: .text, variant: "lead", text: "一天时间，看见团队这一年的设计、工具与方法。"),
            BlockElement(id: buttonID, kind: .button, variant: "primary", text: "查看安排", href: "#" + blockID),
            BlockElement(id: imageID, kind: .image, asset: imageReference, alt: includeWarning ? "" : "开放日展览主视觉"),
            BlockElement(id: groupID, kind: .items, display: .metrics,
                         items: [ElementItem(id: "itm_00000008", title: "展出作品", meta: "48")])
        ]
        let block = WebsiteBlock(id: blockID, preset: "hero-center", name: "活动首屏", layout: BlockLayout(), elements: elements)
        try store.saveDraft(WebsiteDraft(style: "editorial", blocks: [block], updatedAt: date), project)
        pipeline = WC07Pipeline(store: store)
        let pipeline = self.pipeline
        model = WebsiteCanvasModel(store: store, pipeline: { pipeline },
                                   exporter: WC07Exporter(store: store, blocked: blockedExport), ids: .sequential(start: 32))
        model.saveDelay = .zero
        model.open(project)
        model.select(block: blockID)
    }

    func dispose() {
        model.close()
        try? FileManager.default.removeItem(at: project.root)
    }

    static func png(width: Int, height: Int) throws -> Data {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let w = CGFloat(width), h = CGFloat(height)
        NSColor(calibratedWhite: 0.94, alpha: 1).setFill()
        NSBezierPath(rect: CGRect(x: 0, y: 0, width: w, height: h)).fill()
        NSColor(calibratedRed: 0.13, green: 0.24, blue: 0.22, alpha: 1).setFill()
        NSBezierPath(rect: CGRect(x: 0, y: h * 0.4, width: w, height: h * 0.6)).fill()
        NSColor(calibratedRed: 0.81, green: 0.66, blue: 0.43, alpha: 1).setFill()
        NSBezierPath(ovalIn: CGRect(x: w * 0.68, y: h * 0.56, width: h * 0.24, height: h * 0.24)).fill()
        if width >= WebsiteWidths.mobile {
            let attrs: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor.white,
                .font: NSFont.systemFont(ofSize: width == WebsiteWidths.mobile ? 21 : 54, weight: .semibold)]
            ("设计开放日" as NSString).draw(at: CGPoint(x: w * 0.1, y: h * 0.67), withAttributes: attrs)
            let label: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor.darkGray,
                .font: NSFont.systemFont(ofSize: width == WebsiteWidths.mobile ? 12 : 26)]
            ("测试渲染证据 · \(width) px" as NSString).draw(at: CGPoint(x: w * 0.1, y: h * 0.24), withAttributes: label)
        }
        NSGraphicsContext.restoreGraphicsState()
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }
}

@MainActor final class WC07Pipeline: WebsitePipelining {
    let store: FileWebsiteStore
    var failures = false
    var paused = false
    var failGeneration = false
    private var continuation: CheckedContinuation<Void, Never>?
    var isWaiting: Bool { continuation != nil }

    init(store: FileWebsiteStore) { self.store = store }

    func resume() { continuation?.resume(); continuation = nil }

    func generate(_ draft: WebsiteDraft, project: WebsiteProject,
                  progress: @escaping @MainActor (WebsiteRenderProgress) -> Void) async throws -> WebsiteVersionRecord {
        progress(.rendering(width: WebsiteWidths.desktop))
        if paused { await withCheckedContinuation { continuation = $0 } }
        if failGeneration { throw WebsiteError("测试替身：渲染中断。") }
        let slot = try store.reserveRender(project)
        defer { store.discardRender(slot) }
        for width in WebsiteWidths.all {
            try WC07Fixture.png(width: width, height: width == WebsiteWidths.desktop ? 480 : 340)
                .write(to: slot.temporaryURL.appendingPathComponent(WebsiteVersionRecord.screenshotName(width: width)))
        }
        let checks = WebsiteWidths.all.flatMap { width in
            WebsiteCheck.Kind.allCases.map { kind in
                let passed = !(failures && width == WebsiteWidths.mobile && kind == .overflow)
                return WebsiteCheck(kind: kind, width: width, passed: passed, detail: passed ? "测试替身：检查通过。" : "测试替身：移动宽度横向溢出 24 px。")
            }
        }
        let version = WebsiteVersionRecord(id: slot.finalURL.lastPathComponent, version: slot.version, runID: slot.runID,
                                           createdAt: Date(timeIntervalSince1970: 1_800_000_000 + Double(slot.version) * 3600),
                                           style: draft.style ?? "editorial", blockCount: draft.blocks.count, widths: WebsiteWidths.all,
                                           checks: checks, folder: slot.folder, snapshot: draft)
        progress(.committing)
        return try store.commitRender(slot, record: version, project)
    }
}

struct WC07Exporter: WebsiteExporting {
    let store: FileWebsiteStore
    let blocked: Bool

    func export(_ version: WebsiteVersionRecord, _ project: WebsiteProject) throws -> WebsiteExportRecord {
        let file = blocked ? "" : "导出/设计开放日-网站-v\(version.version).zip"
        let error = blocked ? "测试替身：渲染文件缺失。" : nil
        let record = WebsiteExportRecord(id: blocked ? "wc07-blocked" : "wc07-export", version: version.version,
                                         at: Date(timeIntervalSince1970: 1_800_040_000), file: file,
                                         status: blocked ? .blocked : .ok, error: error)
        if !blocked {
            // 测试只验证状态刷新，不把伪 ZIP 留在正式项目中。
            try Data("测试替身".utf8).write(to: project.root.appendingPathComponent(file))
        }
        try store.appendExport(record, project)
        if let error { throw WebsiteError(error) }
        return record
    }
}
